import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'add_bazar_screen.dart';
import 'bazar_data.dart';
import 'bazar_rotation_screen.dart';

/// বাজার tab: list of the month's bazar + bazar turns.
/// Managers can add/edit bazar and set the rotation; members only view.
class BazarScreen extends ConsumerStatefulWidget {
  const BazarScreen({super.key});
  @override
  ConsumerState<BazarScreen> createState() => _BazarScreenState();
}

class _BazarScreenState extends ConsumerState<BazarScreen> {
  int _tab = 0;
  DateTime _month = DateTime(todayBd().year, todayBd().month);
  List<BazarEntry>? _entries;
  BazarDuty? _duty;
  List<BazarTurn>? _turns;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    final db = s.client, mess = s.membership!.messId;
    try {
      final r = await Future.wait<dynamic>([loadBazarMonth(db, mess, _month), loadBazarDuty(db, mess)]);
      final duty = r[1] as BazarDuty?;
      final turns = duty == null ? <BazarTurn>[] : await loadBazarTurns(db, duty.id, todayBd());
      if (!mounted) return;
      setState(() {
        _entries = r[0] as List<BazarEntry>;
        _duty = duty;
        _turns = turns;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _shiftMonth(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _entries = null;
    });
    _load();
  }

  String? get _todayTurnUser {
    final today = todayBd();
    return _turns?.where((t) => t.date == today).firstOrNull?.userId;
  }

  Future<void> _openAdd([BazarEntry? existing]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddBazarScreen(existing: existing, turnUserId: existing == null ? _todayTurnUser : null),
      ),
    );
    if (changed == true) {
      if (mounted) showSnack(context, existing == null ? 'বাজার যোগ হয়েছে' : 'বাজার আপডেট হয়েছে');
      await _load();
    }
  }

  Future<void> _openRotation() async {
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => BazarRotationScreen(existing: _duty)));
    if (changed == true) {
      if (mounted) showSnack(context, 'বাজারের পালা সেভ হয়েছে');
      await _load();
    }
  }

  void _showDetail(BazarEntry e, Map<String, String> names) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(names[e.shopperId] ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      Text(bnFullDate(e.date), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                    ],
                  ),
                ),
                Text(bnMoney(e.amount), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              ],
            ),
            if (e.paidBySelf) ...[
              const SizedBox(height: 10),
              Text(
                '${firstName(names[e.shopperId] ?? '')} নিজের টাকায় বাজার করেছে, তাই এই টাকা তার Meal deposit-এ জমা হয়েছে।',
                style: const TextStyle(fontSize: 13, color: AppColors.primary),
              ),
            ],
            if ((e.items ?? '').isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(e.items!, style: const TextStyle(fontSize: 15, height: 1.5)),
            ],
            if (e.receiptPath != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 260,
                  child: ReceiptImage(path: e.receiptPath!, fit: BoxFit.contain),
                ),
              ),
            ],
            const SizedBox(height: 14),
            const MessageBox('বাজার নিয়ে comment বা আপত্তি দেওয়ার option পরের ধাপে আসছে।', error: false),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    // bazar/deposit saved elsewhere (home quick action etc.) refreshes home data; follow it
    ref.listen(homeDataProvider, (prev, next) {
      if (prev?.isLoading == false && next.isLoading) _load();
    });
    final s = ref.watch(sessionProvider);
    final isManager = s.membership!.isManager;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final names = {for (final m in members) m.userId: m.name};

    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('বাজার', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  _Tabs(
                    index: _tab,
                    labels: const ['বাজারের তালিকা', 'বাজারের পালা'],
                    onTap: (i) => setState(() => _tab = i),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(messMembersProvider);
                  await _load();
                },
                child: _error != null
                    ? ListView(
                        padding: const EdgeInsets.all(18),
                        children: [
                          MessageBox(_error!),
                          const SizedBox(height: 12),
                          OutlinedButton(onPressed: _load, child: const Text('আবার চেষ্টা করুন')),
                        ],
                      )
                    : _tab == 0
                    ? _list(isManager, names)
                    : _turnList(isManager, names),
              ),
            ),
          ],
        ),
        if (isManager && _tab == 0)
          Positioned(
            right: 18,
            bottom: 18,
            child: FloatingActionButton.extended(
              onPressed: () => _openAdd(),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('বাজার যোগ করুন', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
      ],
    );
  }

  Widget _list(bool isManager, Map<String, String> names) {
    final list = _entries;
    final today = todayBd();
    final isCurrent = _month == DateTime(today.year, today.month);
    return ListView(
      padding: EdgeInsets.fromLTRB(18, 0, 18, isManager ? 100 : 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'আগের মাস',
                onPressed: () => _shiftMonth(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${bnMonthYear(_month).split(' ').first} মাসে মোট বাজার',
                      style: const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                    Text(
                      list == null ? '…' : bnMoney(bazarTotal(list)),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('বাজার হয়েছে', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                  Text(
                    list == null ? '…' : '${bnDigits(bazarDays(list))} দিন',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              if (!isCurrent)
                IconButton(
                  tooltip: 'পরের মাস',
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (list == null)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(
              children: [
                const Icon(Icons.shopping_bag_outlined, size: 40, color: AppColors.muted),
                const SizedBox(height: 10),
                Text(
                  isManager
                      ? 'এই মাসে এখনো কোনো বাজার যোগ হয়নি।\nনিচের button থেকে প্রথম বাজার যোগ করুন।'
                      : 'এই মাসে এখনো কোনো বাজার যোগ হয়নি।',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, color: AppColors.muted),
                ),
              ],
            ),
          )
        else
          for (final e in list) ...[
            _EntryCard(
              entry: e,
              name: names[e.shopperId] ?? 'কেউ',
              today: today,
              onTap: () => isManager ? _openAdd(e) : _showDetail(e, names),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _turnList(bool isManager, Map<String, String> names) {
    final turns = _turns;
    final me = ref.read(sessionProvider).user!.id;
    final today = todayBd();
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        Text(
          isManager ? 'পালা ঠিক করে রাখলে কার কবে বাজার, সবাই দেখতে পাবে।' : 'পালা বদলাতে manager-কে বলুন।',
          style: const TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        const SizedBox(height: 10),
        if (turns == null)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (turns.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Text(
              _duty == null ? 'বাজারের পালা এখনো সাজানো হয়নি।' : 'সামনের ১৪ দিনে কোনো পালা নেই।',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: AppColors.muted),
            ),
          )
        else
          for (final t in turns) ...[
            _TurnRow(turn: t, name: names[t.userId] ?? 'কেউ', today: today, mine: t.userId == me),
            const SizedBox(height: 10),
          ],
        if (isManager)
          OutlinedButton.icon(
            onPressed: _openRotation,
            icon: const Icon(Icons.swap_vert_rounded),
            label: Text(_duty == null ? 'পালা সাজান' : 'পালা সাজান / বদলান'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
            ),
          ),
      ],
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.index, required this.labels, required this.onTap});
  final int index;
  final List<String> labels;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(color: const Color(0xFFE6EAE6), borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              selected: i == index,
              button: true,
              child: GestureDetector(
                onTap: () => onTap(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == index ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: i == index ? AppColors.primary : AppColors.muted,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({required this.entry, required this.name, required this.today, required this.onTap});
  final BazarEntry entry;
  final String name;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rel = bnRelativeDay(entry.date, today);
    final dateLabel = rel == bnDayMonth(entry.date) ? rel : '$rel, ${bnDayMonth(entry.date)}';
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: AppColors.primarySoft,
                    child: Text(
                      initialOf(name),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(dateLabel, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  Text(bnMoney(entry.amount), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
              if ((entry.items ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  entry.items!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
                ),
              ],
              if (entry.receiptPath != null || entry.paidBySelf) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (entry.receiptPath != null) ...const [
                      Icon(Icons.receipt_long_outlined, size: 16, color: AppColors.muted),
                      SizedBox(width: 4),
                      Text('রশিদ আছে', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      SizedBox(width: 12),
                    ],
                    if (entry.paidBySelf) ...const [
                      Icon(Icons.account_balance_wallet_outlined, size: 16, color: AppColors.primary),
                      SizedBox(width: 4),
                      Text('নিজের টাকায় · deposit-এ জমা', style: TextStyle(fontSize: 12, color: AppColors.primary)),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TurnRow extends StatelessWidget {
  const _TurnRow({required this.turn, required this.name, required this.today, required this.mine});
  final BazarTurn turn;
  final String name;
  final DateTime today;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final isToday = turn.date == today;
    final rel = bnRelativeDay(turn.date, today);
    final tag = turn.done
        ? 'হয়েছে ✓'
        : (rel == 'আজ' || rel == 'কাল')
        ? rel
        : '';
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isToday ? AppColors.primarySoft : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isToday ? AppColors.primary : AppColors.line),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Column(
              children: [
                Text(
                  isToday ? 'আজ' : bnWeekShort[menuDay(turn.date)],
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                Text(bnDigits(turn.date.day), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: name),
                  if (mine)
                    const TextSpan(
                      text: ' (আপনি)',
                      style: TextStyle(color: AppColors.primary),
                    ),
                ],
              ),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          if (tag.isNotEmpty)
            Text(
              tag,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isToday || turn.done ? AppColors.primary : AppColors.amber,
              ),
            ),
        ],
      ),
    );
  }
}
