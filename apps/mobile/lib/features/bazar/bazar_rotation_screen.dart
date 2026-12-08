import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'bazar_data.dart';

/// Manager: order who does bazar and how often; rebuilds the next 30 days of turns.
class BazarRotationScreen extends ConsumerStatefulWidget {
  const BazarRotationScreen({super.key, this.existing});
  final BazarDuty? existing;

  @override
  ConsumerState<BazarRotationScreen> createState() => _BazarRotationScreenState();
}

class _BazarRotationScreenState extends ConsumerState<BazarRotationScreen> {
  List<String>? _order; // all active members, in turn order
  final Set<String> _off = {}; // members left out of the rotation
  late int _step = widget.existing?.step ?? 1;
  bool _startTomorrow = false;
  bool _saving = false;
  String? _error;

  List<(int, String)> get _steps => [
    (1, 'bazar.rotation.daily'.tr()),
    (2, 'bazar.rotation.every'.tr(namedArgs: {'n': bnDigits(2)})),
    (3, 'bazar.rotation.every'.tr(namedArgs: {'n': bnDigits(3)})),
    (7, 'bazar.rotation.weekly'.tr()),
  ];

  void _init(List<MemberLite> members) {
    if (_order != null) return;
    final active = members.where((m) => m.active).map((m) => m.userId).toList();
    final current = widget.existing?.rotation.where(active.contains).toList() ?? const <String>[];
    _order = [...current, ...active.where((u) => !current.contains(u))];
    if (widget.existing != null) _off.addAll(active.where((u) => !current.contains(u)));
  }

  Future<void> _save() async {
    final rotation = _order!.where((u) => !_off.contains(u)).toList();
    if (rotation.isEmpty) return setState(() => _error = 'bazar.rotation.needOne'.tr());
    setState(() {
      _saving = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      final today = todayBd();
      await saveBazarRotation(
        s.client,
        mess: s.membership!.messId,
        existing: widget.existing,
        rotation: rotation,
        step: _step,
        start: _startTomorrow ? today.add(const Duration(days: 1)) : today,
      );
      ref.invalidate(homeDataProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(messMembersProvider);
    return Scaffold(
      appBar: AppBar(title: Text('bazar.rotation.title'.tr())),
      body: members.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Padding(padding: const EdgeInsets.all(18), child: MessageBox(friendlyError(e))),
        data: (all) {
          _init(all);
          final names = {for (final m in all) m.userId: m.name};
          final order = _order!;
          final inTurn = order.where((u) => !_off.contains(u)).toList();
          final today = todayBd();
          final start = _startTomorrow ? today.add(const Duration(days: 1)) : today;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            children: [
              Text('bazar.rotation.every_label'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (n, label) in _steps)
                    ChoiceChip(
                      label: Text(label),
                      selected: _step == n,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _step = n),
                      labelStyle: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _step == n ? Colors.white : AppColors.ink,
                      ),
                      selectedColor: AppColors.primary,
                      backgroundColor: AppColors.surface,
                      side: BorderSide(color: _step == n ? AppColors.primary : AppColors.field),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Text('bazar.rotation.startLabel'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              PillTabs(
                labels: [
                  'bazar.rotation.startToday'.tr(namedArgs: {'date': bnDayMonth(today)}),
                  'bazar.rotation.startTomorrow'.tr(namedArgs: {'date': bnDayMonth(today.add(const Duration(days: 1)))}),
                ],
                index: _startTomorrow ? 1 : 0,
                onChanged: (i) => setState(() => _startTomorrow = i == 1),
              ),
              const SizedBox(height: 18),
              Text('bazar.rotation.orderLabel'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(
                'bazar.rotation.orderHint'.tr(),
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: (from, to) => setState(() => order.insert(to, order.removeAt(from))),
                  children: [
                    for (var i = 0; i < order.length; i++)
                      Material(
                        key: ValueKey(order[i]),
                        color: AppColors.surface,
                        child: ListTile(
                          leading: Checkbox(
                            value: !_off.contains(order[i]),
                            onChanged: (v) => setState(() => v == true ? _off.remove(order[i]) : _off.add(order[i])),
                          ),
                          title: Text(
                            names[order[i]] ?? '',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: _off.contains(order[i]) ? AppColors.muted : AppColors.ink,
                            ),
                          ),
                          subtitle: _off.contains(order[i])
                              ? Text('bazar.rotation.notIn'.tr())
                              : Text(
                                  'bazar.rotation.firstTurn'.tr(
                                    namedArgs: {
                                      'date': bnDayMonth(start.add(Duration(days: inTurn.indexOf(order[i]) * _step))),
                                    },
                                  ),
                                ),
                          trailing: ReorderableDragStartListener(
                            index: i,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(Icons.drag_handle_rounded, semanticLabel: 'bazar.rotation.move'.tr()),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              MessageBox(
                'bazar.rotation.saveNote'.tr(),
                error: false,
              ),
              if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: PrimaryButton(label: 'bazar.rotation.save'.tr(), loading: _saving, onPressed: _order == null ? null : _save),
        ),
      ),
    );
  }
}
