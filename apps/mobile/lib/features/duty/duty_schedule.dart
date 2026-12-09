import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../../widgets/feedback.dart' show showBnDatePicker;
import '../meals/meal_data.dart' show MemberLite;
import '../mess/home_data.dart' show isoDate, todayBd;
import 'duty_data.dart' show dutyPalette, stepLabel;

/// How far ahead the manager can pick days on the calendar (set_duty_day allows today + 120).
const dutyDaysAhead = 120;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// A duty's turns from today on: date → (who, ticked off).
Future<Map<DateTime, ({String user, bool done})>> loadDutyDays(SupabaseClient db, String typeId) async {
  final today = todayBd();
  final rows =
      await db
              .from('duty_roster')
              .select('date, user_id, done_at')
              .eq('duty_type_id', typeId)
              .gte('date', isoDate(today))
              .lte('date', isoDate(today.add(const Duration(days: dutyDaysAhead))))
          as List;
  return {
    for (final r in rows.cast<Map>())
      DateTime.parse(r['date'] as String): (user: r['user_id'] as String, done: r['done_at'] != null),
  };
}

Future<String> _writeType(
  SupabaseClient db, {
  required String mess,
  String? id,
  required Map<String, Object?> values,
  Map<String, Object?> onInsert = const {},
}) async {
  if (id != null) {
    await db.from('duty_types').update(values).eq('id', id);
    return id;
  }
  final row = await db.from('duty_types').insert({...values, ...onInsert, 'mess_id': mess}).select('id').single();
  return row['id'] as String;
}

/// Turns every [step] days from [start], people in [rotation] order.
/// Every turn from today that is not ticked off is laid out again
/// (also days picked by hand before), at least 30 days from [start].
Future<String> saveDutyEvery(
  SupabaseClient db, {
  required String mess,
  String? id,
  Map<String, Object?> extra = const {},
  Map<String, Object?> onInsert = const {},
  required List<String> rotation,
  required int step,
  int turnDays = 1,
  required DateTime start,
}) async {
  final typeId = await _writeType(
    db,
    mess: mess,
    id: id,
    onInsert: onInsert,
    values: {
      ...extra,
      'rotation': rotation,
      'frequency': step == 1
          ? 'daily'
          : step == 7
          ? 'weekly'
          : 'every_n_days',
      'interval_days': step,
      'turn_days': turnDays,
      'start_date': isoDate(start),
      'is_active': true,
    },
  );
  final today = todayBd();
  var to = start.add(const Duration(days: 29));
  if (id != null) {
    final last =
        await db
                .from('duty_roster')
                .select('date')
                .eq('duty_type_id', typeId)
                .gte('date', isoDate(today))
                .order('date', ascending: false)
                .limit(1)
            as List;
    if (last.isNotEmpty) {
      final d = DateTime.parse(last.first['date'] as String);
      if (d.isAfter(to)) to = d;
    }
  }
  await db.rpc('generate_duty_roster', params: {'p_type': typeId, 'p_from': isoDate(today), 'p_to': isoDate(to)});
  return typeId;
}

/// Days picked on the calendar: [days] is the whole plan from today; only the days that
/// differ from [before] are written. The duty is no longer filled in automatically.
Future<String> saveDutyDays(
  SupabaseClient db, {
  required String mess,
  String? id,
  Map<String, Object?> extra = const {},
  Map<String, Object?> onInsert = const {},
  required Map<DateTime, String> before,
  required Map<DateTime, String> days,
}) async {
  final dates = days.keys.toList()..sort();
  final rotation = <String>[];
  for (final d in dates) {
    if (!rotation.contains(days[d])) rotation.add(days[d]!);
  }
  final typeId = await _writeType(
    db,
    mess: mess,
    id: id,
    onInsert: onInsert,
    values: {...extra, 'rotation': rotation, 'frequency': 'manual', 'start_date': isoDate(todayBd()), 'is_active': true},
  );
  final changed = {...before.keys, ...days.keys}.where((d) => before[d] != days[d]);
  await Future.wait([
    for (final d in changed)
      db.rpc('set_duty_day', params: {'p_type': typeId, 'p_date': isoDate(d), 'p_user': days[d]}),
  ]);
  return typeId;
}

/// "কত দিন পর পর" / "ক্যালেন্ডারে তারিখ" switch.
List<String> scheduleModeLabels() => ['duty.schedule.modeEvery'.tr(), 'duty.schedule.modeDays'.tr()];

/// 1 / 2 / 3 / 7 days, or any number from 1 to 60 with − and +.
class StepPicker extends StatefulWidget {
  const StepPicker({super.key, required this.step, required this.onChanged});
  final int step;
  final ValueChanged<int> onChanged;

  @override
  State<StepPicker> createState() => _StepPickerState();
}

class _StepPickerState extends State<StepPicker> {
  static const _presets = [1, 2, 3, 7];
  late bool _custom = !_presets.contains(widget.step);

  Widget _chip(String label, bool on, VoidCallback tap) => ChoiceChip(
    label: Text(label),
    selected: on,
    showCheckmark: false,
    onSelected: (_) => tap(),
    labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? Colors.white : AppColors.ink),
    selectedColor: AppColors.primary,
    backgroundColor: AppColors.surface,
    side: BorderSide(color: on ? AppColors.primary : AppColors.field),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
  );

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final n in _presets)
              _chip(stepLabel(n), !_custom && step == n, () {
                setState(() => _custom = false);
                widget.onChanged(n);
              }),
            _chip('duty.schedule.custom'.tr(), _custom, () {
              setState(() => _custom = true);
              if (_presets.contains(step)) widget.onChanged(step == 7 ? 7 : 4);
            }),
          ],
        ),
        if (_custom) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.field),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'duty.schedule.less'.tr(),
                  onPressed: step > 1 ? () => widget.onChanged(step - 1) : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                Expanded(
                  child: Text(
                    'duty.step.everyN'.tr(namedArgs: {'n': bnDigits(step)}),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'duty.schedule.more'.tr(),
                  onPressed: step < 60 ? () => widget.onChanged(step + 1) : null,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Start date, picked on the calendar (today up to 60 days ahead).
class StartDateField extends StatelessWidget {
  const StartDateField({super.key, required this.date, required this.onChanged});
  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final today = todayBd();
    final diff = _day(date).difference(_day(today)).inDays;
    final when = diff == 0
        ? 'common.today'.tr()
        : diff == 1
        ? 'common.tomorrow'.tr()
        : weekdayFull((date.weekday + 1) % 7);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final d = await showBnDatePicker(
          context,
          initial: date,
          first: today,
          last: today.add(const Duration(days: 60)),
          title: 'duty.schedule.startTitle'.tr(),
        );
        if (d != null) onChanged(d);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.field),
        ),
        child: Row(
          children: [
            Icon(Icons.calendar_month_rounded, color: AppColors.primary, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${bnDayMonth(date)} · $when',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            Text('duty.schedule.change'.tr(), style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// Pick a name, then tap that person's days on the calendar. Tapping a day that is already
/// theirs clears it. Past days and days already done can't be changed.
class DutyDayPicker extends StatefulWidget {
  const DutyDayPicker({
    super.key,
    required this.members,
    required this.days,
    required this.done,
    required this.onChanged,
  });
  final List<MemberLite> members; // active members
  final Map<DateTime, String> days; // date → who
  final Set<DateTime> done; // ticked-off days, locked
  final ValueChanged<Map<DateTime, String>> onChanged;

  @override
  State<DutyDayPicker> createState() => _DutyDayPickerState();
}

class _DutyDayPickerState extends State<DutyDayPicker> {
  late String? _who = widget.members.firstOrNull?.userId;
  late DateTime _month = DateTime(todayBd().year, todayBd().month);

  Color _color(String user) {
    final i = widget.members.indexWhere((m) => m.userId == user);
    final p = dutyPalette;
    return i < 0 ? AppColors.outline : p[(i + 1) % p.length];
  }

  void _tap(DateTime d) {
    final who = _who;
    if (who == null) return;
    final next = {...widget.days};
    next[d] == who ? next.remove(d) : next[d] = who;
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final today = _day(todayBd());
    final last = today.add(const Duration(days: dutyDaysAhead));
    final canBack = _month.isAfter(DateTime(today.year, today.month));
    final canNext = _month.isBefore(DateTime(last.year, last.month));
    final daysIn = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = (_month.weekday + 1) % 7; // Saturday = 0
    final upcoming = widget.days.entries.where((e) => !e.key.isBefore(today));
    int countOf(String u) => upcoming.where((e) => e.value == u).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('duty.schedule.pickWho'.tr(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in widget.members)
              Builder(
                builder: (_) {
                  final on = _who == m.userId;
                  final c = _color(m.userId);
                  final n = countOf(m.userId);
                  return ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: on ? Colors.white : c, radius: 6),
                    label: Text(n > 0 ? '${m.name} · ${bnDigits(n)}' : m.name),
                    selected: on,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _who = m.userId),
                    labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? Colors.white : AppColors.ink),
                    selectedColor: c,
                    backgroundColor: AppColors.surface,
                    side: BorderSide(color: on ? c : AppColors.field),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text('duty.schedule.tapHint'.tr(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'common.prevMonth'.tr(),
                    onPressed: canBack ? () => setState(() => _month = DateTime(_month.year, _month.month - 1)) : null,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      bnMonthYear(_month),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: 'common.nextMonth'.tr(),
                    onPressed: canNext ? () => setState(() => _month = DateTime(_month.year, _month.month + 1)) : null,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Text(
                        weekdayShort(i),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 5,
                crossAxisSpacing: 5,
                children: [
                  for (var i = 0; i < lead; i++) const SizedBox.shrink(),
                  for (var d = 1; d <= daysIn; d++) _cell(DateTime(_month.year, _month.month, d), today, last),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell(DateTime date, DateTime today, DateTime last) {
    final who = widget.days[date];
    final done = widget.done.contains(date);
    final open = !date.isBefore(today) && !date.isAfter(last) && !done;
    final c = who == null ? null : _color(who);
    final name = who == null ? null : widget.members.where((m) => m.userId == who).firstOrNull?.name;
    return Semantics(
      button: open,
      label: [bnDayMonth(date), ?name].join(', '),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: open ? () => _tap(date) : null,
        child: Container(
          decoration: BoxDecoration(
            color: c ?? (date == today ? AppColors.primarySoft : null),
            borderRadius: BorderRadius.circular(12),
            border: date == today && c == null ? Border.all(color: AppColors.primary, width: 1.2) : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                bnDigits(date.day),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: c != null ? FontWeight.w700 : FontWeight.w500,
                  color: c != null
                      ? Colors.white
                      : open
                      ? AppColors.ink
                      : AppColors.outline,
                ),
              ),
              if (done) const Positioned(right: 3, top: 3, child: Icon(Icons.check_circle, size: 11, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}
