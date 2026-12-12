import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'meal_data.dart';
import 'meal_month_screen.dart';

const _guestBorder = Color(0xFFD9A23B);
Color get _guestBg => AppColors.cream;
Color get _guestInk => AppColors.creamInk;
// the save bar stays dark in both themes; in dark mode it is lifted off the page
Color get _barInk => AppColors.isDark ? const Color(0xFF22302A) : const Color(0xFF16211C);
const _mintInk = Color(0xFF0A2E24);

/// Manager: tap cells to set each member's meals for a day, then save.
class MealEntryScreen extends ConsumerStatefulWidget {
  const MealEntryScreen({super.key, this.day});
  final DateTime? day; // open on this day instead of today
  @override
  ConsumerState<MealEntryScreen> createState() => _MealEntryScreenState();
}

class _MealEntryScreenState extends ConsumerState<MealEntryScreen> {
  late DateTime _day = widget.day ?? todayBd();
  // last day of the 7-day strip; moves a week at a time and follows a day picked on the calendar
  late DateTime _stripEnd = _endFor(_day);
  Map<String, MealRow> _saved = {};
  Map<String, MealRow> _edits = {};
  ({num meals, num bazar, num cash}) _month = (meals: 0, bazar: 0, cash: 0);
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  SessionController get _s => ref.read(sessionProvider);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final db = _s.client, mess = _s.membership!.messId;
      final r = await Future.wait<dynamic>([mealsOn(db, mess, _day), monthTotalsFor(db, mess, _day)]);
      if (!mounted) return;
      setState(() {
        _saved = r[0] as Map<String, MealRow>;
        _edits = {for (final e in _saved.entries) e.key: List.of(e.value)};
        _month = r[1] as ({num meals, num bazar, num cash});
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyError(e);
          _loading = false;
        });
      }
    }
  }

  MealRow _row(String user) => _edits[user] ?? const [0, 0, 0, 0];
  MealRow _savedRow(String user) => _saved[user] ?? const [0, 0, 0, 0];

  Iterable<String> get _changed => {..._edits.keys, ..._saved.keys}.where((u) => !sameRow(_row(u), _savedRow(u)));
  bool get _dirty => _changed.isNotEmpty;

  num get _dayTotal => _edits.values.fold<num>(0, (a, r) => a + rowTotal(r));
  num get _savedDayTotal => _saved.values.fold<num>(0, (a, r) => a + rowTotal(r));
  num get _monthTotal => _month.meals - _savedDayTotal + _dayTotal;

  /// [to] gives the box's new value from the old one.
  void _change(String user, int i, num Function(num) to) {
    final r = List.of(_row(user));
    final v = to(r[i]);
    if (v == r[i]) {
      if (v > 0) showSnack(context, 'meals.entry.atCap'.tr(namedArgs: {'n': bnNumber(v)}), kind: ToastKind.info);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      r[i] = v;
      _edits[user] = r;
    });
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    final ok = await showConfirmDialog(
      context,
      title: 'meals.entry.discardTitle'.tr(),
      message: 'meals.entry.discardMessage'.tr(),
      cancelLabel: 'meals.entry.stay'.tr(),
      confirmLabel: 'meals.entry.leave'.tr(),
      danger: true,
    );
    return ok == true;
  }

  /// A strip that shows [d] with up to three days after it, never past today.
  static DateTime _endFor(DateTime d) {
    final today = todayBd(), end = d.add(const Duration(days: 3));
    return end.isAfter(today) ? today : end;
  }

  void _shiftStrip(int days) {
    final today = todayBd();
    final end = _stripEnd.add(Duration(days: days));
    setState(() => _stripEnd = end.isAfter(today) ? today : end);
  }

  Future<void> _pick(DateTime d) async {
    if (d == _day || !await _confirmDiscard()) return;
    setState(() {
      _day = d;
      final start = _stripEnd.subtract(const Duration(days: 6));
      if (d.isBefore(start) || d.isAfter(_stripEnd)) _stripEnd = _endFor(d);
    });
    await _load();
  }

  Future<void> _openCalendar() async {
    final picked = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute(builder: (_) => MealMonthScreen(initialMonth: _day, pickDay: true)),
    );
    if (picked != null) await _pick(picked);
  }

  Future<void> _copyPreviousDay(List<MemberLite> members) async {
    try {
      final prev = await mealsOn(_s.client, _s.membership!.messId, _day.subtract(const Duration(days: 1)));
      if (!mounted) return;
      if (prev.isEmpty) return showSnack(context, 'meals.entry.noPrevious'.tr(), kind: ToastKind.info);
      final active = members.where((m) => m.active).map((m) => m.userId).toSet();
      setState(() {
        for (final e in prev.entries) {
          if (active.contains(e.key)) _edits[e.key] = List.of(e.value);
        }
      });
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _save() async {
    final changed = _changed.toList();
    if (changed.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final mess = _s.membership!.messId;
      await Future.wait([
        for (final u in changed)
          _s.client.rpc('upsert_meal', params: {
            'p_mess': mess,
            'p_user': u,
            'p_date': isoDate(_day),
            'p_breakfast': _row(u)[0],
            'p_lunch': _row(u)[1],
            'p_dinner': _row(u)[2],
            'p_guest': _row(u)[3],
          }),
      ]);
      ref.invalidate(homeDataProvider);
      await _load();
      if (mounted) showSnack(context, 'meals.entry.saved'.tr());
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(messMembersProvider);
    final today = todayBd();
    final strip = [for (var i = 6; i >= 0; i--) _stripEnd.subtract(Duration(days: i))];
    final atToday = _stripEnd == today;
    Widget arrow(IconData icon, String tip, VoidCallback? onTap) => SizedBox(
          width: 28,
          height: 56,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: tip,
            onPressed: onTap,
            icon: Icon(icon, size: 22),
            color: AppColors.ink,
            disabledColor: AppColors.line,
          ),
        );

    return Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('meals.entry.title'.tr(), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
                OutlinedButton.icon(
                  onPressed: _openCalendar,
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: const Text('Calendar'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    backgroundColor: AppColors.surface,
                    side: BorderSide(color: AppColors.line),
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFamily: kFontFamily, fontFamilyFallback: kFontFallback),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                arrow(Icons.chevron_left_rounded, 'meals.entry.prevWeek'.tr(), () => _shiftStrip(-7)),
                for (var i = 0; i < strip.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(child: _DayChip(day: strip[i], today: today, selected: strip[i] == _day, onTap: () => _pick(strip[i]))),
                ],
                arrow(Icons.chevron_right_rounded, 'meals.entry.nextWeek'.tr(), atToday ? null : () => _shiftStrip(7)),
              ]),
              if (_day != today) ...[
                const SizedBox(height: 8),
                Text('meals.entry.mealsOf'.tr(namedArgs: {'date': bnDayMonth(_day)}), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
          Expanded(
            child: members.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => _ErrorRetry(friendlyError(e), () => ref.invalidate(messMembersProvider)),
              data: (all) {
                if (_loading) return const Center(child: CircularProgressIndicator());
                if (_error != null) return _ErrorRetry(_error!, _load);
                // active members, plus anyone who left but has meals on this day
                final rows = all.where((m) => m.active || _saved.containsKey(m.userId)).toList();
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(messMembersProvider);
                    await _load();
                  },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 110),
                    children: [
                      Text('meals.entry.tapHint'.tr(),
                          style: TextStyle(fontSize: 13, color: AppColors.muted)),
                      // stays in place once boxes are tapped, so the list doesn't jump under the finger
                      if (_saved.isEmpty) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _dirty ? null : () => _copyPreviousDay(all),
                            icon: const Icon(Icons.content_copy_rounded, size: 18),
                            label: Text('meals.entry.copyPrevious'.tr()),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      for (final m in rows) ...[
                        _MemberCard(
                          member: m,
                          row: _row(m.userId),
                          changed: !sameRow(_row(m.userId), _savedRow(m.userId)),
                          onTap: (i) => _change(m.userId, i, (v) => raiseMeal(v, guest: i == 3)),
                          onMinus: (i) => _change(m.userId, i, lowerMeal),
                          onClear: (i) => _change(m.userId, i, (_) => 0),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ]),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: _TotalsBar(
            dayLabel: _day == today ? 'common.today'.tr() : bnDayMonth(_day),
            dayTotal: _dayTotal,
            monthTotal: _monthTotal,
            rate: liveRate(_month.bazar, _monthTotal),
            dirty: _dirty,
            saving: _saving,
            onSave: _save,
          ),
        ),
      ]);
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({required this.day, required this.today, required this.selected, required this.onTap});
  final DateTime day, today;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        label: bnDayMonth(day),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: selected ? AppColors.primary : AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? AppColors.primary : AppColors.line),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(day == today ? 'common.today'.tr() : weekdayShort(menuDay(day)),
                  style: TextStyle(fontSize: 11, color: selected ? Colors.white : AppColors.ink)),
              Text(bnDigits(day.day),
                  style: TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.ink)),
            ]),
          ),
        ),
      );
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({
    required this.member,
    required this.row,
    required this.changed,
    required this.onTap,
    required this.onMinus,
    required this.onClear,
  });
  final MemberLite member;
  final MealRow row;
  final bool changed;
  final ValueChanged<int> onTap, onMinus, onClear;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: AppColors.primarySoft,
              child: Text(initialOf(member.name),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: member.name),
                  if (!member.active)
                    TextSpan(
                        text: 'meals.entry.left'.tr(),
                        style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w400)),
                ]),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (changed)
              Padding(
                padding: EdgeInsets.only(right: 8),
                child: Text('meals.entry.unsaved'.tr(), style: TextStyle(fontSize: 11, color: AppColors.due, fontWeight: FontWeight.w600)),
              ),
            Text.rich(TextSpan(children: [
              TextSpan(text: '${'home.meal.total'.tr()} '),
              TextSpan(
                  text: bnNumber(rowTotal(row), maxDecimals: 1),
                  style: TextStyle(color: AppColors.ink, fontSize: 16, fontWeight: FontWeight.w700)),
            ]), style: TextStyle(fontSize: 14, color: AppColors.muted)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _MealCell(
                  label: mealColumnLabels[i],
                  value: row[i],
                  guest: i == 3,
                  name: member.name,
                  onTap: () => onTap(i),
                  onMinus: () => onMinus(i),
                  onClear: () => onClear(i),
                ),
              ),
            ],
          ]),
        ]),
      );
}

class _MealCell extends StatelessWidget {
  const _MealCell({
    required this.label,
    required this.value,
    required this.guest,
    required this.name,
    required this.onTap,
    required this.onMinus,
    required this.onClear,
  });
  final String label, name;
  final num value;
  final bool guest;
  final VoidCallback onTap, onMinus, onClear;

  @override
  Widget build(BuildContext context) {
    final on = value > 0;
    final bd = on ? (guest ? _guestBorder : AppColors.primary) : AppColors.field;
    final bg = on ? (guest ? _guestBg : AppColors.primarySoft) : AppColors.surface;
    final fg = on ? (guest ? _guestInk : AppColors.primaryDark) : AppColors.muted;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Semantics(
          button: true,
          label: '$name $label ${bnNumber(value, maxDecimals: 1)}',
          hint: 'meals.entry.cellHint'.tr(),
          excludeSemantics: true,
          child: Material(
            color: bg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: bd, width: 1.5)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              onLongPress: on ? onClear : null,
              child: SizedBox(
                height: 56,
                width: double.infinity,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(bnNumber(value, maxDecimals: 1),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.1, color: fg)),
                  Text(label, style: TextStyle(fontSize: 11, color: fg)),
                ]),
              ),
            ),
          ),
        ),
        if (on)
          Positioned(
            top: -9,
            right: -7,
            child: Semantics(
              button: true,
              label: 'meals.entry.minus'.tr(namedArgs: {'name': name, 'meal': label}),
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onMinus,
                // a 36 px target around a 22 px badge
                child: Padding(
                  padding: const EdgeInsets.all(7),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: bd, width: 1.5),
                    ),
                    child: Icon(Icons.remove_rounded, size: 16, color: fg),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TotalsBar extends StatelessWidget {
  const _TotalsBar({
    required this.dayLabel,
    required this.dayTotal,
    required this.monthTotal,
    required this.rate,
    required this.dirty,
    required this.saving,
    required this.onSave,
  });
  final String dayLabel;
  final num dayTotal, monthTotal, rate;
  final bool dirty, saving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: BoxDecoration(color: _barInk, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  'meals.entry.totalsBar'.tr(
                    namedArgs: {
                      'day': dayLabel,
                      'meals': 'common.meals'.plural(dayTotal, args: [bnNumber(dayTotal, maxDecimals: 1)]),
                      'month': bnNumber(monthTotal, maxDecimals: 1),
                    },
                  ),
                  style: const TextStyle(fontSize: 12, color: Color(0xCCFFFFFF))),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${'balance.line.mealRate'.tr()} ${bnMoney(rate)} '),
                  TextSpan(
                      text: 'meals.entry.live'.tr(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.mint)),
                ]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: dirty && !saving ? onSave : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.mint,
              foregroundColor: _mintInk,
              disabledBackgroundColor: const Color(0x337EE2B8),
              disabledForegroundColor: const Color(0x99FFFFFF),
              minimumSize: const Size(72, 46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFamily: kFontFamily, fontFamilyFallback: kFontFallback),
            ),
            child: saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _mintInk))
                : Text('meals.entry.save'.tr()),
          ),
        ]),
      );
}

class _ErrorRetry extends StatelessWidget {
  const _ErrorRetry(this.message, this.onRetry);
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(18), children: [
        const SizedBox(height: 40),
        MessageBox(message),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: onRetry, child: Text('gate.retry'.tr())),
      ]);
}
