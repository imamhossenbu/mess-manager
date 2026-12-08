import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../entry/entry_data.dart' show EntryType;
import '../entry/entry_detail_screen.dart' show openEntryDetail;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'meal_data.dart';

Color get _cellFill => AppColors.surfaceAlt;

/// Month calendar of meals.
/// Member tab: "আমার মিল", starts on own meals, tap a day for its breakdown.
/// Manager ([pickDay]): "মিল Calendar", starts on everyone, tap a day to open it in meal entry.
class MealMonthScreen extends ConsumerStatefulWidget {
  const MealMonthScreen({super.key, this.initialMonth, this.pickDay = false});
  final DateTime? initialMonth;
  final bool pickDay;

  @override
  ConsumerState<MealMonthScreen> createState() => _MealMonthScreenState();
}

class _MealMonthScreenState extends ConsumerState<MealMonthScreen> {
  late DateTime _month = monthStart(widget.initialMonth ?? todayBd());
  // null = everyone
  late String? _who = widget.pickDay ? null : ref.read(sessionProvider).user!.id;
  MonthMeals? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _data = null;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      final d = await loadMonthMeals(s.client, s.membership!.messId, _month);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _shift(int months) {
    setState(() => _month = DateTime(_month.year, _month.month + months));
    _load();
  }

  void _tapDay(int day) {
    final date = DateTime(_month.year, _month.month, day);
    if (date.isAfter(todayBd())) return;
    if (widget.pickDay) {
      Navigator.of(context).pop(date);
      return;
    }
    _showDay(date);
  }

  void _showDay(DateTime date) {
    final d = _data!;
    final me = ref.read(sessionProvider).user!.id;
    final row = _who == null
        ? d.byUserDay.values.fold<MealRow>([0, 0, 0, 0], (a, m) {
            final r = m[date.day] ?? const [0, 0, 0, 0];
            return [for (var i = 0; i < 4; i++) a[i] + r[i]];
          })
        : (d.byUserDay[_who]?[date.day] ?? const [0, 0, 0, 0]);
    // only one person's saved day is a single entry that can be reported
    final mealId = _who == null ? null : d.ids[_who]?[date.day];
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Text('${bnDayMonth(date)} · ${_who == null ? 'meals.everyone'.tr() : _who == me ? 'meals.mine'.tr() : _nameOf(_who!)}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: row[i] > 0 ? AppColors.primarySoft : AppColors.ground,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(children: [
                      Text(bnNumber(row[i], maxDecimals: 1),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text(mealColumnLabels[i],
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 14),
            if (mealId != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(c);
                  openEntryDetail(context, EntryType.meal, mealId).then((changed) {
                    if (changed && mounted) _load();
                  });
                },
                icon: const Icon(Icons.forum_outlined),
                label: Text('meals.commentButton'.tr()),
              )
            else
              MessageBox(
                _who == null
                    ? 'meals.pickMember'.tr()
                    : 'meals.noMealsDay'.tr(),
                error: false,
              ),
          ]),
        ),
      ),
    );
  }

  String _nameOf(String user) =>
      ref.read(messMembersProvider).value?.where((m) => m.userId == user).firstOrNull?.name ?? '';

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final me = ref.watch(sessionProvider).user!.id;
    final d = _data;
    final today = todayBd();
    final isCurrentMonth = _month == monthStart(today);
    // chips: everyone active + anyone who left but ate this month
    final chipMembers = members.where((m) => m.active || (d?.byUserDay.containsKey(m.userId) ?? false)).toList();

    final body = RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(messMembersProvider);
        await _load();
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(18, widget.pickDay ? 4 : 0, 18, 24),
        children: [
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _Chip(label: 'meals.chipAll'.tr(), selected: _who == null, onTap: () => setState(() => _who = null)),
                for (final m in chipMembers)
                  _Chip(
                    label: m.userId == me ? 'meals.chipMe'.tr() : firstName(m.name),
                    selected: _who == m.userId,
                    onTap: () => setState(() => _who = m.userId),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                IconButton(
                  tooltip: 'common.prevMonth'.tr(),
                  onPressed: () => _shift(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(bnMonthYear(_month),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  tooltip: 'common.nextMonth'.tr(),
                  onPressed: isCurrentMonth ? null : () => _shift(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                for (final w in [for (var i = 0; i < 7; i++) weekdayShort(i)])
                  Expanded(
                    child: Text(w,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  ),
              ]),
              const SizedBox(height: 6),
              if (_error != null)
                Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: MessageBox(_error!))
              else if (d == null)
                const Padding(padding: EdgeInsets.symmetric(vertical: 60), child: Center(child: CircularProgressIndicator()))
              else
                _Grid(month: _month, today: today, data: d, who: _who, onTap: _tapDay),
            ]),
          ),
          const SizedBox(height: 14),
          if (d != null) _Stats(data: d, who: _who),
          const SizedBox(height: 14),
          Text(
            widget.pickDay
                ? 'meals.hintPick'.tr()
                : 'meals.hintView'.tr(),
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
        ],
      ),
    );

    if (widget.pickDay) {
      return Scaffold(appBar: AppBar(title: Text('meals.calendarTitle'.tr())), body: body);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
        child: Text('meals.mine'.tr(), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      ),
      Expanded(child: body),
    ]);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? AppColors.primary : AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: selected ? AppColors.primary : AppColors.field),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: selected ? Colors.white : AppColors.ink)),
            ),
          ),
        ),
      );
}

class _Grid extends StatelessWidget {
  const _Grid({required this.month, required this.today, required this.data, required this.who, required this.onTap});
  final DateTime month, today;
  final MonthMeals data;
  final String? who;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = menuDay(month); // Saturday-first week
    final cells = lead + days;
    final rows = (cells / 7).ceil();
    return Column(children: [
      for (var r = 0; r < rows; r++)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            for (var c = 0; c < 7; c++) ...[
              if (c > 0) const SizedBox(width: 4),
              Expanded(child: () {
                final day = r * 7 + c - lead + 1;
                if (day < 1 || day > days) return const SizedBox(height: 48);
                final date = DateTime(month.year, month.month, day);
                final isToday = date == today;
                final future = date.isAfter(today);
                final has = data.hasDay(day, who);
                return Semantics(
                  button: !future,
                  label: 'meals.dayTotalSemantics'.tr(
                    namedArgs: {
                      'date': bnDayMonth(date),
                      'meals': 'common.meals'.plural(
                        data.dayTotal(day, who),
                        args: [bnNumber(data.dayTotal(day, who), maxDecimals: 1)],
                      ),
                    },
                  ),
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: future ? null : () => onTap(day),
                    child: Container(
                      height: 48,
                      decoration: BoxDecoration(
                        color: isToday ? AppColors.primarySoft : (has ? _cellFill : Colors.transparent),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: isToday ? AppColors.primary : Colors.transparent, width: 1.5),
                      ),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(bnDigits(day),
                            style: TextStyle(fontSize: 11, height: 1, color: future ? AppColors.field : AppColors.muted)),
                        Text(has ? bnNumber(data.dayTotal(day, who), maxDecimals: 1) : '',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                                color: isToday ? AppColors.primary : AppColors.ink)),
                      ]),
                    ),
                  ),
                );
              }()),
            ],
          ]),
        ),
    ]);
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.data, required this.who});
  final MonthMeals data;
  final String? who;

  @override
  Widget build(BuildContext context) {
    final total = data.total(who);
    final cost = who == null ? data.bazar : total * data.rate;
    Widget tile(String k, String v, {bool soft = false}) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: soft ? AppColors.primarySoft : AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: soft ? null : Border.all(color: AppColors.line),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: TextStyle(fontSize: 12, color: soft ? AppColors.primaryDark : AppColors.muted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(v,
                    style: TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w700, color: soft ? AppColors.primaryDark : AppColors.ink)),
              ),
            ]),
          ),
        );
    return Row(children: [
      tile('home.totalMeals'.tr(), bnNumber(total, maxDecimals: 1)),
      const SizedBox(width: 10),
      tile('balance.line.mealRate'.tr(), bnMoney(data.rate)),
      const SizedBox(width: 10),
      tile(who == null ? 'home.totalBazar'.tr() : 'meals.statCost'.tr(), bnMoney(cost.round()), soft: true),
    ]);
  }
}
