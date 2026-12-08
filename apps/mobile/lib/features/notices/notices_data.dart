import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../mess/home_data.dart' show isoDate;

/// notice_category in the DB, in the order the create screen shows them.
enum NoticeKind {
  general('general'),
  urgent('urgent'),
  money('money'),
  food('food');

  const NoticeKind(this.db);
  final String db;

  /// Read when shown, so it follows a language switch.
  String get label => 'notices.kind.$db'.tr();

  static NoticeKind of(String? v) => values.firstWhere((k) => k.db == v, orElse: () => general);
}

class Notice {
  const Notice({
    required this.id,
    required this.kind,
    required this.title,
    required this.createdAt,
    required this.pinned,
    required this.push,
    required this.seenBy,
    required this.comments,
    this.body,
    this.imagePath,
    this.expiresAt,
    this.authorId,
    this.authorName,
    this.authorIsManager = false,
  });

  final String id;
  final NoticeKind kind;
  final String title;
  final String? body;
  final String? imagePath; // object path in the "notice-images" bucket
  final bool pinned, push;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final String? authorId, authorName;
  final bool authorIsManager;
  final Set<String> seenBy;
  final int comments;

  bool expiredAt(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  /// Last calendar day the notice shows (expires_at is the start of the next day).
  DateTime? get lastDay {
    if (expiresAt == null) return null;
    final bd = expiresAt!.toUtc().add(const Duration(hours: 6)).subtract(const Duration(seconds: 1));
    return DateTime(bd.year, bd.month, bd.day);
  }
}

class NoticeComment {
  const NoticeComment({required this.id, required this.body, required this.createdAt, this.authorId, this.authorName});
  final String id, body;
  final String? authorId, authorName;
  final DateTime createdAt;
}

const _cols =
    'id, category, title, body, image_url, pinned, push, expires_at, created_at, author_id, '
    'profiles!notices_author_id_fkey(full_name), notice_reads(user_id)';

Notice _fromRow(Map r, Set<String> managers, Map<String, int> comments) {
  final created = DateTime.parse(r['created_at'] as String).toLocal();
  final author = r['author_id'] as String?;
  return Notice(
    id: r['id'] as String,
    kind: NoticeKind.of(r['category'] as String?),
    title: r['title'] as String,
    body: (r['body'] as String?)?.trim().isEmpty ?? true ? null : (r['body'] as String).trim(),
    imagePath: r['image_url'] as String?,
    pinned: r['pinned'] == true,
    push: r['push'] == true,
    expiresAt: r['expires_at'] == null ? null : DateTime.parse(r['expires_at'] as String).toLocal(),
    createdAt: created,
    authorId: author,
    authorName: (r['profiles'] as Map?)?['full_name'] as String?,
    authorIsManager: author != null && managers.contains(author),
    seenBy: {for (final x in (r['notice_reads'] as List? ?? const [])) (x as Map)['user_id'] as String},
    comments: comments[r['id']] ?? 0,
  );
}

Future<(Set<String>, Map<String, int>)> _extras(SupabaseClient db, String mess, List<String> ids) async {
  final res = await Future.wait([
    db.from('mess_members').select('user_id').eq('mess_id', mess).eq('role', 'manager').isFilter('left_at', null),
    ids.isEmpty
        ? Future.value(const <Map<String, dynamic>>[])
        : db.from('entry_comments').select('entry_id').eq('entry_type', 'notice').inFilter('entry_id', ids),
  ]);
  final managers = {for (final r in res[0]) r['user_id'] as String};
  final counts = <String, int>{};
  for (final r in res[1]) {
    final id = r['entry_id'] as String;
    counts[id] = (counts[id] ?? 0) + 1;
  }
  return (managers, counts);
}

/// Pinned first, then newest. Expired ones are returned too; the screen files them under "পুরনো".
Future<List<Notice>> loadNotices(SupabaseClient db, String mess) async {
  final rows = await db
      .from('notices')
      .select(_cols)
      .eq('mess_id', mess)
      .order('pinned', ascending: false)
      .order('created_at', ascending: false)
      .limit(200);
  final (managers, counts) = await _extras(db, mess, [for (final r in rows) r['id'] as String]);
  return [for (final r in rows) _fromRow(r, managers, counts)];
}

Future<Notice?> loadNotice(SupabaseClient db, String mess, String id) async {
  final r = await db.from('notices').select(_cols).eq('id', id).maybeSingle();
  if (r == null) return null;
  final (managers, counts) = await _extras(db, mess, [id]);
  return _fromRow(r, managers, counts);
}

Future<List<NoticeComment>> loadNoticeComments(SupabaseClient db, String notice) async {
  final rows = await db
      .from('entry_comments')
      .select('id, body, created_at, author_id, profiles!entry_comments_author_id_fkey(full_name)')
      .eq('entry_type', 'notice')
      .eq('entry_id', notice)
      .order('created_at', ascending: true);
  return [
    for (final r in rows)
      NoticeComment(
        id: r['id'] as String,
        body: r['body'] as String,
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
        authorId: r['author_id'] as String?,
        authorName: (r['profiles'] as Map?)?['full_name'] as String?,
      ),
  ];
}

Future<void> markNoticeSeen(SupabaseClient db, String notice) =>
    db.rpc('mark_notice_seen', params: {'p_notice': notice});

Future<void> addNoticeComment(SupabaseClient db, String mess, String me, String notice, String body) => db
    .from('entry_comments')
    .insert({'mess_id': mess, 'entry_type': 'notice', 'entry_id': notice, 'author_id': me, 'body': body.trim()});

Future<void> deleteNoticeComment(SupabaseClient db, String id) => db.from('entry_comments').delete().eq('id', id);

Future<void> setNoticePinned(SupabaseClient db, String id, bool pinned) =>
    db.from('notices').update({'pinned': pinned}).eq('id', id);

/// expires_at for a notice that shows through [lastDay] (Bangladesh time).
String expiryFor(DateTime lastDay) => '${isoDate(lastDay.add(const Duration(days: 1)))}T00:00:00+06:00';

/// Creates or updates a notice. A new image is uploaded first; a replaced or removed one is
/// cleaned up afterwards (best effort).
Future<void> saveNotice(
  SupabaseClient db, {
  required String mess,
  Notice? existing,
  required NoticeKind kind,
  required String title,
  String? body,
  required bool pinned,
  required bool push,
  DateTime? lastDay,
  String? keepImage,
  Uint8List? newImage,
  bool png = false,
}) async {
  String? uploaded;
  try {
    var image = keepImage;
    if (newImage != null) {
      uploaded = '$mess/${DateTime.now().microsecondsSinceEpoch}.${png ? 'png' : 'jpg'}';
      await db.storage
          .from('notice-images')
          .uploadBinary(uploaded, newImage, fileOptions: FileOptions(contentType: png ? 'image/png' : 'image/jpeg'));
      image = uploaded;
    }
    final row = {
      'category': kind.db,
      'title': title.trim(),
      'body': (body ?? '').trim().isEmpty ? null : body!.trim(),
      'image_url': image,
      'pinned': pinned,
      'expires_at': lastDay == null ? null : expiryFor(lastDay),
    };
    if (existing == null) {
      await db.from('notices').insert({...row, 'mess_id': mess, 'push': push});
    } else {
      await db.from('notices').update(row).eq('id', existing.id);
    }
    final old = existing?.imagePath;
    if (old != null && old != image) {
      await db.storage.from('notice-images').remove([old]).then((_) {}, onError: (_) {});
    }
  } catch (_) {
    if (uploaded != null) await db.storage.from('notice-images').remove([uploaded]).then((_) {}, onError: (_) {});
    rethrow;
  }
}

Future<void> deleteNotice(SupabaseClient db, Notice n) async {
  await db.from('notices').delete().eq('id', n.id);
  if (n.imagePath != null) {
    await db.storage.from('notice-images').remove([n.imagePath!]).then((_) {}, onError: (_) {});
  }
}

/// "আজ, ৯:০০" / "কাল, ৮:৩০" / "৫ ডিসেম্বর" (older dates without time)
String noticeWhen(DateTime at, DateTime today) {
  final d = DateTime(at.year, at.month, at.day);
  final diff = today.difference(d).inDays;
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final time = '${bnDigits(h)}:${bnDigits(at.minute.toString().padLeft(2, '0'))}';
  if (diff == 0) return '${'common.today'.tr()}, $time';
  if (diff == 1) return '${'chat.yesterday'.tr()}, $time';
  if (d.year != today.year) return '${bnDayMonth(d)} ${bnDigits(d.year)}';
  return bnDayMonth(d);
}
