import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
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

  static const _steps = [(1, 'প্রতিদিন'), (2, '২ দিন পরপর'), (3, '৩ দিন পরপর'), (7, 'সপ্তাহে একবার')];

  void _init(List<MemberLite> members) {
    if (_order != null) return;
    final active = members.where((m) => m.active).map((m) => m.userId).toList();
    final current = widget.existing?.rotation.where(active.contains).toList() ?? const <String>[];
    _order = [...current, ...active.where((u) => !current.contains(u))];
    if (widget.existing != null) _off.addAll(active.where((u) => !current.contains(u)));
  }

  Future<void> _save() async {
    final rotation = _order!.where((u) => !_off.contains(u)).toList();
    if (rotation.isEmpty) return setState(() => _error = 'অন্তত একজনকে পালায় রাখুন');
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
      appBar: AppBar(title: const Text('বাজারের পালা সাজান')),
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
              const Text('কত দিন পরপর পালা ঘুরবে', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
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
                      backgroundColor: Colors.white,
                      side: BorderSide(color: _step == n ? AppColors.primary : AppColors.field),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              const Text('কবে থেকে শুরু', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text('আজ (${bnDayMonth(today)})')),
                  ButtonSegment(value: true, label: Text('কাল (${bnDayMonth(today.add(const Duration(days: 1)))})')),
                ],
                selected: {_startTomorrow},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _startTomorrow = v.first),
              ),
              const SizedBox(height: 18),
              const Text('পালার ক্রম', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const Text(
                'টেনে উপরে-নিচে সরান। টিক তুলে দিলে সেই জন পালায় থাকবে না।',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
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
                        color: Colors.white,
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
                              ? const Text('পালায় নেই')
                              : Text(
                                  'প্রথম পালা: ${bnDayMonth(start.add(Duration(days: inTurn.indexOf(order[i]) * _step)))}',
                                ),
                          trailing: ReorderableDragStartListener(
                            index: i,
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.drag_handle_rounded, semanticLabel: 'সরান'),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const MessageBox(
                'সেভ করলে সামনের ৩০ দিনের পালা নতুন করে সাজানো হবে। যেগুলো হয়ে গেছে সেগুলো বদলাবে না।',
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
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: PrimaryButton(label: 'পালা সেভ করুন', loading: _saving, onPressed: _order == null ? null : _save),
        ),
      ),
    );
  }
}
