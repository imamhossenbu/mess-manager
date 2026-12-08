import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/language.dart';
import '../../core/theme.dart';
import '../session/session_controller.dart';

const notificationsPageSize = 40;

class AppNotification {
  AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.data,
    required this.at,
    required this.read,
    this.titleEn,
    this.bodyEn,
  });

  final String id;
  final String type;
  final String title;
  final String? body;
  final Map<String, String> data;
  final DateTime at;
  final bool read;
  final String? titleEn; // English copy; null for old rows and admin text
  final String? bodyEn;

  /// Title in the chosen language; Bangla when there is no English copy.
  String get displayTitle => appLanguage.value == AppLanguage.en ? (titleEn ?? title) : title;
  String? get displayBody => appLanguage.value == AppLanguage.en ? (bodyEn ?? body) : body;

  factory AppNotification.fromRow(Map<String, dynamic> r) => AppNotification(
    id: r['id'] as String,
    type: r['type'] as String,
    title: r['title'] as String,
    body: r['body'] as String?,
    data: ((r['data'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', '$v')),
    at: DateTime.parse(r['created_at'] as String).toLocal(),
    read: r['read_at'] != null,
    titleEn: r['title_en'] as String?,
    bodyEn: r['body_en'] as String?,
  );

  AppNotification markedRead() =>
      AppNotification(
        id: id,
        type: type,
        title: title,
        body: body,
        data: data,
        at: at,
        read: true,
        titleEn: titleEn,
        bodyEn: bodyEn,
      );
}

/// Icon and colour for a notification type.
(IconData, Color) notificationLook(String type) => switch (type) {
  'chat' || 'mention' => (Icons.alternate_email_rounded, AppColors.primary),
  'notice' => (Icons.campaign_outlined, AppColors.amber),
  'bazar' => (Icons.shopping_bag_outlined, AppColors.primary),
  'deposit' => (Icons.account_balance_wallet_outlined, AppColors.shared),
  'objection' => (Icons.report_gmailerrorred_rounded, AppColors.due),
  'objection_resolved' => (Icons.task_alt_rounded, AppColors.primary),
  'comment' => (Icons.forum_outlined, AppColors.primary),
  'duty' || 'duty_swap' => (Icons.checklist_rounded, AppColors.amber),
  'poll' => (Icons.how_to_vote_outlined, AppColors.amber),
  'ticket_reply' || 'admin_message' => (Icons.support_agent_rounded, AppColors.shared),
  'broadcast' => (Icons.campaign_rounded, AppColors.primary),
  _ => (Icons.notifications_none_rounded, AppColors.muted),
};

/// The signed-in user's notifications (newest first) with a live unread count.
class NotificationsController extends ChangeNotifier {
  NotificationsController(this.db, this.userId) {
    _start();
  }

  final SupabaseClient db;
  final String userId;

  List<AppNotification> items = [];
  int unread = 0;
  bool loading = true;
  bool hasMore = true;
  String? error;
  RealtimeChannel? _channel;
  bool _disposed = false;

  Future<void> _start() async {
    await reload();
    _channel = db
        .channel('notifications:$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: userId),
          callback: (p) {
            final n = AppNotification.fromRow(p.newRecord);
            if (items.any((e) => e.id == n.id)) return;
            items = [n, ...items];
            if (!n.read) unread++;
            _notify();
          },
        )
        .subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed && !loading) reload();
        });
  }

  Future<void> reload() async {
    try {
      final rows = await db
          .from('notifications')
          .select('id, type, title, body, title_en, body_en, data, created_at, read_at')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(notificationsPageSize);
      items = rows.map(AppNotification.fromRow).toList();
      hasMore = rows.length == notificationsPageSize;
      error = null;
      await _countUnread();
    } catch (e) {
      error = '$e';
    }
    loading = false;
    _notify();
  }

  Future<void> _countUnread() async {
    final res = await db
        .from('notifications')
        .select('id')
        .eq('user_id', userId)
        .isFilter('read_at', null)
        .count(CountOption.exact);
    unread = res.count;
  }

  Future<void> loadMore() async {
    if (!hasMore || items.isEmpty) return;
    final rows = await db
        .from('notifications')
        .select('id, type, title, body, title_en, body_en, data, created_at, read_at')
        .eq('user_id', userId)
        .lt('created_at', items.last.at.toUtc().toIso8601String())
        .order('created_at', ascending: false)
        .limit(notificationsPageSize);
    items = [...items, ...rows.map(AppNotification.fromRow)];
    hasMore = rows.length == notificationsPageSize;
    _notify();
  }

  Future<void> markRead(AppNotification n) async {
    if (n.read) return;
    items = [for (final e in items) e.id == n.id ? e.markedRead() : e];
    unread = (unread - 1).clamp(0, 1 << 30);
    _notify();
    await db.from('notifications').update({'read_at': DateTime.now().toUtc().toIso8601String()}).eq('id', n.id);
  }

  Future<void> markAllRead() async {
    if (unread == 0) return;
    items = [for (final e in items) e.read ? e : e.markedRead()];
    unread = 0;
    _notify();
    await db
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('user_id', userId)
        .isFilter('read_at', null);
  }

  /// Marks read whatever points at this chat message or type (e.g. after opening the chat).
  Future<void> markReadWhere(bool Function(AppNotification) test) async {
    final hit = items.where((e) => !e.read && test(e)).toList();
    for (final n in hit) {
      await markRead(n);
    }
  }

  Future<void> remove(AppNotification n) async {
    items = items.where((e) => e.id != n.id).toList();
    if (!n.read) unread = (unread - 1).clamp(0, 1 << 30);
    _notify();
    await db.from('notifications').delete().eq('id', n.id);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final c = _channel;
    if (c != null) unawaited(db.removeChannel(c));
    super.dispose();
  }
}

final notificationsProvider = ChangeNotifierProvider.autoDispose<NotificationsController>((ref) {
  final s = ref.watch(sessionProvider);
  return NotificationsController(s.client, s.user!.id);
});

// ------------------------------------------------------------------ preferences

/// A push category the user can turn off. [managerOnly] rows are hidden for members.
typedef PushCategory = ({String key, String title, String hint, bool managerOnly});

const pushCategories = <PushCategory>[
  (key: 'chat', title: 'Chat message', hint: 'Group chat-এ নতুন message', managerOnly: false),
  (key: 'mention', title: 'Mention', hint: 'কেউ আপনাকে বা @সবাই লিখলে', managerOnly: false),
  (key: 'notice', title: 'Notice', hint: 'নতুন notice দিলে', managerOnly: false),
  (key: 'bazar', title: 'বাজার', hint: 'বাজার যোগ হলে, নতুন meal rate', managerOnly: false),
  (key: 'deposit', title: 'Deposit', hint: 'আপনার নামে টাকা জমা হলে', managerOnly: false),
  (key: 'duty', title: 'Duty', hint: 'সকালে আজকের পালা, duty বদলের অনুরোধ', managerOnly: false),
  (key: 'poll', title: 'Poll', hint: 'নতুন poll এলে', managerOnly: false),
  (key: 'comment', title: 'Comment', hint: 'আপনার হিসাবে বা যেখানে আপনি লিখেছেন সেখানে নতুন comment, আপত্তির সমাধান', managerOnly: false),
  (key: 'objection', title: 'আপত্তি', hint: 'কোনো হিসাবে কেউ আপত্তি জানালে', managerOnly: true),
];

Future<Set<String>> loadMutedCategories(SupabaseClient db, String userId) async {
  final row = await db.from('notification_prefs').select('muted').eq('user_id', userId).maybeSingle();
  return {...((row?['muted'] as List?) ?? const []).cast<String>()};
}

Future<void> saveMutedCategories(SupabaseClient db, String userId, Set<String> muted) =>
    db.from('notification_prefs').upsert({'user_id': userId, 'muted': muted.toList()..sort()});
