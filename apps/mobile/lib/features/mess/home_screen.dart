import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../session/session_controller.dart';

class HomeData {
  HomeData({required this.period, required this.totals, this.mine});
  final DateTime period;
  final Map<String, dynamic> totals;
  final Map<String, dynamic>? mine;

  num t(String k) => (totals[k] as num?) ?? 0;
  num m(String k) => (mine?[k] as num?) ?? 0;
}

final homeDataProvider = FutureProvider.autoDispose<HomeData>((ref) async {
  final s = ref.watch(sessionProvider);
  final client = s.client;
  final messId = s.membership!.messId;
  final monthId = await client.rpc('get_or_create_month', params: {'p_mess': messId}) as String;
  final totals = await client.rpc('month_totals', params: {'p_month': monthId}) as List;
  final balances = await client.rpc('member_balances', params: {'p_month': monthId}) as List;
  final row = Map<String, dynamic>.from(totals.first as Map);
  final mine = balances.cast<Map>().where((b) => b['user_id'] == s.user!.id).firstOrNull;
  return HomeData(
    period: DateTime.parse(row['period'] as String),
    totals: row,
    mine: mine == null ? null : Map<String, dynamic>.from(mine),
  );
});

/// First version of the dashboard: this month + my balances.
/// Meal, bazar, deposit screens come next.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final m = s.membership!;
    final data = ref.watch(homeDataProvider);
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.messName, overflow: TextOverflow.ellipsis),
          Text(m.isManager ? 'Manager' : 'Member',
              style: const TextStyle(fontSize: 13, color: AppColors.muted, fontWeight: FontWeight.w500)),
        ]),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'আরও',
            onSelected: (v) async {
              if (v == 'logout') await s.signOut();
              if (v == 'leave' && context.mounted) await _confirmLeave(context, s);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'leave', child: Text('Mess ছেড়ে দিন')),
              PopupMenuItem(value: 'logout', child: Text('Logout')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await s.refreshMembership();
          ref.invalidate(homeDataProvider);
          await ref.read(homeDataProvider.future).catchError((_) => HomeData(period: DateTime.now(), totals: {}));
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            if (s.updateAvailable) ...[
              const MessageBox('App-এর নতুন version এসেছে। Play Store থেকে update করে নিন।', error: false),
              const SizedBox(height: 12),
            ],
            data.when(
              loading: () => const Padding(
                  padding: EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator())),
              error: (e, _) => Column(children: [
                const SizedBox(height: 40),
                MessageBox(friendlyError(e)),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: () => ref.invalidate(homeDataProvider), child: const Text('আবার চেষ্টা করুন')),
              ]),
              data: (d) => _Dashboard(d: d),
            ),
            if (m.isManager) ...[const SizedBox(height: 14), _InviteCard(code: m.inviteCode)],
            const SizedBox(height: 14),
            const MessageBox('মিল, বাজার, জমা আর বাকি screen পরের ধাপে আসছে।', error: false),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmLeave(BuildContext context, SessionController s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Mess ছেড়ে দেবেন?'),
        content: const Text('আপনার পুরনো হিসাব mess-এ থেকে যাবে। পরে invite code দিয়ে আবার যোগ দিতে পারবেন।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('ছেড়ে দিন', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.client.rpc('leave_mess');
      await s.refreshMembership();
    } catch (e) {
      if (context.mounted) showSnack(context, friendlyError(e));
    }
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.d});
  final HomeData d;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(bnMonthYear(d.period), style: const TextStyle(fontSize: 15, color: AppColors.muted)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _BalanceCard(
            label: 'Meal-এর খাতা',
            value: d.m('meal_balance'),
            color: AppColors.primary,
            soft: AppColors.primarySoft,
            detail: 'জমা ${bnMoney(d.m('meal_deposit'))} · খরচ ${bnMoney(d.m('meal_cost'))}',
          )),
          const SizedBox(width: 12),
          Expanded(child: _BalanceCard(
            label: 'Shared খাতা',
            value: d.m('shared_balance'),
            color: AppColors.shared,
            soft: AppColors.sharedSoft,
            detail: 'জমা ${bnMoney(d.m('shared_deposit'))} · খরচ ${bnMoney(d.m('shared_cost'))}',
          )),
        ]),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              _row('Meal rate', '৳${bnNumber(d.t('meal_rate'))}', bold: true),
              _row('মোট বাজার', bnMoney(d.t('bazar_total'))),
              _row('মোট মিল', bnNumber(d.t('total_meals'), maxDecimals: 1)),
              _row('আমার মিল', bnNumber(d.m('meals'), maxDecimals: 1)),
            ]),
          ),
        ),
      ]);

  Widget _row(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(fontSize: 15, color: AppColors.muted))),
          Text(v, style: TextStyle(fontSize: bold ? 18 : 15, fontWeight: bold ? FontWeight.w700 : FontWeight.w600)),
        ]),
      );
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard(
      {required this.label, required this.value, required this.color, required this.soft, required this.detail});
  final String label;
  final num value;
  final Color color;
  final Color soft;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final due = value < 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(bnMoney(value, withPlus: true),
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: due ? AppColors.due : AppColors.ink)),
        ),
        Text(due ? 'বাকি আছে' : 'জমা আছে', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 6),
        Text(detail, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      ]),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Invite code', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                Text(code, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: 4)),
                const Text('এই code দিয়ে অন্যরা mess-এ যোগ দেবে',
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            IconButton.filledTonal(
              tooltip: 'Code copy করুন',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                showSnack(context, 'Invite code copy হয়েছে');
              },
            ),
          ]),
        ),
      );
}
