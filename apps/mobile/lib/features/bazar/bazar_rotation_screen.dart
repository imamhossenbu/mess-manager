import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../duty/duty_schedule.dart';
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'bazar_data.dart';

/// Manager: bazar turns either every N days in an order, or days picked on the calendar.
class BazarRotationScreen extends ConsumerStatefulWidget {
  const BazarRotationScreen({super.key, this.existing});
  final BazarDuty? existing;

  @override
  ConsumerState<BazarRotationScreen> createState() => _BazarRotationScreenState();
}

class _BazarRotationScreenState extends ConsumerState<BazarRotationScreen> {
  List<String>? _order; // all active members, in turn order
  final Set<String> _off = {}; // members left out of the rotation
  late int _mode = (widget.existing?.isManual ?? false) ? 1 : 0; // 0 every N days, 1 calendar
  late int _step = widget.existing?.step ?? 1;
  DateTime _start = todayBd();
  Map<DateTime, String> _before = {}; // turns as saved
  Map<DateTime, String> _days = {}; // turns as now picked
  Set<DateTime> _done = {};
  bool _daysLoaded = false;
  bool _saving = false;
  String? _error;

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

  void _init(List<MemberLite> members) {
    if (_order != null) return;
    final active = members.where((m) => m.active).map((m) => m.userId).toList();
    final current = widget.existing?.rotation.where(active.contains).toList() ?? const <String>[];
    _order = [...current, ...active.where((u) => !current.contains(u))];
    if (widget.existing != null && !widget.existing!.isManual) {
      _off.addAll(active.where((u) => !current.contains(u)));
    }
  }

  Future<void> _save() async {
    final rotation = _order!.where((u) => !_off.contains(u)).toList();
    if (_mode == 0 && rotation.isEmpty) return setState(() => _error = 'bazar.rotation.needOne'.tr());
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
        await saveBazarRotation(
          s.client,
          mess: s.membership!.messId,
          existing: widget.existing,
          rotation: rotation,
          step: _step,
          start: _start,
        );
      } else {
        await saveBazarDays(
          s.client,
          mess: s.membership!.messId,
          existing: widget.existing,
          before: _before,
          days: _days,
        );
      }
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
          final start = _start;
          final active = all.where((m) => m.active).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            children: [
              PillTabs(labels: scheduleModeLabels(), index: _mode, onChanged: (i) => setState(() => _mode = i)),
              const SizedBox(height: 18),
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
                const SizedBox(height: 14),
                MessageBox('duty.schedule.daysNote'.tr(), error: false),
              ] else ...[
              Text('bazar.rotation.every_label'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              StepPicker(step: _step, onChanged: (n) => setState(() => _step = n)),
              const SizedBox(height: 18),
              Text('bazar.rotation.startLabel'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              StartDateField(date: _start, onChanged: (d) => setState(() => _start = d)),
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
              ],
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
