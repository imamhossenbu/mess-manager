import 'dart:async';
import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../../core/language.dart';
import '../session/session_controller.dart';

const chatPageSize = 50;
const chatReactions = ['👍', '❤️', '😂', '😮', '🙏'];

/// Every word that means "tell everyone" when typed after @. Members may use either
/// app language, so the parser accepts all of them. This is data matching, not UI text.
const mentionAllWords = {'সবাই', 'all'};

/// "@all" / "@সবাই" as a whole word: not part of an email ("a@all.com") and not followed
/// by a letter, mark, digit or underscore.
final mentionAllRe = RegExp(
  '(?<![\\p{L}\\p{M}\\p{N}_])@(?:${mentionAllWords.map(RegExp.escape).join('|')})(?![\\p{L}\\p{M}\\p{N}_])',
  caseSensitive: false,
  unicode: true,
);

/// The word shown in the composer's suggestion, in the current language.
String get mentionAllWord => 'chat.mentionAllWord'.tr();

class ChatMsg {
  ChatMsg({
    required this.id,
    required this.senderId,
    required this.type,
    required this.body,
    required this.mediaPath,
    required this.replyTo,
    required this.mentionAll,
    required this.deleted,
    required this.at,
    this.bodyEn,
    this.editedAt,
    this.duration,
    this.pending = false,
    this.failed = false,
  });

  final String id;
  final String? senderId; // null = system
  final String type; // text, image, voice, system
  final String? body;
  final String? bodyEn; // English copy of a system line only
  final String? mediaPath;
  final String? replyTo;
  final bool mentionAll;
  final bool deleted;
  final DateTime at;
  final DateTime? editedAt;
  final int? duration; // voice, seconds
  final bool pending; // sent, not yet confirmed
  final bool failed;

  bool get isSystem => type == 'system' || senderId == null;

  /// Text to show. Only system lines have an English copy; what a person typed is never swapped.
  String? get displayBody => isSystem && !deleted && appLanguage.value == AppLanguage.en ? (bodyEn ?? body) : body;

  /// Own text messages can be edited for 15 minutes, like other chat apps.
  bool canEdit(String me, DateTime now) =>
      senderId == me && type == 'text' && !deleted && !pending && !failed && now.difference(at).inMinutes < 15;

  factory ChatMsg.fromRow(Map<String, dynamic> r) => ChatMsg(
    id: r['id'] as String,
    senderId: r['sender_id'] as String?,
    type: r['type'] as String? ?? 'text',
    body: r['body'] as String?,
    bodyEn: r['body_en'] as String?,
    mediaPath: r['media_url'] as String?,
    replyTo: r['reply_to'] as String?,
    mentionAll: r['mention_all'] as bool? ?? false,
    deleted: r['deleted_at'] != null,
    at: DateTime.parse(r['created_at'] as String).toLocal(),
    editedAt: r['edited_at'] == null ? null : DateTime.parse(r['edited_at'] as String).toLocal(),
    duration: r['media_duration'] as int?,
  );
}

/// Read state of one member: how far they have received and looked.
typedef ReadMark = ({DateTime? delivered, DateTime? seen});

enum Tick { pending, failed, sent, delivered, seen }

/// Ticks on my own message: seen when every other active member has looked past it.
Tick tickFor(ChatMsg m, String me, Iterable<String> others, Map<String, ReadMark> marks) {
  if (m.failed) return Tick.failed;
  if (m.pending) return Tick.pending;
  final list = others.where((u) => u != me).toList();
  if (list.isEmpty) return Tick.sent;
  bool all(DateTime? Function(ReadMark) f) => list.every((u) {
    final t = marks[u] == null ? null : f(marks[u]!);
    return t != null && !t.isBefore(m.at);
  });
  if (all((r) => r.seen)) return Tick.seen;
  if (all((r) => r.delivered ?? r.seen)) return Tick.delivered;
  return Tick.sent;
}

/// Names a message mentions, by matching "@Full Name" against members (longest first).
({List<String> users, bool all}) findMentions(String body, Map<String, String> activeNames) {
  final users = <String>[];
  final names = activeNames.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
  var rest = body;
  for (final e in names) {
    final tag = '@${e.value}';
    if (e.value.trim().isNotEmpty && rest.contains(tag)) {
      users.add(e.key);
      rest = rest.replaceAll(tag, ' ');
    }
  }
  return (users: users, all: mentionAllRe.hasMatch(rest));
}

/// The "@part" being typed right before the cursor, or null.
String? mentionQuery(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  final before = text.substring(0, cursor);
  final at = before.lastIndexOf('@');
  if (at < 0) return null;
  if (at > 0 && !RegExp(r'\s').hasMatch(before[at - 1])) return null;
  final q = before.substring(at + 1);
  if (q.contains('\n') || q.length > 20 || q.startsWith(' ')) return null;
  return q;
}

/// "আজ", "গতকাল" or "৫ ডিসেম্বর" for the day separators.
String chatDayLabel(DateTime d, DateTime today) {
  final day = DateTime(d.year, d.month, d.day);
  final diff = DateTime(today.year, today.month, today.day).difference(day).inDays;
  if (diff == 0) return 'common.today'.tr();
  if (diff == 1) return 'chat.yesterday'.tr();
  return day.year == today.year ? bnDayMonth(day) : '${bnDayMonth(day)} ${bnDigits(day.year)}';
}

/// 10:12 style clock in Bangla digits (12-hour, like the design).
String chatClock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return bnDigits('$h:${t.minute.toString().padLeft(2, '0')}');
}

/// The mess group chat: loads the latest page, then follows changes in realtime.
class ChatController extends ChangeNotifier {
  ChatController(this.db, this.messId) {
    _start();
  }

  final SupabaseClient db;
  final String messId;

  final List<ChatMsg> messages = []; // oldest first
  final Map<String, String> names = {}; // everyone who was ever in the mess
  final Set<String> activeMembers = {};
  final Map<String, Map<String, String>> reactions = {}; // message -> user -> emoji
  final Map<String, ReadMark> marks = {};
  final Map<String, ChatMsg> _extra = {}; // replied-to messages older than the loaded page
  final Map<String, DateTime> _typing = {};
  final Map<String, (String, DateTime)> _signed = {};

  bool loading = true;
  bool loadingOlder = false;
  bool hasMore = false;
  String? error;
  bool active = false; // chat tab on screen

  RealtimeChannel? _channel;
  Timer? _typingTimer;
  DateTime? _lastTypingSent;
  bool _disposed = false;

  String get me => db.auth.currentUser!.id;

  /// A member's name for display: the saved name, or a note when there is none
  /// (resolved here, not at load, so it follows a language switch).
  String displayName(String id) {
    final n = names[id];
    if (n == null) return 'chat.formerMember'.tr();
    return n.isEmpty ? 'chat.noName'.tr() : n;
  }

  Map<String, String> get activeNames => {
    for (final u in activeMembers)
      if (u != me && (names[u] ?? '').isNotEmpty) u: names[u]!,
  };

  List<String> get typingNames {
    final now = DateTime.now();
    return [
      for (final e in _typing.entries)
        if (now.difference(e.value).inSeconds < 5 && e.key != me) displayName(e.key),
    ].where((n) => n.isNotEmpty).toList();
  }

  int get unread {
    final seen = marks[me]?.seen;
    return messages.where((m) => m.senderId != me && !m.isSystem && (seen == null || m.at.isAfter(seen))).length;
  }

  ChatMsg? byId(String? id) {
    if (id == null) return null;
    return messages.where((m) => m.id == id).firstOrNull ?? _extra[id];
  }

  Future<void> _start() async {
    await reload();
    _subscribe();
  }

  static const _cols =
      'id, sender_id, type, body, body_en, media_url, media_duration, reply_to, mention_all, edited_at, deleted_at, created_at';

  Future<void> reload() async {
    try {
      final r = await Future.wait<dynamic>([
        db
            .from('chat_messages')
            .select(_cols)
            .eq('mess_id', messId)
            .order('created_at', ascending: false)
            .limit(chatPageSize),
        db.from('mess_members').select('user_id, left_at, profiles(full_name)').eq('mess_id', messId),
        db.from('chat_read_state').select('user_id, last_delivered_at, last_seen_at').eq('mess_id', messId),
      ]);
      final rows = (r[0] as List).cast<Map<String, dynamic>>();
      names.clear();
      activeMembers.clear();
      for (final m in (r[1] as List).cast<Map<String, dynamic>>()) {
        final u = m['user_id'] as String;
        final n = ((m['profiles'] as Map?)?['full_name'] as String?)?.trim();
        names[u] = n ?? '';
        if (m['left_at'] == null) activeMembers.add(u);
      }
      marks.clear();
      for (final m in (r[2] as List).cast<Map<String, dynamic>>()) {
        marks[m['user_id'] as String] = _markOf(m);
      }
      final pending = messages.where((m) => m.pending || m.failed).toList();
      messages
        ..clear()
        ..addAll(rows.reversed.map(ChatMsg.fromRow))
        ..addAll(pending.where((p) => rows.every((r) => r['id'] != p.id)));
      hasMore = rows.length == chatPageSize;
      await _loadReactions(messages.map((m) => m.id).toList(), replace: true);
      await _loadReplies();
      error = null;
    } catch (e) {
      error = '$e';
    }
    loading = false;
    _notify();
    if (active) {
      markSeen();
    } else {
      markDelivered();
    }
  }

  /// App is open but the chat tab is not: tell senders their messages reached this phone (✓✓ grey).
  void markDelivered() {
    final last = messages.where((m) => m.senderId != me && !m.isSystem).lastOrNull;
    final got = marks[me]?.delivered;
    if (last == null || (got != null && !last.at.isAfter(got))) return;
    final now = DateTime.now();
    marks[me] = (delivered: now, seen: marks[me]?.seen);
    db.rpc('mark_chat_read', params: {'p_mess': messId, 'p_seen': false}).then((_) {}, onError: (_) {});
  }

  Future<void> loadOlder() async {
    if (loadingOlder || !hasMore || messages.isEmpty) return;
    loadingOlder = true;
    _notify();
    try {
      final oldest = messages.firstWhere((m) => !m.pending && !m.failed, orElse: () => messages.first);
      final rows =
          (await db
                      .from('chat_messages')
                      .select(_cols)
                      .eq('mess_id', messId)
                      .lt('created_at', oldest.at.toUtc().toIso8601String())
                      .order('created_at', ascending: false)
                      .limit(chatPageSize)
                  as List)
              .cast<Map<String, dynamic>>();
      final older = rows.reversed.map(ChatMsg.fromRow).where((m) => byId(m.id) == null || _extra.containsKey(m.id));
      messages.insertAll(0, older.toList());
      for (final m in older) {
        _extra.remove(m.id);
      }
      hasMore = rows.length == chatPageSize;
      await _loadReactions(rows.map((r) => r['id'] as String).toList());
      await _loadReplies();
    } catch (_) {}
    loadingOlder = false;
    _notify();
  }

  Future<void> _loadReactions(List<String> ids, {bool replace = false}) async {
    if (replace) reactions.clear();
    if (ids.isEmpty) return;
    final rows =
        (await db.from('chat_reactions').select('message_id, user_id, emoji').inFilter('message_id', ids) as List)
            .cast<Map<String, dynamic>>();
    for (final r in rows) {
      (reactions[r['message_id'] as String] ??= {})[r['user_id'] as String] = r['emoji'] as String;
    }
  }

  Future<void> _loadReplies() async {
    final missing = {
      for (final m in messages)
        if (m.replyTo != null && byId(m.replyTo) == null) m.replyTo!,
    };
    if (missing.isEmpty) return;
    final rows = (await db.from('chat_messages').select(_cols).inFilter('id', missing.toList()) as List)
        .cast<Map<String, dynamic>>();
    for (final r in rows) {
      final m = ChatMsg.fromRow(r);
      _extra[m.id] = m;
    }
  }

  static ReadMark _markOf(Map<String, dynamic> m) => (
    delivered: m['last_delivered_at'] == null ? null : DateTime.parse(m['last_delivered_at'] as String).toLocal(),
    seen: m['last_seen_at'] == null ? null : DateTime.parse(m['last_seen_at'] as String).toLocal(),
  );

  void _subscribe() {
    if (_disposed) return;
    _channel = db
        .channel('chat:$messId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat_messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'mess_id', value: messId),
          callback: _onMessage,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat_reactions',
          callback: _onReaction,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat_read_state',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'mess_id', value: messId),
          callback: (p) {
            final r = p.newRecord;
            if (r['user_id'] == null) return;
            marks[r['user_id'] as String] = _markOf(r);
            _notify();
          },
        )
        .onBroadcast(
          event: 'typing',
          callback: (p) {
            final u = p['user'] as String?;
            if (u == null || u == me) return;
            _typing[u] = DateTime.now();
            _notify();
            _typingTimer?.cancel();
            _typingTimer = Timer(const Duration(seconds: 5), _notify);
          },
        )
        .subscribe((status, _) {
          // after a reconnect, catch up on whatever was missed
          if (status == RealtimeSubscribeStatus.subscribed && !loading) reload();
        });
  }

  void _onMessage(PostgresChangePayload p) {
    if (p.eventType == PostgresChangeEvent.delete) {
      messages.removeWhere((m) => m.id == p.oldRecord['id']);
      _notify();
      return;
    }
    final m = ChatMsg.fromRow(p.newRecord);
    final i = messages.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      messages[i] = m;
    } else {
      messages.add(m);
      messages.sort((a, b) => a.at.compareTo(b.at));
      if (m.senderId != null) _typing.remove(m.senderId);
      if (m.replyTo != null && byId(m.replyTo) == null) _loadReplies().then((_) => _notify());
      if (m.senderId != me) {
        if (active) {
          markSeen();
        } else {
          markDelivered();
        }
      }
    }
    _notify();
  }

  void _onReaction(PostgresChangePayload p) {
    final r = p.eventType == PostgresChangeEvent.delete ? p.oldRecord : p.newRecord;
    final msg = r['message_id'] as String?;
    final user = r['user_id'] as String?;
    if (msg == null || user == null) {
      // a delete without the full old row: reload this page's reactions
      _loadReactions(messages.map((m) => m.id).toList(), replace: true).then((_) => _notify());
      return;
    }
    if (byId(msg) == null) return;
    if (p.eventType == PostgresChangeEvent.delete) {
      reactions[msg]?.remove(user);
    } else {
      (reactions[msg] ??= {})[user] = r['emoji'] as String;
    }
    _notify();
  }

  /// Where the "N টি না পড়া message" line goes: my last look before opening the chat.
  DateTime? unreadSince;

  void setActive(bool on) {
    if (active == on) return;
    active = on;
    if (on) {
      unreadSince = unread > 0 ? marks[me]?.seen ?? DateTime(2000) : null;
      markSeen();
    }
  }

  /// Who has seen / only received one of my messages (for "Message info").
  ({List<(String, DateTime)> seen, List<(String, DateTime)> delivered}) readersOf(ChatMsg m) {
    final seen = <(String, DateTime)>[];
    final delivered = <(String, DateTime)>[];
    for (final u in activeMembers) {
      if (u == me) continue;
      final r = marks[u];
      if (r?.seen != null && !r!.seen!.isBefore(m.at)) {
        seen.add((u, r.seen!));
      } else if (r?.delivered != null && !r!.delivered!.isBefore(m.at)) {
        delivered.add((u, r.delivered!));
      }
    }
    return (seen: seen, delivered: delivered);
  }

  DateTime? _lastSeenCall;

  void markSeen() {
    final last = messages.where((m) => !m.pending).lastOrNull;
    final seen = marks[me]?.seen;
    if (last == null || (seen != null && !last.at.isAfter(seen))) return;
    final now = DateTime.now();
    if (_lastSeenCall != null && now.difference(_lastSeenCall!).inMilliseconds < 800) return;
    _lastSeenCall = now;
    marks[me] = (delivered: now, seen: now);
    _notify();
    db.rpc('mark_chat_read', params: {'p_mess': messId}).then((_) {}, onError: (_) {});
  }

  void typing() {
    final now = DateTime.now();
    if (_lastTypingSent != null && now.difference(_lastTypingSent!).inSeconds < 3) return;
    _lastTypingSent = now;
    _channel?.sendBroadcastMessage(event: 'typing', payload: {'user': me});
  }

  /// Sends text (and/or an image). Shows the message at once; marks it failed on error.
  Future<void> send({
    String text = '',
    String? replyTo,
    Uint8List? image,
    bool png = false,
    Uint8List? voice,
    int? seconds,
  }) async {
    final body = text.trim();
    if (body.isEmpty && image == null && voice == null) return;
    final id = _uuid();
    final local = ChatMsg(
      id: id,
      senderId: me,
      type: voice != null ? 'voice' : (image == null ? 'text' : 'image'),
      body: body.isEmpty ? null : body,
      mediaPath: null,
      replyTo: replyTo,
      mentionAll: false,
      deleted: false,
      at: DateTime.now(),
      duration: seconds,
      pending: true,
    );
    messages.add(local);
    _localImages[id] = voice ?? image;
    _lastTypingSent = null;
    _notify();
    await _deliver(local, voice ?? image, png);
  }

  final Map<String, Uint8List?> _localImages = {};
  Uint8List? localImage(String id) => _localImages[id];

  Future<void> _deliver(ChatMsg local, Uint8List? image, bool png) async {
    try {
      String? path;
      if (image != null) {
        final voice = local.type == 'voice';
        final ext = voice ? 'm4a' : (png ? 'png' : 'jpg');
        final type = voice ? 'audio/mp4' : (png ? 'image/png' : 'image/jpeg');
        path = '$messId/$me-${DateTime.now().microsecondsSinceEpoch}.$ext';
        await db.storage.from('chat-media').uploadBinary(path, image, fileOptions: FileOptions(contentType: type));
      }
      final mentions = local.body == null ? (users: <String>[], all: false) : findMentions(local.body!, activeNames);
      final row = await db
          .from('chat_messages')
          .insert({
            'id': local.id,
            'mess_id': messId,
            'sender_id': me,
            'type': local.type,
            'body': local.body,
            'media_url': path,
            'media_duration': local.duration,
            'reply_to': local.replyTo,
            'mention_all': mentions.all,
          })
          .select(_cols)
          .single();
      if (mentions.users.isNotEmpty && !mentions.all) {
        // @সবাই already notifies everyone; a named mention on top would notify twice
        await db.from('chat_mentions').insert([
          for (final u in mentions.users) {'message_id': local.id, 'user_id': u},
        ]);
      }
      _replace(local.id, ChatMsg.fromRow(row));
      _localImages.remove(local.id);
      markSeen();
    } catch (e) {
      debugPrint('chat send failed: $e');
      _replace(local.id, _copy(local, failed: true, pending: false));
    }
  }

  Future<void> retry(ChatMsg m) async {
    if (!m.failed) return;
    _replace(m.id, _copy(m, failed: false, pending: true));
    final img = _localImages[m.id];
    await _deliver(_copy(m, failed: false, pending: true), img, false);
  }

  void discard(ChatMsg m) {
    messages.removeWhere((x) => x.id == m.id);
    _localImages.remove(m.id);
    _notify();
  }

  void _replace(String id, ChatMsg m) {
    final i = messages.indexWhere((x) => x.id == id);
    if (i >= 0) {
      messages[i] = m;
    } else {
      messages.add(m);
    }
    messages.sort((a, b) => a.at.compareTo(b.at));
    _notify();
  }

  static ChatMsg _copy(ChatMsg m, {bool? failed, bool? pending, bool? deleted, String? body, DateTime? editedAt}) =>
      ChatMsg(
        id: m.id,
        senderId: m.senderId,
        type: m.type,
        body: deleted == true ? null : (body ?? m.body),
        bodyEn: m.bodyEn,
        editedAt: editedAt ?? m.editedAt,
        duration: m.duration,
        mediaPath: m.mediaPath,
        replyTo: m.replyTo,
        mentionAll: m.mentionAll,
        deleted: deleted ?? m.deleted,
        at: m.at,
        pending: pending ?? m.pending,
        failed: failed ?? m.failed,
      );

  /// Same emoji again removes it; another emoji replaces it.
  Future<void> react(ChatMsg m, String emoji) async {
    final mine = reactions[m.id]?[me];
    final map = reactions[m.id] ??= {};
    if (mine == emoji) {
      map.remove(me);
    } else {
      map[me] = emoji;
    }
    _notify();
    try {
      if (mine == emoji) {
        await db.from('chat_reactions').delete().eq('message_id', m.id).eq('user_id', me);
      } else {
        await db.from('chat_reactions').upsert({'message_id': m.id, 'user_id': me, 'emoji': emoji});
      }
    } catch (e) {
      if (mine == null) {
        map.remove(me);
      } else {
        map[me] = mine;
      }
      _notify();
      rethrow;
    }
  }

  Future<void> edit(ChatMsg m, String text) async {
    final body = text.trim();
    if (body.isEmpty || body == m.body) return;
    final now = DateTime.now();
    await db.from('chat_messages').update({'body': body, 'edited_at': now.toUtc().toIso8601String()}).eq('id', m.id);
    _replace(m.id, _copy(m, body: body, editedAt: now));
  }

  Future<void> delete(ChatMsg m) async {
    await db
        .from('chat_messages')
        .update({'deleted_at': DateTime.now().toUtc().toIso8601String(), 'body': null})
        .eq('id', m.id);
    _replace(m.id, _copy(m, deleted: true));
  }

  /// Signed URL for a private chat file (image or voice), cached for most of its hour.
  Future<String> imageUrl(String path) async {
    final c = _signed[path];
    if (c != null && DateTime.now().isBefore(c.$2)) return c.$1;
    final url = await db.storage.from('chat-media').createSignedUrl(path, 3600);
    _signed[path] = (url, DateTime.now().add(const Duration(minutes: 50)));
    return url;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _typingTimer?.cancel();
    final ch = _channel;
    if (ch != null) db.removeChannel(ch);
    super.dispose();
  }
}

final _rng = Random.secure();

/// Random v4 id, so a message keeps the same id before and after it reaches the server.
String _uuid() {
  final b = List<int>.generate(16, (_) => _rng.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

final chatProvider = ChangeNotifierProvider.autoDispose<ChatController>((ref) {
  final s = ref.watch(sessionProvider);
  return ChatController(s.client, s.membership!.messId);
});
