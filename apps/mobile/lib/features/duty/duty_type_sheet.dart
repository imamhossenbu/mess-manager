import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show MemberLite, messMembersProvider;
import '../session/session_controller.dart';
import 'duty_data.dart';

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
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(List<MemberLite> active) async {
    final rotation = _order ?? [];
    if (_name.text.trim().isEmpty) return setState(() => _error = 'duty.type.nameRequired'.tr());
    if (rotation.isEmpty) return setState(() => _error = 'duty.type.rotationRequired'.tr());
    setState(() {
      _saving = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      await saveDutyType(
        s.client,
        mess: s.membership!.messId,
        existing: widget.existing,
        name: _name.text,
        step: _step,
        turnDays: _turn,
        rotation: rotation,
      );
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
              FieldLabel('duty.type.every'.tr()),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final st in {1, 2, 7, _step})
                    ChoiceChip(
                      label: Text(stepLabel(st)),
                      selected: _step == st,
                      onSelected: (_) => setState(() {
                        _step = st;
                        _turn = 1;
                      }),
                    ),
                ],
              ),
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
