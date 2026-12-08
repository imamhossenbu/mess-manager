import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../mess/home_data.dart';

/// Shared-cost categories shown as chips (stored in shared_expenses.category).
/// (id stored in the database, label key, icon). The id never changes; the label follows the language.
const sharedCategories = <(String, String, IconData)>[
  ('ভাড়া', 'shared.cat.rent', Icons.house_outlined),
  ('বিদ্যুৎ', 'shared.cat.electricity', Icons.bolt_outlined),
  ('গ্যাস', 'shared.cat.gas', Icons.local_fire_department_outlined),
  ('পানি', 'shared.cat.water', Icons.water_drop_outlined),
  ('ইন্টারনেট', 'shared.cat.internet', Icons.wifi_rounded),
  ('বুয়া', 'shared.cat.maid', Icons.cleaning_services_outlined),
  ('অন্য', 'shared.cat.other', Icons.receipt_long_outlined),
];

IconData categoryIcon(String? c) =>
    sharedCategories.where((e) => e.$1 == c).firstOrNull?.$3 ?? Icons.receipt_long_outlined;

/// The category's name in the current language (an unknown stored id is shown as it is).
String categoryLabel(String? id) {
  final hit = sharedCategories.where((e) => e.$1 == id).firstOrNull;
  return hit == null ? (id ?? '') : hit.$2.tr();
}

/// The title older rows hold when nothing was typed and no category was picked (data, not copy).
const _oldDefaultTitle = 'Shared খরচ';

/// What is saved as the title: the typed text, else the category id, else the old default.
/// Never translated, so the stored data is the same whatever language the writer uses.
String sharedTitleToSave(String typed, String? category) {
  final t = typed.trim();
  return t.isNotEmpty ? t : (category ?? _oldDefaultTitle);
}

/// A title for display: a stored category id or the old default is shown in the current
/// language; anything else is text a person typed and is returned as it is.
String sharedTitleOf(String title, String? category) {
  if (category != null && title == category) return categoryLabel(category);
  if (title == _oldDefaultTitle) return 'shared.defaultTitle'.tr();
  return title;
}

/// What the edit form's title field starts with: empty for a default title (a category id
/// or the old default), so saving unchanged keeps the default; a typed title as it is.
String sharedTitleForEdit(String title, String? category) => sharedTitleOf(title, category) != title ? '' : title;

String sharedTitleText(SharedExpense e) => sharedTitleOf(e.title, e.category);

class SharedExpense {
  const SharedExpense({
    required this.id,
    required this.date,
    required this.title,
    required this.amount,
    required this.custom,
    required this.shares,
    this.category,
    this.note,
  });

  final String id;
  final DateTime date;
  final String title;
  final String? category;
  final num amount;
  final bool custom; // false = equal split
  final String? note;
  final Map<String, num> shares; // user_id -> amount

  factory SharedExpense.fromRow(Map r) => SharedExpense(
    id: r['id'] as String,
    date: DateTime.parse(r['date'] as String),
    title: r['title'] as String,
    category: r['category'] as String?,
    amount: r['amount'] as num,
    custom: r['split'] == 'custom',
    note: r['note'] as String?,
    shares: {
      for (final s in (r['shared_expense_shares'] as List? ?? const []).cast<Map>())
        s['user_id'] as String: s['amount'] as num,
    },
  );
}

/// One calendar month of shared costs with their shares, newest first.
Future<List<SharedExpense>> loadSharedMonth(SupabaseClient db, String mess, DateTime month) async {
  final first = DateTime(month.year, month.month);
  final next = DateTime(first.year, first.month + 1);
  final rows =
      await db
              .from('shared_expenses')
              .select('id, date, title, category, amount, split, note, shared_expense_shares(user_id, amount)')
              .eq('mess_id', mess)
              .gte('date', isoDate(first))
              .lt('date', isoDate(next))
              .order('date', ascending: false)
              .order('created_at', ascending: false)
          as List;
  return rows.cast<Map>().map(SharedExpense.fromRow).toList();
}

num sharedTotal(Iterable<SharedExpense> list) => list.fold<num>(0, (a, b) => a + b.amount);
num myShareTotal(Iterable<SharedExpense> list, String me) => list.fold<num>(0, (a, b) => a + (b.shares[me] ?? 0));

/// Same rule as the database: paisa precision, leftover paisa to the first member.
Map<String, num> equalShares(num amount, List<String> users) {
  if (users.isEmpty || amount <= 0) return {};
  final paisa = (amount * 100).round();
  final each = paisa ~/ users.length;
  final rest = paisa - each * users.length;
  return {for (var i = 0; i < users.length; i++) users[i]: (each + (i == 0 ? rest : 0)) / 100};
}

/// Sum of custom shares in paisa-exact form.
num sharesSum(Iterable<num> values) => values.fold<int>(0, (a, b) => a + (b * 100).round()) / 100;

Future<void> saveSharedExpense(
  SupabaseClient db, {
  required String mess,
  String? id,
  required DateTime date,
  required String title,
  required String? category,
  required num amount,
  required bool custom,
  required List<String> equalUsers,
  required Map<String, num> customShares,
}) async {
  final shares = custom
      ? [
          for (final e in customShares.entries)
            if (e.value > 0) {'user_id': e.key, 'amount': e.value},
        ]
      : [
          for (final u in equalUsers) {'user_id': u},
        ];
  final params = {
    'p_date': isoDate(date),
    'p_title': title,
    'p_amount': amount,
    'p_split': custom ? 'custom' : 'equal',
    'p_category': category,
    'p_shares': shares,
  };
  if (id == null) {
    await db.rpc('add_shared_expense', params: {'p_mess': mess, ...params});
  } else {
    await db.rpc('update_shared_expense', params: {'p_id': id, ...params});
  }
}
