import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../widgets/report_sheet.dart';
import '../activity/activity_data.dart';
import '../bazar/bazar_data.dart';
import '../deposit/deposit_data.dart';
import '../meals/meal_data.dart';
import '../shared/shared_data.dart';

/// An entry people can comment on or object to; codes match entry_comments.entry_type.
enum EntryType { meal, bazar, deposit, sharedExpense }

extension EntryTypeInfo on EntryType {
  String get code => this == EntryType.sharedExpense ? 'shared_expense' : name;

  String get table => switch (this) {
    EntryType.meal => 'meals',
    EntryType.bazar => 'bazar_entries',
    EntryType.deposit => 'deposits',
    EntryType.sharedExpense => 'shared_expenses',
  };

  ReportTarget get reportTarget => switch (this) {
    EntryType.meal => ReportTarget.meal,
    EntryType.bazar => ReportTarget.bazar,
    EntryType.deposit => ReportTarget.deposit,
    EntryType.sharedExpense => ReportTarget.sharedExpense,
  };

  /// Screen title, e.g. "বাজারের বিস্তারিত".
  String get title => switch (this) {
    EntryType.meal => 'entry.title.meal'.tr(),
    EntryType.bazar => 'entry.title.bazar'.tr(),
    EntryType.deposit => 'entry.title.deposit'.tr(),
    EntryType.sharedExpense => 'entry.title.shared'.tr(),
  };
}

EntryType? entryTypeOf(String? code) => switch (code) {
  'meal' => EntryType.meal,
  'bazar' => EntryType.bazar,
  'deposit' => EntryType.deposit,
  'shared_expense' => EntryType.sharedExpense,
  _ => null,
};

/// One person's meals on one day.
class MealDay {
  const MealDay({required this.id, required this.userId, required this.date, required this.row});
  final String id;
  final String userId;
  final DateTime date;
  final MealRow row;
}

/// Exactly one of these is set, matching the entry's type.
class EntryRecord {
  const EntryRecord({this.meal, this.bazar, this.deposit, this.shared});
  final MealDay? meal;
  final BazarEntry? bazar;
  final Deposit? deposit;
  final SharedExpense? shared;
}

/// The entry, or null if it was deleted.
Future<EntryRecord?> loadEntry(SupabaseClient db, EntryType type, String id) async {
  switch (type) {
    case EntryType.meal:
      final r = await db
          .from('meals')
          .select('id, user_id, date, breakfast, lunch, dinner, guest')
          .eq('id', id)
          .maybeSingle();
      return r == null
          ? null
          : EntryRecord(
              meal: MealDay(
                id: r['id'] as String,
                userId: r['user_id'] as String,
                date: DateTime.parse(r['date'] as String),
                row: mealRowOf(r),
              ),
            );
    case EntryType.bazar:
      final r = await db
          .from('bazar_entries')
          .select('id, date, shopper_id, amount, items, receipt_url, created_by, paid_by_self')
          .eq('id', id)
          .maybeSingle();
      return r == null ? null : EntryRecord(bazar: BazarEntry.fromRow(r));
    case EntryType.deposit:
      final r = await db
          .from('deposits')
          .select('id, user_id, ledger, amount, date, method, note, bazar_id')
          .eq('id', id)
          .maybeSingle();
      return r == null ? null : EntryRecord(deposit: Deposit.fromRow(r));
    case EntryType.sharedExpense:
      final r = await db
          .from('shared_expenses')
          .select('id, date, title, category, amount, split, note, shared_expense_shares(user_id, amount)')
          .eq('id', id)
          .maybeSingle();
      return r == null ? null : EntryRecord(shared: SharedExpense.fromRow(r));
  }
}

/// The latest edit of an entry as a readable line, or null if never edited.
Future<ActivityLine?> loadLastEdit(
  SupabaseClient db,
  EntryType type,
  String id,
  Map<String, String> names,
  DateTime today,
) async {
  final rows = await db
      .from('activity_log')
      .select('id, table_name, action, old_data, new_data, actor_id, created_at')
      .eq('table_name', type.table)
      .eq('row_id', id)
      .eq('action', 'update')
      .order('id', ascending: false)
      .limit(1);
  return rows.isEmpty ? null : describeActivity(rows.first, names, today);
}

class EntryComment {
  const EntryComment({
    required this.id,
    required this.body,
    required this.createdAt,
    required this.isObjection,
    this.authorId,
    this.authorName,
    this.resolvedAt,
    this.resolvedBy,
  });
  final String id;
  final String body;
  final DateTime createdAt;
  final bool isObjection;
  final String? authorId;
  final String? authorName;
  final DateTime? resolvedAt;
  final String? resolvedBy;

  bool get isOpenObjection => isObjection && resolvedAt == null;

  factory EntryComment.fromRow(Map r) => EntryComment(
    id: r['id'] as String,
    body: r['body'] as String,
    createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
    isObjection: r['is_objection'] == true,
    authorId: r['author_id'] as String?,
    authorName: (r['profiles'] as Map?)?['full_name'] as String?,
    resolvedAt: r['resolved_at'] == null ? null : DateTime.parse(r['resolved_at'] as String).toLocal(),
    resolvedBy: r['resolved_by'] as String?,
  );
}

Future<List<EntryComment>> loadEntryComments(SupabaseClient db, EntryType type, String id) async {
  final rows = await db
      .from('entry_comments')
      .select(
        'id, body, created_at, is_objection, author_id, resolved_at, resolved_by, '
        'profiles!entry_comments_author_id_fkey(full_name)',
      )
      .eq('entry_type', type.code)
      .eq('entry_id', id)
      .order('created_at', ascending: true);
  return rows.map(EntryComment.fromRow).toList();
}

Future<void> addEntryComment(
  SupabaseClient db, {
  required String mess,
  required String me,
  required EntryType type,
  required String id,
  required String body,
  required bool objection,
}) => db.from('entry_comments').insert({
  'mess_id': mess,
  'entry_type': type.code,
  'entry_id': id,
  'author_id': me,
  'body': body.trim(),
  'is_objection': objection,
});

Future<void> deleteEntryComment(SupabaseClient db, String id) => db.from('entry_comments').delete().eq('id', id);

/// Manager only; the database stamps who and when.
Future<void> setObjectionResolved(SupabaseClient db, String id, bool resolved) => db
    .from('entry_comments')
    .update({'resolved_at': resolved ? DateTime.now().toUtc().toIso8601String() : null})
    .eq('id', id);
