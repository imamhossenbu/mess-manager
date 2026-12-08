import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/report_sheet.dart';
import '../bazar/add_bazar_screen.dart' show bnFullDate;
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'add_shared_screen.dart';
import 'shared_data.dart';

/// "৫ জনে সমান ভাগ · ৳৩৬০ করে" or "Custom ভাগ · ৪ জন"
String splitSummary(SharedExpense e) {
  final n = e.shares.length;
  if (e.custom) return 'Custom ভাগ · ${bnDigits(n)} জন';
  if (n == 0) return 'সমান ভাগ';
  final min = e.shares.values.reduce((a, b) => a < b ? a : b);
  return '${bnDigits(n)} জনে সমান ভাগ · ${bnMoney(min)} করে';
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
      if (mounted) showSnack(context, existing == null ? 'Shared খরচ যোগ হয়েছে' : 'Shared খরচ আপডেট হয়েছে');
      await _load();
    }
  }

  void _showDetail(SharedExpense e, Map<String, String> names, String me) => showModalBottomSheet(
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
                      Text(e.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      Text(bnFullDate(e.date), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                    ],
                  ),
                ),
                Text(bnMoney(e.amount), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                EntryMoreButton(
                  type: ReportTarget.sharedExpense,
                  id: e.id,
                  label: 'Shared খরচ: ${e.title}, ${bnFullDate(e.date)}, ${bnMoney(e.amount)}',
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(splitSummary(e), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            const SizedBox(height: 6),
            for (final entry in e.shares.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.key == me ? '${names[entry.key] ?? 'কেউ'} (আপনি)' : names[entry.key] ?? 'কেউ',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: entry.key == me ? FontWeight.w700 : FontWeight.w500,
                          color: entry.key == me ? AppColors.shared : AppColors.ink,
                        ),
                      ),
                    ),
                    Text(bnMoney(entry.value), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final isManager = s.membership!.isManager;
    final me = s.user!.id;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final names = {for (final m in members) m.userId: m.name};
    final list = _list;
    final today = todayBd();
    final isCurrent = _month == DateTime(today.year, today.month);
    final monthName = bnMonthYear(_month).split(' ').first;

    return Scaffold(
      appBar: AppBar(title: const Text('Shared খরচ')),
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
              decoration: BoxDecoration(color: AppColors.shared, borderRadius: BorderRadius.circular(18)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$monthName মাসে মোট shared খরচ',
                          style: const TextStyle(fontSize: 14, color: Colors.white),
                        ),
                      ),
                      IconButton(
                        tooltip: 'আগের মাস',
                        color: Colors.white,
                        onPressed: () => _shiftMonth(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      IconButton(
                        tooltip: 'পরের মাস',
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
                    list == null ? '' : 'আমার ভাগ ${bnMoney(myShareTotal(list, me))}',
                    style: const TextStyle(fontSize: 14, color: Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isCurrent ? 'এ মাসের খরচ' : '${bnMonthYear(_month)}-এর খরচ',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('আবার চেষ্টা করুন')),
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
                    const Icon(Icons.house_outlined, size: 40, color: AppColors.muted),
                    const SizedBox(height: 10),
                    Text(
                      isManager
                          ? 'এই মাসে এখনো কোনো shared খরচ যোগ হয়নি।\nভাড়া, বিল, বুয়ার টাকা নিচের button থেকে যোগ করুন।'
                          : 'এই মাসে এখনো কোনো shared খরচ যোগ হয়নি।',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, color: AppColors.muted),
                    ),
                  ],
                ),
              )
            else
              for (final e in list) ...[
                _ExpenseCard(
                  expense: e,
                  myShare: e.shares[me],
                  onTap: () => isManager ? _openForm(e) : _showDetail(e, names, me),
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
                  label: const Text('Shared খরচ যোগ'),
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
                  Text(expense.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(
                    '${bnDayMonth(expense.date)} · ${splitSummary(expense)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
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
                  myShare == null ? 'আমার ভাগ নেই' : 'আমার ${bnMoney(myShare!)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.shared),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
