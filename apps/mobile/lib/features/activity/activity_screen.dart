import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart' show MemberLite, messMembersProvider;
import '../mess/home_data.dart' show todayBd;
import '../session/session_controller.dart';
import 'activity_data.dart';

/// Who changed what in the mess, newest first, filterable by kind.
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  int _filter = 0;
  List<Map<String, dynamic>>? _rows;
  bool _more = false, _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = _filter;
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final rows = await loadActivity(s.client, s.membership!.messId, tables: activityFilters[f].$2);
      if (mounted && f == _filter) {
        setState(() {
          _rows = rows;
          _more = activityHasMore(rows.length);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _loadMore() async {
    final rows = _rows;
    if (rows == null || rows.isEmpty || _loadingMore) return;
    setState(() => _loadingMore = true);
    final s = ref.read(sessionProvider);
    try {
      final next = await loadActivity(
        s.client,
        s.membership!.messId,
        tables: activityFilters[_filter].$2,
        before: rows.last['id'] as int,
      );
      if (mounted) {
        setState(() {
          _rows = [...rows, ...next];
          _more = activityHasMore(next.length);
        });
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _pick(int i) {
    if (i == _filter) return;
    setState(() {
      _filter = i;
      _rows = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final names = {for (final m in members) m.userId: m.name};
    final today = todayBd();
    final lines = [for (final r in _rows ?? const <Map<String, dynamic>>[]) describeActivity(r, names, today)];

    return Scaffold(
      appBar: AppBar(title: Text('activity.title'.tr())),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              children: [
                for (final (i, (label, _)) in activityFilters.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _Chip(label: label, selected: i == _filter, onTap: () => _pick(i)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                children: [
                  if (_error != null) ...[
                    MessageBox(_error!),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
                  ] else if (_rows == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (lines.isEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 60),
                      child: Column(
                        children: [
                          Icon(Icons.history_rounded, size: 44, color: AppColors.muted),
                          SizedBox(height: 10),
                          Text('activity.empty'.tr(), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    )
                  else ...[
                    for (final l in lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _Row(line: l, today: today),
                      ),
                    if (_more)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: OutlinedButton(
                          onPressed: _loadingMore ? null : _loadMore,
                          child: _loadingMore
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              : Text('activity.older'.tr()),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.line, required this.today});
  final ActivityLine line;
  final DateTime today;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.line),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(top: 7),
          decoration: BoxDecoration(color: line.color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: line.who,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(text: ' ${line.text}'),
                        ],
                      ),
                      style: const TextStyle(fontSize: 14, height: 1.45),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(activityTime(line.at, today), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
              if (line.hasDiff) ...[
                const SizedBox(height: 4),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (line.old != null)
                      _Tag(line.old!, bg: AppColors.dueSoft, fg: AppColors.dueInk, struck: true),
                    const Text('→', style: TextStyle(fontSize: 13)),
                    _Tag(line.now ?? '—', bg: AppColors.primarySoft, fg: AppColors.primaryDark),
                  ],
                ),
              ],
              const SizedBox(height: 4),
              Text(
                line.kind,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: line.color),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.bg, required this.fg, this.struck = false});
  final String text;
  final Color bg, fg;
  final bool struck;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        color: fg,
        fontWeight: struck ? FontWeight.w400 : FontWeight.w600,
        decoration: struck ? TextDecoration.lineThrough : null,
        decorationColor: fg,
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? AppColors.ink : AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: selected ? AppColors.ink : AppColors.field),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: selected ? AppColors.surface : AppColors.ink),
          ),
        ),
      ),
    ),
  );
}
