import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../entry/entry_data.dart' show EntryType;
import '../entry/entry_detail_screen.dart' show openEntryDetail;
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'add_shared_screen.dart';
import 'shared_data.dart';

/// "৫ জনে সমান ভাগ · ৳৩৬০ করে" or "Custom ভাগ · ৪ জন"
String splitSummary(SharedExpense e) {
  final n = e.shares.length;
  if (e.custom) return 'shared.split.custom'.plural(n, args: [bnDigits(n)]);
  if (n == 0) return 'shared.split.equal'.tr();
  final min = e.shares.values.reduce((a, b) => a < b ? a : b);
  return 'shared.split.equalEach'.plural(n, args: [bnDigits(n), bnMoney(min)]);
}

/// Month's shared costs (rent, bills, buya…). Managers add/edit; members view and see their share.
class SharedScreen extends ConsumerStatefulWidget {
  const SharedScreen({super.key});
  @override
  ConsumerState<SharedScreen> createState() => _SharedScreenState();
}

class _SharedScreenState extends ConsumerState<SharedScreen> {
  DateTime _month = DateTime(todayBd().year, todayBd().month);
  List<SharedExpense>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final list = await loadSharedMonth(s.client, s.membership!.messId, _month);
      if (mounted) setState(() => _list = list);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _shiftMonth(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _list = null;
    });
    _load();
  }

  Future<void> _openForm([SharedExpense? existing]) async {
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => AddSharedScreen(existing: existing)));
    if (changed == true) {
      if (mounted) showSnack(context, existing == null ? 'shared.added'.tr() : 'shared.updated'.tr());
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final isManager = s.membership!.isManager;
    final me = s.user!.id;
    final list = _list;
    final today = todayBd();
    final isCurrent = _month == DateTime(today.year, today.month);
    final monthName = 'common.month.${_month.month}'.tr();

    return Scaffold(
      appBar: AppBar(title: Text('shared.title'.tr())),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(messMembersProvider);
          await _load();
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(18, 0, 18, isManager ? 24 : 24),
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 6, 14),
              decoration: BoxDecoration(color: AppColors.heroShared, borderRadius: BorderRadius.circular(18)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'shared.monthTotal'.tr(namedArgs: {'month': monthName}),
                          style: const TextStyle(fontSize: 14, color: Colors.white),
                        ),
                      ),
                      IconButton(
                        tooltip: 'common.prevMonth'.tr(),
                        color: Colors.white,
                        onPressed: () => _shiftMonth(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      IconButton(
                        tooltip: 'common.nextMonth'.tr(),
                        color: Colors.white,
                        disabledColor: Colors.white38,
                        onPressed: isCurrent ? null : () => _shiftMonth(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  Text(
                    list == null ? '…' : bnMoney(sharedTotal(list)),
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    list == null ? '' : 'shared.myShareTotal'.tr(namedArgs: {'amount': bnMoney(myShareTotal(list, me))}),
                    style: const TextStyle(fontSize: 14, color: Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isCurrent ? 'shared.thisMonth'.tr() : 'shared.ofMonth'.tr(namedArgs: {'month': bnMonthYear(_month)}),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
            ] else if (list == null)
              const Padding(
                padding: EdgeInsets.only(top: 50),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: Column(
                  children: [
                    Icon(Icons.house_outlined, size: 40, color: AppColors.muted),
                    const SizedBox(height: 10),
                    Text(
                      isManager
                          ? 'shared.emptyManager'.tr()
                          : 'shared.empty'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: AppColors.muted),
                    ),
                  ],
                ),
              )
            else
              for (final e in list) ...[
                _ExpenseCard(
                  expense: e,
                  myShare: e.shares[me],
                  onTap: () async {
                    if (await openEntryDetail(context, EntryType.sharedExpense, e.id)) await _load();
                  },
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
      bottomNavigationBar: isManager
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.shared),
                  onPressed: () => _openForm(),
                  icon: const Icon(Icons.add_rounded),
                  label: Text('shared.addButton'.tr()),
                ),
              ),
            )
          : null,
    );
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({required this.expense, required this.myShare, required this.onTap});
  final SharedExpense expense;
  final num? myShare;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: AppColors.line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: AppColors.sharedSoft, borderRadius: BorderRadius.circular(12)),
              child: Icon(categoryIcon(expense.category), color: AppColors.shared, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sharedTitleText(expense), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(
                    '${bnDayMonth(expense.date)} · ${splitSummary(expense)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(bnMoney(expense.amount), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text(
                  myShare == null ? 'shared.noShare'.tr() : 'shared.myShare'.tr(namedArgs: {'amount': bnMoney(myShare!)}),
                  style: TextStyle(fontSize: 12, color: AppColors.shared),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
