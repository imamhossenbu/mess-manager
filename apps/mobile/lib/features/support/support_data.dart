import 'dart:async';
import 'dart:io' show Platform;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Ticket categories: (database value, label, hint).
List<(String, String, String)> get ticketCategories => [
  for (final k in const ['accounts', 'app', 'account', 'suggestion'])
    (k, 'support.category.$k.label'.tr(), 'support.category.$k.hint'.tr()),
];

String ticketCategoryLabel(String c) =>
    ticketCategories.firstWhere((x) => x.$1 == c, orElse: () => (c, c, '')).$2;

/// (label, is it waiting on the user?) for a ticket status.
(String, bool) ticketStatusLook(String status) => switch (status) {
  'answered' => ('support.status.answered'.tr(), true),
  'closed' => ('support.status.closed'.tr(), false),
  _ => ('support.status.waiting'.tr(), false),
};

class SupportTicket {
  const SupportTicket({
    required this.id,
    required this.number,
    required this.subject,
    required this.category,
    required this.status,
    required this.updatedAt,
    this.lastBody,
  });
  final String id, subject, category, status;
  final int number;
  final DateTime updatedAt;
  final String? lastBody;

  factory SupportTicket.fromRow(Map r) {
    final msgs = (r['ticket_messages'] as List? ?? const []).cast<Map>()
      ..sort((a, b) => (a['created_at'] as String).compareTo(b['created_at'] as String));
    return SupportTicket(
      id: r['id'] as String,
      number: (r['number'] as num).toInt(),
      subject: r['subject'] as String,
      category: r['category'] as String,
      status: r['status'] as String,
      updatedAt: DateTime.parse(r['updated_at'] as String).toLocal(),
      lastBody: msgs.isEmpty ? null : msgs.last['body'] as String?,
    );
  }
}

/// One message in a ticket or in the manager's chat with the admin team.
class SupportMsg {
  const SupportMsg({
    required this.id,
    required this.fromTeam,
    required this.at,
    this.body,
    this.imageUrl,
    this.seenAt,
  });
  final String id;
  final bool fromTeam; // written by the admin team
  final DateTime at;
  final String? body, imageUrl;
  final DateTime? seenAt;

  factory SupportMsg.fromRow(Map r) => SupportMsg(
    id: r['id'] as String,
    fromTeam: r['is_admin'] as bool? ?? false,
    at: DateTime.parse(r['created_at'] as String).toLocal(),
    body: r['body'] as String?,
    imageUrl: r['image_url'] as String?,
    seenAt: r['seen_at'] == null ? null : DateTime.parse(r['seen_at'] as String).toLocal(),
  );
}

/// "Android 14" style label sent with a new ticket, to help the team reproduce problems.
String deviceLabel() {
  if (kIsWeb) return 'Web';
  try {
    final os = Platform.operatingSystem;
    final name = os == 'ios' ? 'iOS' : '${os[0].toUpperCase()}${os.substring(1)}';
    return '$name ${Platform.operatingSystemVersion}'.trim();
  } catch (_) {
    return '';
  }
}

/// My tickets, newest activity first. Internal team notes are hidden by the database.
Future<List<SupportTicket>> loadMyTickets(SupabaseClient db, String me) async {
  final rows = await db
      .from('support_tickets')
      .select('id, number, subject, category, status, updated_at, ticket_messages(body, created_at)')
      .eq('user_id', me)
      .order('updated_at', ascending: false)
      .limit(50);
  return [for (final r in rows) SupportTicket.fromRow(r)];
}

Future<String> openTicket(
  SupabaseClient db, {
  required String category,
  required String subject,
  required String body,
  required String appVersion,
}) async {
  final id = await db.rpc(
    'open_ticket',
    params: {
      'p_category': category,
      'p_subject': subject.trim(),
      'p_body': body.trim(),
      'p_app_version': appVersion,
      'p_device': deviceLabel(),
    },
  );
  return id as String;
}

Future<void> closeTicket(SupabaseClient db, String ticket) => db.rpc('close_ticket', params: {'p_ticket': ticket});

/// A live thread (a ticket, or the manager's admin chat): loads, follows inserts, sends.
class SupportThread extends ChangeNotifier {
  SupportThread._(this.db, this.me, this._table, this._key, this.id) {
    _start();
  }

  /// Messages of one ticket.
  factory SupportThread.ticket(SupabaseClient db, String me, String ticket) =>
      SupportThread._(db, me, 'ticket_messages', 'ticket_id', ticket);

  /// The manager's conversation with the admin team.
  factory SupportThread.adminChat(SupabaseClient db, String me, String conversation) =>
      SupportThread._(db, me, 'admin_messages', 'conversation_id', conversation);

  final SupabaseClient db;
  final String me, _table, _key, id;
  List<SupportMsg> items = const [];
  bool loading = true;
  String? error;
  RealtimeChannel? _channel;
  bool _disposed = false;

  bool get isTicket => _table == 'ticket_messages';

  Future<void> _start() async {
    await reload();
    _channel = db
        .channel('$_table:$id')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: _table,
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: _key, value: id),
          callback: (p) {
            if (p.newRecord['is_internal'] == true) return;
            final m = SupportMsg.fromRow(p.newRecord);
            if (items.any((e) => e.id == m.id)) return;
            items = [...items, m];
            if (m.fromTeam) markRead();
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
          .from(_table)
          .select(isTicket ? 'id, is_admin, body, image_url, created_at' : 'id, is_admin, body, image_url, seen_at, created_at')
          .eq(_key, id)
          .order('created_at')
          .limit(500);
      items = [for (final r in rows) SupportMsg.fromRow(r)];
      error = null;
      markRead();
    } catch (e) {
      error = e.toString();
    }
    loading = false;
    _notify();
  }

  /// Admin chat only: clears my unread count and marks the team's messages seen.
  void markRead() {
    if (isTicket) return;
    unawaited(db.rpc('mark_admin_conversation_read', params: {'p_conversation': id}).catchError((_) => null));
  }

  Future<void> send(String body) async {
    final row = await db
        .from(_table)
        .insert({_key: id, 'sender_id': me, 'body': body.trim()})
        .select(isTicket ? 'id, is_admin, body, image_url, created_at' : 'id, is_admin, body, image_url, seen_at, created_at')
        .single();
    final m = SupportMsg.fromRow(row);
    if (!items.any((e) => e.id == m.id)) items = [...items, m];
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_channel != null) db.removeChannel(_channel!);
    super.dispose();
  }
}

/// The manager's single conversation with the admin team (created on first use).
Future<String> myAdminConversation(SupabaseClient db) async => await db.rpc('my_admin_conversation') as String;

/// Unread messages from the admin team for the manager (0 when there is no conversation yet).
Future<int> adminChatUnread(SupabaseClient db, String me) async {
  final row = await db.from('admin_conversations').select('unread_for_manager').eq('manager_id', me).maybeSingle();
  return (row?['unread_for_manager'] as num?)?.toInt() ?? 0;
}
