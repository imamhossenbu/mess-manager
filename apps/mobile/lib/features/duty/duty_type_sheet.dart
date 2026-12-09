import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show MemberLite, messMembersProvider;
import '../mess/home_data.dart' show todayBd;
import '../session/session_controller.dart';
import 'duty_data.dart';
import 'duty_schedule.dart';

/// Manager adds a duty type (name, how often, who takes turns) or changes / stops one.
/// Pops true when something was saved.
class DutyTypeSheet extends ConsumerStatefulWidget {
  const DutyTypeSheet({super.key, this.existing});
  final DutyType? existing;

  @override
  ConsumerState<DutyTypeSheet> createState() => _DutyTypeSheetState();
}

class _DutyTypeSheetState extends ConsumerState<DutyTypeSheet> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late int _step = widget.existing?.step ?? 1;
  late int _turn = widget.existing?.turnDays ?? 1;
  List<String>? _order; // rotation in tap order
  late int _mode = (widget.existing?.manual ?? false) ? 1 : 0; // 0 every N days, 1 calendar
  DateTime _start = todayBd();
  Map<DateTime, String> _before = {};
  Map<DateTime, String> _days = {};
  Set<DateTime> _done = {};
  bool _daysLoaded = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _loadDays();
  }

  Future<void> _loadDays() async {
    final id = widget.existing?.id;
    if (id == null) return setState(() => _daysLoaded = true);
    try {
      final days = await loadDutyDays(ref.read(sessionProvider).client, id);
      if (!mounted) return;
      setState(() {
        _before = {for (final e in days.entries) e.key: e.value.user};
        _days = {..._before};
        _done = {for (final e in days.entries) if (e.value.done) e.key};
        _daysLoaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(List<MemberLite> active) async {
    final rotation = _order ?? [];
    if (_name.text.trim().isEmpty) return setState(() => _error = 'duty.type.nameRequired'.tr());
    if (_mode == 0 && rotation.isEmpty) return setState(() => _error = 'duty.type.rotationRequired'.tr());
    if (_mode == 1 && _days.keys.every(_done.contains)) {
      return setState(() => _error = 'duty.schedule.needDay'.tr());
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      if (_mode == 0) {
        await saveDutyType(
          s.client,
          mess: s.membership!.messId,
          existing: widget.existing,
          name: _name.text,
          step: _step,
          turnDays: _turn,
          rotation: rotation,
          start: _start,
        );
      } else {
        await saveDutyDays(
          s.client,
          mess: s.membership!.messId,
          id: widget.existing?.id,
          extra: {'name': _name.text.trim()},
          before: _before,
          days: _days,
        );
      }
      if (mounted) {
        showSnack(context, _editing
              ? 'duty.type.resaved'.tr()
              : 'duty.type.added'.tr(namedArgs: {'name': _name.text.trim()}));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _stop() async {
    final t = widget.existing!;
    final ok = await showConfirmDialog(
      context,
      title: 'duty.type.stopTitle'.tr(namedArgs: {'name': t.displayName}),
      message: 'duty.type.stopMessage'.tr(namedArgs: {'name': t.displayName}),
      confirmLabel: 'duty.type.stopConfirm'.tr(),
      danger: true,
    );
    if (!ok) return;
    setState(() => _saving = true);
    try {
      await stopDutyType(ref.read(sessionProvider).client, t.id);
      if (mounted) {
        showSnack(context, 'duty.type.stopped'.tr(namedArgs: {'name': t.displayName}));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final active = members.where((m) => m.active).toList();
    final ids = {for (final m in active) m.userId};
    // new type: everyone in join order; existing: its rotation (people still here)
    _order ??= members.isEmpty
        ? null
        : _editing
        ? widget.existing!.rotation.where(ids.contains).toList()
        : [for (final m in active) m.userId];
    final order = _order ?? const <String>[];
    final names = {for (final m in members) m.userId: m.name};

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _editing
                    ? 'duty.type.editTitle'.tr(namedArgs: {'name': widget.existing!.displayName})
                    : 'duty.type.newTitle'.tr(),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              FieldLabel('duty.type.name'.tr()),
              TextField(
                controller: _name,
                maxLength: 40,
                decoration: InputDecoration(hintText: 'duty.type.nameHint'.tr(), counterText: ''),
              ),
              const SizedBox(height: 14),
              PillTabs(labels: scheduleModeLabels(), index: _mode, onChanged: (i) => setState(() => _mode = i)),
              const SizedBox(height: 14),
              if (_mode == 1) ...[
                if (!_daysLoaded)
                  const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                else
                  DutyDayPicker(
                    members: active,
                    days: _days,
                    done: _done,
                    onChanged: (d) => setState(() => _days = d),
                  ),
                const SizedBox(height: 10),
                Text('duty.schedule.daysNote'.tr(), style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted)),
              ] else ...[
              FieldLabel('duty.type.every'.tr()),
              StepPicker(
                step: _step,
                onChanged: (n) => setState(() {
                  _step = n;
                  _turn = 1;
                }),
              ),
              const SizedBox(height: 14),
              FieldLabel('duty.schedule.start'.tr()),
              StartDateField(date: _start, onChanged: (d) => setState(() => _start = d)),
              const SizedBox(height: 14),
              FieldLabel('duty.type.how'.tr()),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text('duty.type.one'.tr()),
                    selected: _turn == 1,
                    onSelected: (_) => setState(() => _turn = 1),
                  ),
                  ChoiceChip(
                    label: Text(_step == 1 ? 'duty.type.groupDays'.tr() : 'duty.type.groupTimes'.tr()),
                    selected: _turn > 1,
                    onSelected: (_) => setState(() => _turn = _turn > 1 ? _turn : (_step == 1 ? 7 : 2)),
                  ),
                ],
              ),
              if (_turn > 1) ...[
                const SizedBox(height: 10),
                Text(
                  _step == 1 ? 'duty.type.keepDays'.tr() : 'duty.type.keepTimes'.tr(),
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final tu in {
                      ...(_step == 1 ? const [3, 4, 5, 7] : const [2, 3, 4]),
                      _turn,
                    })
                      ChoiceChip(
                        label: Text(turnLabel(tu, _step)),
                        selected: _turn == tu,
                        onSelected: (_) => setState(() => _turn = tu),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              FieldLabel('duty.type.who'.tr()),
              Text('duty.type.order'.tr(), style: TextStyle(fontSize: 13, color: AppColors.muted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in active)
                    FilterChip(
                      label: Text(
                        order.contains(m.userId) ? '${bnDigits(order.indexOf(m.userId) + 1)}. ${m.name}' : m.name,
                      ),
                      selected: order.contains(m.userId),
                      showCheckmark: false,
                      onSelected: (on) => setState(() {
                        final o = [...order];
                        on ? o.add(m.userId) : o.remove(m.userId);
                        _order = o;
                      }),
                    ),
                ],
              ),
              if (order.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'duty.type.summary'.tr(
                    namedArgs: {
                      'order': order
                          .map((u) => _turn > 1 ? '${names[u] ?? ''} (${turnLabel(_turn, _step)})' : names[u] ?? '')
                          .join(' → '),
                    },
                  ),
                  style: TextStyle(fontSize: 13, color: AppColors.ink),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                _editing
                    ? 'duty.type.hintEdit'.tr()
                    : 'duty.type.hintNew'.tr(),
                style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted),
              ),
              ],
              if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
              const SizedBox(height: 16),
              PrimaryButton(
                label: _editing ? 'duty.type.save'.tr() : 'duty.type.add'.tr(),
                loading: _saving,
                onPressed: () => _save(active),
              ),
              if (_editing) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _saving ? null : _stop,
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  child: Text('duty.type.stop'.tr(namedArgs: {'name': widget.existing!.displayName})),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
