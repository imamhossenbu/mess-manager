import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../bazar/add_bazar_screen.dart' show bnWeekFull;
import '../meals/meal_data.dart' show MemberLite, firstName, messMembersProvider;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'duty_data.dart';
import 'duty_type_sheet.dart';

/// "আজ · সোমবার ৭" / "মঙ্গলবার ৮"
String dutyDayLabel(DateTime d, DateTime today) {
  final base = '${bnWeekFull[menuDay(d)]} ${bnDigits(d.day)}';
  final diff = d.difference(today).inDays;
  if (diff == 0) return 'আজ · $base';
  if (diff == 1) return 'কাল · $base';
  return base;
}

/// "আজ, সোমবার ৭" style for one-line mentions, with the month when it isn't this week.
String dutyWhen(DateTime d, DateTime today) {
  final diff = d.difference(today).inDays;
  final day = '${bnWeekFull[menuDay(d)]}, ${bnDayMonth(d)}';
  if (diff == 0) return 'আজ, $day';
  if (diff == 1) return 'কাল, $day';
  return day;
}

enum _Act { done, undone, swap, reassign }

/// Who does which chore on which day. Everyone sees it and ticks off their own duty;
/// managers set up duty types, tick anyone's duty and hand a day to someone else.
class DutyScreen extends ConsumerStatefulWidget {
  const DutyScreen({super.key});

  @override
  ConsumerState<DutyScreen> createState() => _DutyScreenState();
}

class _DutyScreenState extends ConsumerState<DutyScreen> {
  int _range = 1; // আজ / এই সপ্তাহ / তারিখ বাছুন
  late DateTime _day = todayBd();
  String? _filter; // duty type id, null = সব
  bool _mine = false;
  DutyBoard? _board;
  String? _error;

  (DateTime, DateTime) get _span {
    final today = todayBd();
    return switch (_range) {
      0 => (today, today),
      1 => (today, today.add(const Duration(days: 6))),
      _ => (_day, _day),
    };
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    final (from, to) = _span;
    try {
      final b = await loadDutyBoard(s.client, s.membership!.messId, s.user!.id, from, to);
      if (mounted) setState(() => _board = b);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _run(Future<void> Function() change, String done) async {
    try {
      await change();
      ref.invalidate(homeDataProvider);
      if (mounted) showSnack(context, done);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  void _setRange(int r) {
    setState(() => _range = r);
    _load();
  }

  void _moveDay(int by) {
    setState(() => _day = _day.add(Duration(days: by)));
    _load();
  }

  Future<void> _pickDay() async {
    final today = todayBd();
    final d = await showBnDatePicker(
      context,
      initial: _day,
      first: today.subtract(const Duration(days: 60)),
      last: today.add(const Duration(days: 60)),
      title: 'কোন দিনের duty',
    );
    if (d != null && d != _day) {
      setState(() => _day = d);
      _load();
    }
  }

  Future<void> _editType(DutyType? t) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => DutyTypeSheet(existing: t),
    );
    if (saved == true) {
      ref.invalidate(homeDataProvider);
      if (t != null && !_board!.types.any((x) => x.id == t.id)) _filter = null;
      await _load();
    }
  }

  Future<void> _openEntry(DutyEntry e, Map<String, MemberLite> people) async {
    final s = ref.read(sessionProvider);
    final me = s.user!.id;
    final manager = s.membership!.isManager;
    final b = _board!;
    final t = b.type(e.typeId)!;
    final today = todayBd();
    final mine = e.userId == me;
    final pending = b.swaps.any((w) => w.rosterId == e.id);
    final acts = <(_Act, String, IconData)>[
      if ((mine || manager) && !e.date.isAfter(today))
        e.done
            ? (_Act.undone, 'হয়নি, টিক সরান', Icons.undo_rounded)
            : (_Act.done, 'হয়ে গেছে', Icons.check_circle_outline_rounded),
      if (mine && !e.done && !e.date.isBefore(today) && !pending) (_Act.swap, 'বদলের অনুরোধ', Icons.swap_horiz_rounded),
      if (manager && !e.done && !e.date.isBefore(today)) (_Act.reassign, 'অন্য কাউকে দিন', Icons.person_outline),
    ];
    final who = people[e.userId]?.name ?? 'আগের member';
    final act = await showModalBottomSheet<_Act>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _Dot(t.color, size: 12),
                  const SizedBox(width: 10),
                  Text(t.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${dutyWhen(e.date, today)} · ${mine ? '$who (আপনি)' : who}',
                style: const TextStyle(fontSize: 14, color: AppColors.muted),
              ),
              if (e.done)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'হয়ে গেছে',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary),
                  ),
                ),
              if (pending)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('বদলের অনুরোধ পাঠানো আছে', style: TextStyle(fontSize: 14, color: AppColors.amber)),
                ),
              const SizedBox(height: 8),
              const Divider(height: 1, color: AppColors.line),
              if (acts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    e.date.isAfter(today)
                        ? 'যার duty সে বা manager দিনের দিন টিক দিতে পারবে।'
                        : 'শুধু যার duty সে বা manager টিক দিতে পারে।',
                    style: const TextStyle(fontSize: 14, color: AppColors.muted),
                  ),
                ),
              for (final (a, label, icon) in acts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: a == _Act.done ? AppColors.primary : AppColors.ink),
                  title: Text(
                    label,
                    style: TextStyle(
                      fontWeight: a == _Act.done ? FontWeight.w600 : FontWeight.w400,
                      color: a == _Act.done ? AppColors.primary : AppColors.ink,
                    ),
                  ),
                  onTap: () => Navigator.pop(c, a),
                ),
            ],
          ),
        ),
      ),
    );
    if (act == null || !mounted) return;
    final db = s.client;
    switch (act) {
      case _Act.done:
        await _run(() => markDutyDone(db, e.id, true), '${t.name}: হয়ে গেছে');
      case _Act.undone:
        await _run(() => markDutyDone(db, e.id, false), 'টিক সরানো হয়েছে');
      case _Act.swap:
        await _askSwap(e, people);
      case _Act.reassign:
        final to = await _pickPerson(
          people.values.where((m) => m.active && m.userId != e.userId).toList(),
          title: '${dutyWhen(e.date, today)}-এর ${t.name} কে করবে?',
        );
        if (to == null || !mounted) return;
        final until = await _pickUntil(e.date, t, to.name);
        if (until == null) return;
        if (until == e.date) {
          await _run(() => reassignDuty(db, e.id, to.userId), '${t.name} এখন ${to.name}-এর');
        } else {
          await _run(
            () => assignDutyRange(db, t.id, e.date, until, to.userId),
            '${dutyDayLabel(until, today)} পর্যন্ত ${t.name} ${to.name}-এর',
          );
        }
    }
  }

  Future<void> _askSwap(DutyEntry e, Map<String, MemberLite> people) async {
    final s = ref.read(sessionProvider);
    final t = _board!.type(e.typeId)!;
    final result = await showModalBottomSheet<(MemberLite, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _SwapSheet(
        title: '${dutyWhen(e.date, todayBd())}-এর ${t.name}',
        people: people.values.where((m) => m.active && m.userId != s.user!.id).toList(),
      ),
    );
    if (result == null) return;
    final (to, msg) = result;
    await _run(() => requestDutySwap(s.client, e.id, to.userId, msg), '${to.name}-কে অনুরোধ পাঠানো হয়েছে');
  }

  /// Just this day, a week, or up to a chosen date. Returns the last day, or null when cancelled.
  Future<DateTime?> _pickUntil(DateTime from, DutyType t, String who) async {
    final week = from.add(const Duration(days: 6));
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
              child: Text(
                '$who কত দিন ${t.name} করবে?',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.today_outlined),
              title: const Text('শুধু এই দিন'),
              onTap: () => Navigator.pop(c, 0),
            ),
            ListTile(
              leading: const Icon(Icons.date_range_outlined),
              title: const Text('এক সপ্তাহ'),
              subtitle: Text('${dutyDayLabel(week, todayBd())} পর্যন্ত'),
              onTap: () => Navigator.pop(c, 1),
            ),
            ListTile(
              leading: const Icon(Icons.edit_calendar_outlined),
              title: const Text('শেষ তারিখ বাছুন'),
              onTap: () => Navigator.pop(c, 2),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return null;
    if (choice == 0) return from;
    if (choice == 1) return week;
    final d = await showDatePicker(
      context: context,
      initialDate: week,
      firstDate: from,
      lastDate: from.add(const Duration(days: 60)),
      helpText: '$who কোন দিন পর্যন্ত করবে',
    );
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  Future<MemberLite?> _pickPerson(List<MemberLite> people, {required String title}) => showModalBottomSheet<MemberLite>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          for (final p in people)
            ListTile(leading: const Icon(Icons.person_outline), title: Text(p.name), onTap: () => Navigator.pop(c, p)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.user!.id;
    final manager = s.membership!.isManager;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final people = {for (final m in members) m.userId: m};
    final today = todayBd();
    final b = _board;

    String nameOf(String id, {bool full = false}) {
      final n = people[id]?.name ?? 'আগের member';
      return full ? n : firstName(n);
    }

    final shown = b?.entries
        .where((e) => (_filter == null || e.typeId == _filter) && (!_mine || e.userId == me))
        .toList();
    final days = <DateTime, List<DutyEntry>>{};
    for (final e in shown ?? const <DutyEntry>[]) {
      (days[e.date] ??= []).add(e);
    }
    // within a day, keep the order of the type chips
    final rank = {for (final (i, t) in (b?.types ?? const <DutyType>[]).indexed) t.id: i};
    for (final list in days.values) {
      list.sort((x, y) => (rank[x.typeId] ?? 0).compareTo(rank[y.typeId] ?? 0));
    }
    final picked = _filter == null ? null : b?.type(_filter!);

    return Scaffold(
      appBar: AppBar(title: const Text('Duty Roster')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
          children: [
            PillTabs(labels: const ['আজ', 'এই সপ্তাহ', 'তারিখ বাছুন'], index: _range, onChanged: _setRange),
            if (_range == 2) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  IconButton(onPressed: () => _moveDay(-1), icon: const Icon(Icons.chevron_left_rounded)),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _pickDay,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.calendar_month_outlined, size: 18, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Text(
                              '${bnWeekFull[menuDay(_day)]}, ${bnDayMonth(_day)}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(onPressed: () => _moveDay(1), icon: const Icon(Icons.chevron_right_rounded)),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (b != null && (b.types.isNotEmpty || manager))
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _TypeChip(
                      label: 'সব',
                      color: AppColors.ink,
                      selected: _filter == null,
                      onTap: () => setState(() => _filter = null),
                    ),
                    for (final t in b.types)
                      _TypeChip(
                        label: t.name,
                        color: t.color,
                        selected: _filter == t.id,
                        onTap: () => setState(() => _filter = _filter == t.id ? null : t.id),
                        onLongPress: manager ? () => _editType(t) : null,
                      ),
                    if (manager)
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: ActionChip(
                          onPressed: () => _editType(null),
                          avatar: const Icon(Icons.add_rounded, size: 18, color: AppColors.primary),
                          label: const Text('নতুন ধরন'),
                          labelStyle: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
                          side: const BorderSide(color: AppColors.primary),
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                      ),
                  ],
                ),
              ),
            if (picked != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${stepLabel(picked.step)}${picked.turnDays > 1 ? ' · একজন ${turnLabel(picked.turnDays, picked.step)}' : ''} · ${picked.rotation.where((u) => people[u]?.active ?? false).map(nameOf).join(' → ')}',
                      style: const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ),
                  if (manager)
                    TextButton.icon(
                      onPressed: () => _editType(picked),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('বদলান'),
                    ),
                ],
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _mine,
              onChanged: (v) => setState(() => _mine = v),
              title: const Text('শুধু আমার duty দেখান', style: TextStyle(fontSize: 15)),
            ),
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('আবার চেষ্টা করুন')),
            ] else if (b == null)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              for (final w in b.swaps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _SwapCard(
                    swap: w,
                    incoming: w.to == me,
                    otherName: nameOf(w.to == me ? w.from : w.to, full: true),
                    typeName: b.type(w.typeId)?.name ?? 'duty',
                    when: dutyWhen(w.date, today),
                    onAccept: () => _run(() => respondDutySwap(s.client, w.id, true), 'Duty বদল হয়েছে'),
                    onReject: () => _run(
                      () => respondDutySwap(s.client, w.id, false),
                      w.to == me ? 'অনুরোধ ফিরিয়ে দেওয়া হয়েছে' : 'অনুরোধ বাতিল হয়েছে',
                    ),
                  ),
                ),
              if (b.next != null && b.type(b.next!.typeId) != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _NextCard(
                    when: dutyWhen(b.next!.date, today),
                    typeName: b.type(b.next!.typeId)!.name,
                    canSwap: !b.swaps.any((w) => w.rosterId == b.next!.id),
                    onSwap: () => _askSwap(b.next!, people),
                  ),
                ),
              if (b.types.isEmpty)
                _Empty(
                  title: 'এখনো কোনো duty ঠিক করা হয়নি',
                  sub: manager
                      ? 'রান্না, পরিষ্কার, পানি আনা: "নতুন ধরন" দিয়ে যোগ করুন, app নিজে পালা সাজাবে।'
                      : 'Manager duty ঠিক করলে এখানে দেখা যাবে।',
                  action: manager
                      ? FilledButton(onPressed: () => _editType(null), child: const Text('নতুন ধরন'))
                      : null,
                )
              else if (days.isEmpty)
                const _Empty(title: 'এই তারিখে এই ধরনের কোনো duty নেই')
              else
                for (final MapEntry(key: d, value: list) in days.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _DayCard(
                      label: dutyDayLabel(d, today),
                      today: d == today,
                      children: [
                        for (final e in list)
                          _DutyRow(
                            type: b.type(e.typeId)!,
                            who: e.userId == me ? '${nameOf(e.userId)} (আপনি)' : nameOf(e.userId),
                            mine: e.userId == me,
                            done: e.done,
                            pending: b.swaps.any((w) => w.rosterId == e.id),
                            canTick: (e.userId == me || manager) && !d.isAfter(today),
                            onTick: () => _run(
                              () => markDutyDone(s.client, e.id, !e.done),
                              e.done ? 'টিক সরানো হয়েছে' : '${b.type(e.typeId)!.name}: হয়ে গেছে',
                            ),
                            onTap: () => _openEntry(e, people),
                          ),
                      ],
                    ),
                  ),
              if (manager && b.types.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'কোনো ধরন বদলাতে বা বন্ধ করতে উপরের chip চেপে ধরুন। কোনো দিনের duty অন্য কাউকে (এক বা কয়েক দিনের জন্য) দিতে সেই সারিতে চাপুন।',
                    style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, {this.size = 10});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Material(
      color: selected ? AppColors.ink : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: selected ? AppColors.ink : AppColors.field),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              _Dot(selected && label == 'সব' ? Colors.white : color, size: 8),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _NextCard extends StatelessWidget {
  const _NextCard({required this.when, required this.typeName, required this.canSwap, required this.onSwap});
  final String when, typeName;
  final bool canSwap;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
    decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(16)),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('আপনার পরের duty', style: TextStyle(fontSize: 13, color: AppColors.primaryDark)),
              const SizedBox(height: 2),
              Text(
                '$when · $typeName',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
              ),
            ],
          ),
        ),
        if (canSwap)
          TextButton(
            onPressed: onSwap,
            style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            child: const Text('বদলের অনুরোধ'),
          ),
      ],
    ),
  );
}

class _SwapCard extends StatelessWidget {
  const _SwapCard({
    required this.swap,
    required this.incoming,
    required this.otherName,
    required this.typeName,
    required this.when,
    required this.onAccept,
    required this.onReject,
  });
  final DutySwap swap;
  final bool incoming;
  final String otherName, typeName, when;
  final VoidCallback onAccept, onReject;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
    decoration: BoxDecoration(
      color: AppColors.amberSoft,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFF0DDB5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          incoming ? '$otherName duty বদলাতে চায়' : '$otherName-এর উত্তরের অপেক্ষায়',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.amber),
        ),
        const SizedBox(height: 2),
        Text(
          incoming ? '$when-এর $typeName আপনাকে করতে বলছে' : '$when-এর $typeName করতে বলেছেন',
          style: const TextStyle(fontSize: 14, color: AppColors.ink),
        ),
        if (swap.message != null) ...[
          const SizedBox(height: 4),
          Text('"${swap.message}"', style: const TextStyle(fontSize: 14, color: AppColors.muted)),
        ],
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: onReject,
              style: TextButton.styleFrom(foregroundColor: AppColors.muted),
              child: Text(incoming ? 'না' : 'অনুরোধ বাতিল'),
            ),
            if (incoming) ...[
              const SizedBox(width: 6),
              FilledButton(
                onPressed: onAccept,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                child: const Text('রাজি'),
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.label, required this.today, required this.children});
  final String label;
  final bool today;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: today ? AppColors.primary : AppColors.line, width: today ? 1.5 : 1),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: today ? AppColors.primary : AppColors.ink,
            ),
          ),
        ),
        ...children,
        const SizedBox(height: 4),
      ],
    ),
  );
}

class _DutyRow extends StatelessWidget {
  const _DutyRow({
    required this.type,
    required this.who,
    required this.mine,
    required this.done,
    required this.pending,
    required this.canTick,
    required this.onTick,
    required this.onTap,
  });
  final DutyType type;
  final String who;
  final bool mine, done, pending, canTick;
  final VoidCallback onTick, onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 6, 0),
      child: Row(
        children: [
          _Dot(type.color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              type.name,
              style: TextStyle(
                fontSize: 15,
                color: done ? AppColors.muted : AppColors.ink,
                decoration: done ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          if (pending) const Icon(Icons.swap_horiz_rounded, size: 18, color: AppColors.amber),
          const SizedBox(width: 4),
          Text(
            who,
            style: TextStyle(
              fontSize: 15,
              fontWeight: mine ? FontWeight.w700 : FontWeight.w500,
              color: mine ? AppColors.primary : AppColors.ink,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: canTick ? onTick : null,
            tooltip: done ? 'হয়ে গেছে' : 'হয়ে গেলে টিক দিন',
            icon: Icon(
              done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: done
                  ? AppColors.primary
                  : canTick
                  ? AppColors.muted
                  : AppColors.field,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, this.sub, this.action});
  final String title;
  final String? sub;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36),
    child: Column(
      children: [
        const Icon(Icons.event_available_outlined, size: 40, color: AppColors.muted),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        if (sub != null) ...[
          const SizedBox(height: 4),
          Text(
            sub!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: AppColors.muted),
          ),
        ],
        if (action != null) ...[const SizedBox(height: 14), action!],
      ],
    ),
  );
}

class _SwapSheet extends StatefulWidget {
  const _SwapSheet({required this.title, required this.people});
  final String title;
  final List<MemberLite> people;

  @override
  State<_SwapSheet> createState() => _SwapSheetState();
}

class _SwapSheetState extends State<_SwapSheet> {
  MemberLite? _to;
  final _msg = TextEditingController();

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('বদলের অনুরোধ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(widget.title, style: const TextStyle(fontSize: 14, color: AppColors.muted)),
            const SizedBox(height: 14),
            const FieldLabel('কাকে করতে বলবেন'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in widget.people)
                  ChoiceChip(label: Text(p.name), selected: _to == p, onSelected: (_) => setState(() => _to = p)),
              ],
            ),
            const SizedBox(height: 14),
            const FieldLabel('কিছু বলবেন? (ঐচ্ছিক)'),
            TextField(
              controller: _msg,
              maxLength: 200,
              decoration: const InputDecoration(hintText: 'যেমন: সেদিন পরীক্ষা আছে', counterText: ''),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _to == null ? null : () => Navigator.pop(context, (_to!, _msg.text)),
              child: const Text('অনুরোধ পাঠান'),
            ),
          ],
        ),
      ),
    ),
  );
}
