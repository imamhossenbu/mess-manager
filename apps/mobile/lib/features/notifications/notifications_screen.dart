import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../chat/chat_data.dart' show chatClock, chatDayLabel;
import '../deposit/deposit_screen.dart';
import '../duty/duty_screen.dart';
import '../entry/entry_data.dart';
import '../entry/entry_detail_screen.dart';
import '../notices/notices_screen.dart';
import '../polls/polls_screen.dart';
import '../session/session_controller.dart';
import '../shared/shared_screen.dart';
import '../support/support_screens.dart';
import 'notifications_data.dart';
import 'push_service.dart';

/// Bottom-nav tab for a notification, or null when it opens a screen instead.
int? notificationTab(String type, Map<String, String> data) => switch (type) {
  'chat' || 'mention' => 3,
  'bazar' => 2,
  // older objection notifications carried no entry id: fall back to the list
  'objection' when data['entry_id'] == null => switch (data['entry_type']) {
    'bazar' => 2,
    'meal' => 1,
    _ => null,
  },
  _ => null,
};

/// Screen to push for a notification, or null.
Widget? notificationPage(String type, Map<String, String> data) => switch (type) {
  'notice' => const NoticesScreen(),
  'deposit' => const DepositScreen(),
  'duty' || 'duty_swap' => const DutyScreen(),
  'poll' => const PollsScreen(),
  'ticket_reply' => data['ticket_id'] == null ? const SupportScreen() : TicketScreen(ticketId: data['ticket_id']!),
  'admin_message' => const AdminChatScreen(),
  'objection' || 'comment' || 'objection_resolved' => switch ((entryTypeOf(data['entry_type']), data['entry_id'])) {
    (final t?, final id?) => EntryDetailScreen(type: t, id: id),
    (EntryType.deposit, _) => const DepositScreen(),
    (EntryType.sharedExpense, _) => const SharedScreen(),
    _ => null,
  },
  _ => null,
};

/// Opens what a notification is about: a home tab via [openTab], or a screen on top.
void openNotificationTarget(BuildContext context, String type, Map<String, String> data, ValueChanged<int> openTab) {
  final tab = notificationTab(type, data);
  if (tab != null) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    openTab(tab);
    return;
  }
  final page = notificationPage(type, data);
  if (page != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key, required this.onOpenTab});
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(notificationsProvider);
    final today = DateTime.now();
    final items = c.items;

    final children = <Widget>[];
    String? lastDay;
    for (final n in items) {
      final day = chatDayLabel(n.at, today);
      if (day != lastDay) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
            child: Text(
              day,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted),
            ),
          ),
        );
        lastDay = day;
      }
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _NotificationTile(
            n: n,
            onTap: () {
              c.markRead(n);
              openNotificationTarget(context, n.type, n.data, onOpenTab);
            },
            onDelete: () => c.remove(n),
          ),
        ),
      );
    }
    if (c.hasMore && items.isNotEmpty) {
      children.add(TextButton(onPressed: c.loadMore, child: const Text('আরও আগের notification')));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notification'),
        actions: [
          if (c.unread > 0) TextButton(onPressed: c.markAllRead, child: const Text('সব পড়া হয়েছে')),
          IconButton(
            tooltip: 'Notification settings',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationPrefsScreen())),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: c.reload,
        child: c.loading
            ? const Center(child: CircularProgressIndicator())
            : items.isEmpty
            ? ListView(
                children: [
                  if (c.error != null)
                    Padding(padding: const EdgeInsets.all(18), child: MessageBox(friendlyError(c.error!)))
                  else
                    const Padding(
                      padding: EdgeInsets.only(top: 120),
                      child: Column(
                        children: [
                          Icon(Icons.notifications_none_rounded, size: 56, color: AppColors.muted),
                          SizedBox(height: 12),
                          Text('এখনো কোনো notification নেই', style: TextStyle(fontSize: 16)),
                          SizedBox(height: 4),
                          Text(
                            'বাজার, notice, deposit, mention হলে এখানে দেখাবে',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                ],
              )
            : ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: children),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.n, required this.onTap, required this.onDelete});
  final AppNotification n;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = notificationLook(n.type);
    return Dismissible(
      key: ValueKey(n.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(color: AppColors.dueSoft, borderRadius: BorderRadius.circular(14)),
        child: const Icon(Icons.delete_outline_rounded, color: AppColors.due),
      ),
      child: Material(
        color: n.read ? Colors.white : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: n.read ? AppColors.line : Colors.transparent),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n.title,
                        style: TextStyle(fontSize: 15, fontWeight: n.read ? FontWeight.w500 : FontWeight.w700),
                      ),
                      if (n.body != null && n.body!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          n.body!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, color: AppColors.muted),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(chatClock(n.at), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    if (!n.read) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Which pushes to receive. The bell list keeps everything either way.
class NotificationPrefsScreen extends ConsumerStatefulWidget {
  const NotificationPrefsScreen({super.key});
  @override
  ConsumerState<NotificationPrefsScreen> createState() => _NotificationPrefsScreenState();
}

class _NotificationPrefsScreenState extends ConsumerState<NotificationPrefsScreen> {
  Set<String>? _muted;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = ref.read(sessionProvider);
    try {
      final m = await loadMutedCategories(s.client, s.user!.id);
      if (mounted) setState(() => _muted = m);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _toggle(String key, bool on) async {
    final before = {...?_muted};
    final next = {...before};
    on ? next.remove(key) : next.add(key);
    setState(() => _muted = next);
    final s = ref.read(sessionProvider);
    try {
      await saveMutedCategories(s.client, s.user!.id, next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _muted = before);
      showSnack(context, friendlyError(e), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final manager = s.membership?.isManager ?? false;
    final muted = _muted;
    final rows = pushCategories.where((c) => manager || !c.managerOnly).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Notification settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
        children: [
          if (!PushService.instance.enabled) ...[
            const MessageBox('এই build-এ phone-এ push চালু নেই। তবে bell-এ সব notification দেখতে পাবেন।', error: false),
            const SizedBox(height: 14),
          ],
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'কোনগুলো phone-এ আসবে',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted),
            ),
          ),
          if (_error != null)
            MessageBox(_error!)
          else if (muted == null)
            const Padding(
              padding: EdgeInsets.only(top: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.line),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (final (i, c) in rows.indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: 16, color: AppColors.line),
                      SwitchListTile(
                        value: !muted.contains(c.key),
                        onChanged: (on) => _toggle(c.key, on),
                        title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(c.hint, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          Text(
            'Support টিমের উত্তর আর admin-এর message সবসময় আসবে। বন্ধ করা জিনিসও bell-এ জমা থাকবে, '
            'শুধু phone-এ শব্দ করে আসবে না। ${bnDigits(90)} দিনের পুরনো পড়া notification নিজে থেকে মুছে যায়।',
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.5),
          ),
        ],
      ),
    );
  }
}
