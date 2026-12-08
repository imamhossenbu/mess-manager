import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../bazar/add_bazar_screen.dart' show ReceiptImage;
import '../meals/meal_data.dart' show MemberLite, initialOf, messMembersProvider;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'notice_create_screen.dart';
import 'notices_data.dart';
import 'notices_screen.dart' show KindChip, authorLine;

enum _Menu { pin, edit, delete }

/// One notice in full, who has seen it, and its comments. Opening it marks it seen.
class NoticeDetailScreen extends ConsumerStatefulWidget {
  const NoticeDetailScreen({super.key, required this.initial});
  final Notice initial;

  @override
  ConsumerState<NoticeDetailScreen> createState() => _NoticeDetailScreenState();
}

class _NoticeDetailScreenState extends ConsumerState<NoticeDetailScreen> {
  late Notice _n = widget.initial;
  List<NoticeComment>? _comments;
  final _input = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _markSeen();
    _loadComments();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _markSeen() async {
    final s = ref.read(sessionProvider);
    if (_n.seenBy.contains(s.user!.id)) return;
    try {
      await markNoticeSeen(s.client, _n.id);
      await _reload();
    } catch (_) {
      // seen marks are best effort
    }
  }

  Future<void> _reload() async {
    final s = ref.read(sessionProvider);
    final n = await loadNotice(s.client, s.membership!.messId, _n.id);
    if (!mounted) return;
    if (n == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _n = n);
    }
  }

  Future<void> _loadComments() async {
    try {
      final c = await loadNoticeComments(ref.read(sessionProvider).client, _n.id);
      if (mounted) setState(() => _comments = c);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final s = ref.read(sessionProvider);
    try {
      await addNoticeComment(s.client, s.membership!.messId, s.user!.id, _n.id, text);
      _input.clear();
      await _loadComments();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteComment(NoticeComment c) async {
    final ok = await showConfirmDialog(
      context,
      title: 'notices.deleteCommentTitle'.tr(),
      message: '"${c.body.length > 60 ? '${c.body.substring(0, 60)}…' : c.body}"',
      confirmLabel: 'notices.delete'.tr(),
      danger: true,
    );
    if (!ok) return;
    try {
      await deleteNoticeComment(ref.read(sessionProvider).client, c.id);
      await _loadComments();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  Future<void> _menu(_Menu m) async {
    final db = ref.read(sessionProvider).client;
    switch (m) {
      case _Menu.pin:
        try {
          await setNoticePinned(db, _n.id, !_n.pinned);
          if (mounted) showSnack(context, _n.pinned ? 'notices.unpinned'.tr() : 'notices.pinned'.tr());
          await _reload();
        } catch (e) {
          if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
        }
      case _Menu.edit:
        final saved = await Navigator.of(context)
            .push<bool>(MaterialPageRoute(builder: (_) => NoticeCreateScreen(existing: _n)));
        if (saved == true) await _reload();
      case _Menu.delete:
        final ok = await showConfirmDialog(
          context,
          title: 'notices.deleteTitle'.tr(),
          message: 'notices.deleteMessage'.tr(namedArgs: {'title': _n.title}),
          confirmLabel: 'notices.delete'.tr(),
          danger: true,
        );
        if (!ok) return;
        try {
          await deleteNotice(db, _n);
          ref.invalidate(homeDataProvider);
          if (mounted) {
            showSnack(context, 'notices.deleted'.tr());
            Navigator.of(context).pop();
          }
        } catch (e) {
          if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
        }
    }
  }

  void _showSeen(List<MemberLite> members) {
    final active = members.where((m) => m.active).toList();
    final seen = active.where((m) => _n.seenBy.contains(m.userId)).toList();
    final notYet = active.where((m) => !_n.seenBy.contains(m.userId)).toList();
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            children: [
              _SeenGroup(title: 'notices.seenTitle'.tr(namedArgs: {'n': bnDigits(seen.length)}), people: seen, seen: true),
              if (notYet.isNotEmpty) ...[
                const SizedBox(height: 12),
                _SeenGroup(title: 'notices.notSeenTitle'.tr(namedArgs: {'n': bnDigits(notYet.length)}), people: notYet, seen: false),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.user!.id;
    final manager = s.membership!.isManager;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final today = todayBd();
    final n = _n;
    final until = n.lastDay;
    final comments = _comments;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notice'),
        actions: [
          if (manager)
            PopupMenuButton<_Menu>(
              onSelected: _menu,
              itemBuilder: (_) => [
                PopupMenuItem(value: _Menu.pin, child: Text(n.pinned ? 'notices.menuUnpin'.tr() : 'notices.menuPin'.tr())),
                PopupMenuItem(value: _Menu.edit, child: Text('notices.menuEdit'.tr())),
                PopupMenuItem(
                  value: _Menu.delete,
                  child: Text('notices.delete'.tr(), style: TextStyle(color: AppColors.danger)),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await _reload();
                await _loadComments();
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                children: [
                  Row(children: [KindChip(notice: n)]),
                  const SizedBox(height: 10),
                  Text(n.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.3)),
                  const SizedBox(height: 6),
                  Text(
                    '${authorLine(n)} · ${noticeWhen(n.createdAt, today)}',
                    style: TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                  if (until != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      n.expiredAt(DateTime.now())
                          ? 'notices.wasShown'.tr(namedArgs: {'day': bnDayMonth(until)})
                          : 'notices.staysOn'.tr(namedArgs: {'until': showUntil(until, today)}),
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ],
                  if (n.body != null) ...[
                    const SizedBox(height: 14),
                    SelectableText(n.body!, style: const TextStyle(fontSize: 16, height: 1.6)),
                  ],
                  if (n.imagePath != null) ...[
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          fullscreenDialog: true,
                          builder: (_) => Scaffold(
                            backgroundColor: Colors.black,
                            appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
                            body: InteractiveViewer(
                              child: Center(
                                child: ReceiptImage(path: n.imagePath!, bucket: 'notice-images', fit: BoxFit.contain),
                              ),
                            ),
                          ),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          height: 220,
                          width: double.infinity,
                          child: ReceiptImage(path: n.imagePath!, bucket: 'notice-images'),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: members.isEmpty ? null : () => _showSeen(members),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(Icons.visibility_outlined, size: 18, color: AppColors.muted),
                          const SizedBox(width: 6),
                          Text(
                            countLabel('notices.seenCount', n.seenBy.length),
                            style: TextStyle(fontSize: 14, color: AppColors.muted),
                          ),
                          Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 20, color: AppColors.line),
                  Text(
                    comments == null || comments.isEmpty ? 'Comment' : 'Comment (${bnDigits(comments.length)})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (comments == null)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (comments.isEmpty)
                    Text(
                      'notices.noComments'.tr(),
                      style: TextStyle(fontSize: 14, color: AppColors.muted),
                    )
                  else
                    for (final c in comments)
                      _CommentTile(
                        comment: c,
                        today: today,
                        mine: c.authorId == me,
                        onDelete: c.authorId == me || manager ? () => _deleteComment(c) : null,
                      ),
                ],
              ),
            ),
          ),
          _CommentBar(controller: _input, sending: _sending, onSend: _send),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment, required this.today, required this.mine, this.onDelete});
  final NoticeComment comment;
  final DateTime today;
  final bool mine;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final name = comment.authorName ?? 'entry.formerMember'.tr();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.primarySoft,
            child: Text(
              initialOf(name),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onLongPress: onDelete,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                decoration: BoxDecoration(
                  color: mine ? AppColors.primarySoft : AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: mine ? AppColors.primarySoft : AppColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            mine ? 'notices.commentYou'.tr(namedArgs: {'name': name}) : name,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          noticeWhen(comment.createdAt, today),
                          style: TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(comment.body, style: const TextStyle(fontSize: 15, height: 1.45)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentBar extends StatelessWidget {
  const _CommentBar({required this.controller, required this.sending, required this.onSend});
  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
    child: SafeArea(
      top: false,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: 'notices.commentHint'.tr(), counterText: '', isDense: true),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            onPressed: sending ? null : onSend,
            icon: sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send_rounded),
          ),
        ],
      ),
    ),
  );
}

class _SeenGroup extends StatelessWidget {
  const _SeenGroup({required this.title, required this.people, required this.seen});
  final String title;
  final List<MemberLite> people;
  final bool seen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      for (final p in people)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(
                seen ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: seen ? AppColors.primary : AppColors.muted,
              ),
              const SizedBox(width: 10),
              Text(p.name, style: const TextStyle(fontSize: 15)),
            ],
          ),
        ),
    ],
  );
}
