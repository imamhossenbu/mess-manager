import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'notice_create_screen.dart';
import 'notice_detail_screen.dart';
import 'notices_data.dart';

/// (background, text) for a notice kind's chip.
(Color, Color) kindColors(NoticeKind k) => switch (k) {
  NoticeKind.urgent => (AppColors.dueSoft, AppColors.dueInk),
  NoticeKind.money => (AppColors.sharedSoft, AppColors.shared),
  NoticeKind.food => (AppColors.cream, AppColors.creamInk),
  NoticeKind.general => (AppColors.primarySoft, AppColors.primaryDark),
};

/// "Pinned · জরুরি" style chip.
class KindChip extends StatelessWidget {
  const KindChip({super.key, required this.notice});
  final Notice notice;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = kindColors(notice.kind);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (notice.pinned) ...[Icon(Icons.push_pin, size: 13, color: fg), const SizedBox(width: 3)],
          Text(
            [if (notice.pinned) 'Pinned', notice.kind.label].join(' · '),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    );
  }
}

String authorLine(Notice n) {
  final name = n.authorName ?? 'entry.formerMember'.tr();
  return n.authorIsManager ? '$name (Manager)' : name;
}

/// "৪ জন দেখেছে · ৩ comment"
String noticeStats(Notice n) => [
  if (n.seenBy.isNotEmpty) countLabel('notices.seenCount', n.seenBy.length),
  if (n.comments > 0) countLabel('notices.commentCount', n.comments),
].join(' · ');

class NoticesScreen extends ConsumerStatefulWidget {
  const NoticesScreen({super.key});

  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  List<Notice>? _list;
  String? _error;
  bool _showOld = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final list = await loadNotices(s.client, s.membership!.messId);
      if (mounted) setState(() => _list = list);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _open(Notice n) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => NoticeDetailScreen(initial: n)));
    ref.invalidate(homeDataProvider);
    await _load();
  }

  Future<void> _create() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const NoticeCreateScreen()));
    if (saved == true) {
      ref.invalidate(homeDataProvider);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.user!.id;
    final manager = s.membership!.isManager;
    final now = DateTime.now();
    final today = todayBd();
    final list = _list;
    final current = list?.where((n) => !n.expiredAt(now)).toList() ?? const <Notice>[];
    final old = list?.where((n) => n.expiredAt(now)).toList() ?? const <Notice>[];

    Widget card(Notice n) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: NoticeCard(notice: n, today: today, unread: !n.seenBy.contains(me), onTap: () => _open(n)),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Notice Board')),
      floatingActionButton: manager
          ? FloatingActionButton.extended(
              onPressed: _create,
              icon: const Icon(Icons.add_rounded),
              label: Text('notices.newNotice'.tr()),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 100),
          children: [
            if (_error != null) ...[
              MessageBox(_error!),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
            ] else if (list == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (current.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(
                    children: [
                      Icon(Icons.campaign_outlined, size: 44, color: AppColors.muted),
                      const SizedBox(height: 10),
                      Text('notices.none'.tr(), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(
                        manager
                            ? 'notices.noneManager'.tr()
                            : 'notices.noneMember'.tr(),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              for (final n in current) card(n),
              if (old.isNotEmpty) ...[
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _showOld = !_showOld),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
                    child: Row(
                      children: [
                        Text(
                          'notices.old'.tr(namedArgs: {'n': bnDigits(old.length)}),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.muted),
                        ),
                        const Spacer(),
                        Icon(_showOld ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.muted),
                      ],
                    ),
                  ),
                ),
                if (_showOld)
                  for (final n in old) card(n),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class NoticeCard extends StatelessWidget {
  const NoticeCard({super.key, required this.notice, required this.today, required this.unread, required this.onTap});
  final Notice notice;
  final DateTime today;
  final bool unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = notice;
    final urgent = n.kind == NoticeKind.urgent;
    final stats = noticeStats(n);
    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: n.pinned && urgent ? AppColors.due : AppColors.line,
          width: n.pinned && urgent ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  KindChip(notice: n),
                  const Spacer(),
                  if (unread) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: AppColors.due, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(noticeWhen(n.createdAt, today), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                n.title,
                style: TextStyle(fontSize: 16, fontWeight: unread ? FontWeight.w700 : FontWeight.w600, height: 1.35),
              ),
              if (n.body != null) ...[
                const SizedBox(height: 4),
                Text(
                  n.body!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.body),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(authorLine(n), style: TextStyle(fontSize: 13, color: AppColors.muted)),
                  ),
                  if (n.imagePath != null) ...[
                    Icon(Icons.image_outlined, size: 16, color: AppColors.muted),
                    const SizedBox(width: 8),
                  ],
                  if (stats.isNotEmpty) Text(stats, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
