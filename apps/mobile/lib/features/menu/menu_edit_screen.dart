import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../mess/home_data.dart' show menuDay, todayBd;
import '../session/session_controller.dart';
import 'menu_data.dart';

/// Splits "ডাল, ভাত" into separate items.
List<String> splitMenuItems(String text) =>
    text.split(RegExp(r'[,،]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

/// Manager edits the menu one day at a time. Every change is saved at once.
class MenuEditScreen extends ConsumerStatefulWidget {
  const MenuEditScreen({super.key, required this.initial});
  final MenuWeek initial;

  @override
  ConsumerState<MenuEditScreen> createState() => _MenuEditScreenState();
}

class _MenuEditScreenState extends ConsumerState<MenuEditScreen> {
  late MenuWeek _m = widget.initial;
  late int _day = menuDay(todayBd());
  final _inputs = {for (final (k, _) in mealTimes) k: TextEditingController()};
  final _noFocus = FocusNode(skipTraversal: true);
  final _local = <(int, String), List<String>>{}; // edits not yet confirmed by a reload
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _inputs.values) {
      c.dispose();
    }
    _noFocus.dispose();
    super.dispose();
  }

  List<String> _items(int d, String meal) => _local[(d, meal)] ?? _m.items(d, meal);

  Future<void> _reload() async {
    final s = ref.read(sessionProvider);
    try {
      final m = await loadMenu(s.client, s.membership!.messId, _m.weekStart);
      if (mounted) {
        setState(() {
          _m = m;
          _local.clear();
        });
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _save(String meal, List<String> items) async {
    final s = ref.read(sessionProvider);
    final day = _day;
    setState(() {
      _local[(day, meal)] = items;
      _saving = true;
    });
    try {
      await setMenuItems(s.client, s.membership!.messId, _m.editWeek, day, meal, items);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
    await _reload();
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _add(String meal) async {
    final c = _inputs[meal]!;
    final current = _items(_day, meal);
    final fresh = splitMenuItems(c.text).where((i) => !current.contains(i)).toList();
    c.clear();
    if (fresh.isEmpty) return;
    await _save(meal, [...current, ...fresh]);
  }

  Future<void> _flags({bool? enabled, bool? repeat}) async {
    final s = ref.read(sessionProvider);
    setState(() => _saving = true);
    try {
      await setMenuFlags(s.client, s.membership!.messId, enabled: enabled, repeat: repeat);
      if (mounted && repeat == false) {
        showSnack(context, 'menu.edit.snackThisWeek'.tr(), kind: ToastKind.info);
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
    await _reload();
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _copy() async {
    FocusScope.of(context).requestFocus(_noFocus);
    final from = _day;
    final to = await showModalBottomSheet<List<int>>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _CopySheet(from: from),
    );
    if (to == null || to.isEmpty || !mounted) return;
    final s = ref.read(sessionProvider);
    setState(() => _saving = true);
    try {
      await copyMenuDay(s.client, s.membership!.messId, _m.editWeek, from, to);
      final where = to.length == 6
          ? 'menu.edit.everyone'.tr()
          : 'menu.edit.someDays'.tr(namedArgs: {'n': bnDigits(to.length)});
      if (mounted) showSnack(context, 'menu.edit.copied'.tr(namedArgs: {'day': weekdayFull(from), 'where': where}));
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
    await _reload();
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final today = menuDay(todayBd());

    return Scaffold(
      appBar: AppBar(
        title: Text('menu.editTitle'.tr()),
        bottom: _saving
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).requestFocus(_noFocus),
        behavior: HitTestBehavior.translucent,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
          children: [
            if (!_m.repeat)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'menu.edit.thisWeek'.tr(namedArgs: {'week': menuWeekLabel(_m.weekStart)}),
                  style: TextStyle(fontSize: 14, color: AppColors.muted),
                ),
              ),
            Row(
              children: [
                for (var d = 0; d < 7; d++) ...[
                  if (d > 0) const SizedBox(width: 6),
                  Expanded(
                    child: _DayPill(
                      label: weekdayShort(d),
                      selected: d == _day,
                      today: d == today,
                      onTap: () => setState(() => _day = d),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            Text(
              _day == today ? 'menu.edit.todayDay'.tr(namedArgs: {'day': weekdayFull(_day)}) : weekdayFull(_day),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (final (key, label) in mealTimes)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _MealBox(
                  label: label,
                  items: _items(_day, key),
                  input: _inputs[key]!,
                  onAdd: () => _add(key),
                  onRemove: (i) => _save(key, [..._items(_day, key)]..remove(i)),
                ),
              ),
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    value: _m.repeat,
                    onChanged: _saving ? null : (v) => _flags(repeat: v),
                    title: Text('menu.edit.repeatTitle'.tr(), style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('menu.edit.repeatSub'.tr()),
                  ),
                  Divider(height: 1, color: AppColors.lineSoft),
                  SwitchListTile(
                    value: _m.enabled,
                    onChanged: _saving ? null : (v) => _flags(enabled: v),
                    title: Text('menu.edit.showTitle'.tr(), style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('menu.edit.showSub'.tr()),
                  ),
                  Divider(height: 1, color: AppColors.lineSoft),
                  ListTile(
                    onTap: _saving ? null : _copy,
                    leading: Icon(Icons.copy_all_outlined, color: AppColors.primary),
                    title: Text(
                      'menu.edit.copyTo'.tr(namedArgs: {'day': weekdayShort(_day)}),
                      style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.primary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'menu.edit.footer'.tr(),
              style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  const _DayPill({required this.label, required this.selected, required this.today, required this.onTap});
  final String label;
  final bool selected, today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? AppColors.primary : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected || today ? AppColors.primary : AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 46,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected
                    ? Colors.white
                    : today
                    ? AppColors.primary
                    : AppColors.ink,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _MealBox extends StatelessWidget {
  const _MealBox({
    required this.label,
    required this.items,
    required this.input,
    required this.onAdd,
    required this.onRemove,
  });
  final String label;
  final List<String> items;
  final TextEditingController input;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (items.isEmpty)
          Text('menu.edit.nothing'.tr(), style: TextStyle(fontSize: 14, color: AppColors.muted))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final i in items)
                InputChip(
                  label: Text(i),
                  onDeleted: () => onRemove(i),
                  deleteButtonTooltipMessage: 'menu.edit.remove'.tr(namedArgs: {'item': i}),
                  backgroundColor: AppColors.primarySoft,
                  side: BorderSide.none,
                  labelStyle: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryDark,
                    fontFamily: kFontFamily,
                  ),
                  deleteIconColor: AppColors.primaryDark,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
            ],
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: input,
                maxLength: 120,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => onAdd(),
                decoration: InputDecoration(hintText: 'menu.edit.itemHint'.tr(), counterText: '', isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: onAdd,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
              child: Text('menu.edit.add'.tr()),
            ),
          ],
        ),
      ],
    ),
  );
}

class _CopySheet extends StatefulWidget {
  const _CopySheet({required this.from});
  final int from;

  @override
  State<_CopySheet> createState() => _CopySheetState();
}

class _CopySheetState extends State<_CopySheet> {
  final _to = <int>{};

  @override
  Widget build(BuildContext context) {
    final others = [
      for (var d = 0; d < 7; d++)
        if (d != widget.from) d,
    ];
    final all = _to.length == others.length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'menu.edit.copyWhich'.tr(namedArgs: {'day': weekdayFull(widget.from)}),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text('menu.edit.copyWarn'.tr(), style: TextStyle(fontSize: 13, color: AppColors.muted)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: Text('menu.edit.allDays'.tr()),
                  selected: all,
                  onSelected: (on) => setState(() => on ? _to.addAll(others) : _to.clear()),
                ),
                for (final d in others)
                  FilterChip(
                    label: Text(weekdayShort(d)),
                    selected: _to.contains(d),
                    onSelected: (on) => setState(() => on ? _to.add(d) : _to.remove(d)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: _to.isEmpty ? 'menu.edit.pickDays'.tr() : 'menu.edit.copy'.tr(),
              onPressed: _to.isEmpty ? null : () => Navigator.pop(context, (_to.toList()..sort())),
            ),
          ],
        ),
      ),
    );
  }
}
