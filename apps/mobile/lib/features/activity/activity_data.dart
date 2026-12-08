import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../meals/meal_data.dart' show firstName;
import '../shared/shared_data.dart' show sharedTitleOf;

/// Filter chips: (label, tables). The first one shows everything.
const activityFilters = <(String, List<String>)>[
  ('সব', []),
  ('মিল', ['meals']),
  ('বাজার', ['bazar_entries']),
  ('Deposit', ['deposits']),
  ('Shared', ['shared_expenses']),
  ('মাস', ['months']),
  ('Member', ['mess_members']),
  ('অন্যান্য', ['notices', 'duty_types', 'messes']),
];

String _category(String table) => switch (table) {
  'meals' => 'মিল',
  'bazar_entries' => 'বাজার',
  'deposits' => 'Deposit',
  'shared_expenses' => 'Shared',
  'months' => 'মাস',
  'mess_members' => 'Member',
  'notices' => 'Notice',
  'duty_types' => 'Duty',
  'messes' => 'Mess',
  _ => 'অন্যান্য',
};

/// One line of the log, ready to show.
class ActivityLine {
  const ActivityLine({
    required this.who,
    required this.text,
    required this.at,
    required this.action,
    required this.category,
    this.old,
    this.now,
  });
  final String who; // who did it ("App" for automatic changes)
  final String text; // what they did, after the name
  final DateTime at;
  final String action; // insert / update / delete
  final String category;
  final String? old, now; // before → after, when a value changed

  bool get hasDiff => old != null || now != null;
  String get actionLabel => switch (action) {
    'insert' => 'যোগ',
    'delete' => 'মুছেছে',
    _ => 'বদল',
  };
  String get kind => '$category · $actionLabel';
  Color get color => switch (action) {
    'insert' => AppColors.ok,
    'delete' => AppColors.due,
    _ => AppColors.shared,
  };
}

const _vowelSigns = {0x09BE, 0x09BF, 0x09C0, 0x09C1, 0x09C2, 0x09C3, 0x09C7, 0x09C8, 0x09CB, 0x09CC};

bool _bnLetter(int c) => c >= 0x0980 && c <= 0x09FF && !(c >= 0x09E6 && c <= 0x09EF);

/// Adds the Bangla possessive: "সাকিব" -> "সাকিবের", "রাজু" -> "রাজুর", "২০২৬" / "Fahim" -> "-এর"
String bnPossessive(String word) {
  if (word.isEmpty) return word;
  final last = word.runes.last;
  if (_vowelSigns.contains(last) || (last >= 0x0985 && last <= 0x0994)) return '$wordর';
  if (_bnLetter(last)) return '$wordের';
  return '$word-এর';
}

/// "সাকিব" -> "সাকিবকে", "Fahim" -> "Fahim-কে"
String bnObject(String word) => word.isNotEmpty && _bnLetter(word.runes.last) ? '$wordকে' : '$word-কে';

/// "রাকিব হাসান" -> "রাকিবের"
String bnOf(String name) => bnPossessive(firstName(name));

/// "আজ" / "গতকাল" / "কাল" / "৭ ডিসেম্বর"
String _day(Object? iso, DateTime today) {
  if (iso is! String) return '';
  final d = DateTime.parse(iso);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  if (diff == 0) return 'আজ';
  if (diff == -1) return 'গতকাল';
  if (diff == 1) return 'কাল';
  return bnDayMonth(d);
}

/// Time on the right: "১০:২০" today, "গতকাল", else "২ ডিসেম্বর".
String activityTime(DateTime at, DateTime today) {
  final d = DateTime(at.year, at.month, at.day);
  final diff = today.difference(d).inDays;
  if (diff == 0) {
    final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
    return '${bnDigits(h)}:${bnDigits(at.minute.toString().padLeft(2, '0'))}';
  }
  if (diff == 1) return 'গতকাল';
  if (d.year != today.year) return '${bnDayMonth(d)} ${bnDigits(d.year)}';
  return bnDayMonth(d);
}

/// "আজকের" / "গতকালের" / "কালকের" / "৭ ডিসেম্বরের"
String _dayOf(Object? iso, DateTime today) => switch (_day(iso, today)) {
  'আজ' => 'আজকের',
  'কাল' => 'কালকের',
  '' => '',
  final d => bnPossessive(d),
};

String _money(Object? v) => v is num ? bnMoney(v) : '—';
String _num(Object? v) => v is num ? bnNumber(v, maxDecimals: 1) : '০';

const _meals = [('breakfast', 'সকাল'), ('lunch', 'দুপুর'), ('dinner', 'রাত'), ('guest', 'গেস্ট')];

/// Turns one activity_log row into a line. [names] maps user ids to full names.
ActivityLine describeActivity(Map r, Map<String, String> names, DateTime today) {
  final table = r['table_name'] as String;
  final action = r['action'] as String;
  final oldRow = Map<String, dynamic>.from((r['old_data'] ?? const {}) as Map);
  final newRow = Map<String, dynamic>.from((r['new_data'] ?? const {}) as Map);
  final row = action == 'delete' ? oldRow : newRow;
  final actorId = r['actor_id'] as String?;
  final who = actorId == null ? 'App' : firstName(names[actorId] ?? 'আগের member');
  final at = DateTime.parse(r['created_at'] as String).toLocal();
  bool changed(String k) => action == 'update' && oldRow[k] != newRow[k];

  /// "সাকিবের" for someone else, "নিজের" for the actor themselves.
  String whose(String key) {
    final id = row[key] as String?;
    if (id != null && id == actorId) return 'নিজের';
    return bnOf(names[id] ?? 'আগের member');
  }

  String name(String key) => firstName(names[row[key]] ?? 'আগের member');

  String text;
  String? old, now;
  switch (table) {
    case 'meals':
      final day = _day(row['date'], today);
      final dayOf = _dayOf(row['date'], today);
      final diffs = [
        for (final (k, label) in _meals)
          if (changed(k)) (label, oldRow[k], newRow[k]),
      ];
      if (action == 'insert') {
        final parts = [
          for (final (k, label) in _meals)
            if ((row[k] as num? ?? 0) > 0) '$label ${_num(row[k])}',
        ];
        text = '${whose('user_id')} $dayOf মিল দিয়েছে${parts.isEmpty ? '' : ' · ${parts.join(', ')}'}';
      } else if (action == 'delete') {
        text = '${whose('user_id')} $dayOf মিল মুছে দিয়েছে';
      } else if (diffs.length == 1) {
        final (label, o, n) = diffs.first;
        text = '${whose('user_id')} $day ${bnPossessive(label)} মিল';
        old = _num(o);
        now = _num(n);
      } else {
        text = '${whose('user_id')} $dayOf মিল বদলেছে';
        if (diffs.isNotEmpty) {
          old = diffs.map((d) => '${d.$1} ${_num(d.$2)}').join(', ');
          now = diffs.map((d) => '${d.$1} ${_num(d.$3)}').join(', ');
        }
      }
    case 'bazar_entries':
      final items = (row['items'] as String?)?.trim();
      final dayOf = _dayOf(row['date'], today);
      if (action == 'insert') {
        final mine = row['shopper_id'] == actorId;
        text =
            '${mine ? '' : '${whose('shopper_id')} '}বাজার যোগ করেছে · ${_money(row['amount'])}'
            '${items == null || items.isEmpty ? '' : ', $items'}';
      } else if (action == 'delete') {
        text = '${whose('shopper_id')} $dayOf বাজার মুছে দিয়েছে';
        old = _money(row['amount']);
      } else {
        text = '${whose('shopper_id')} $dayOf বাজার edit করেছে';
        if (changed('amount')) {
          old = _money(oldRow['amount']);
          now = _money(newRow['amount']);
        }
      }
    case 'deposits':
      final ledger = row['ledger'] == 'shared' ? 'Shared' : 'Meal';
      final method = switch (row['method']) {
        'bkash' => 'bKash',
        'nagad' => 'Nagad',
        'bank' => 'Bank',
        'cash' => 'Cash',
        _ => null,
      };
      if (action == 'insert') {
        text =
            '${whose('user_id')} $ledger deposit যোগ করেছে · ${_money(row['amount'])}${method == null ? '' : ' ($method)'}';
      } else if (action == 'delete') {
        text = '${whose('user_id')} $ledger deposit মুছে দিয়েছে';
        old = _money(row['amount']);
      } else {
        text = '${whose('user_id')} $ledger deposit edit করেছে';
        if (changed('amount')) {
          old = _money(oldRow['amount']);
          now = _money(newRow['amount']);
        }
      }
    case 'shared_expenses':
      final title = '"${sharedTitleOf((row['title'] as String?) ?? 'Shared খরচ', row['category'] as String?)}"';
      if (action == 'insert') {
        text = '$title যোগ করেছে · ${_money(row['amount'])}';
      } else if (action == 'delete') {
        text = '$title মুছে দিয়েছে';
        old = _money(row['amount']);
      } else {
        text = '$title edit করেছে';
        if (changed('amount')) {
          old = _money(oldRow['amount']);
          now = _money(newRow['amount']);
        }
      }
    case 'months':
      final period = row['period'] is String ? bnMonthYear(DateTime.parse(row['period'] as String)) : 'মাস';
      if (action == 'insert') {
        text = '$period শুরু হয়েছে';
      } else if (action == 'delete') {
        text = '$period মুছে দিয়েছে';
      } else if (changed('closed_at')) {
        text = newRow['closed_at'] == null ? '$period আবার খুলেছে' : '$period বন্ধ করেছে';
      } else if (changed('meal_carry_in') || changed('shared_carry_in')) {
        final meal = changed('meal_carry_in');
        text = '${bnPossessive(period)} ${meal ? 'Meal' : 'Shared'} carry বদলেছে';
        final k = meal ? 'meal_carry_in' : 'shared_carry_in';
        old = _money(oldRow[k]);
        now = _money(newRow[k]);
      } else {
        text = '${bnPossessive(period)} হিসাব বদলেছে';
      }
    case 'mess_members':
      if (action == 'insert') {
        text = row['user_id'] == actorId ? 'mess-এ যোগ দিয়েছে' : '${bnObject(name('user_id'))} mess-এ যোগ করেছে';
      } else if (action == 'delete') {
        text = '${bnObject(name('user_id'))} সরিয়ে দিয়েছে';
      } else if (changed('left_at') && newRow['left_at'] != null) {
        text = row['user_id'] == actorId ? 'mess ছেড়ে দিয়েছে' : '${bnObject(name('user_id'))} mess থেকে বাদ দিয়েছে';
      } else if (changed('left_at')) {
        text = '${bnObject(name('user_id'))} আবার mess-এ ফিরিয়েছে';
      } else if (changed('role')) {
        final toManager = newRow['role'] == 'manager';
        text = '${bnObject(name('user_id'))} ${toManager ? 'Manager বানিয়েছে' : 'Member করেছে'}';
        old = toManager ? 'Member' : 'Manager';
        now = toManager ? 'Manager' : 'Member';
      } else if (changed('room')) {
        text = '${whose('user_id')} রুম বদলেছে';
        old = (oldRow['room'] as String?) ?? '—';
        now = (newRow['room'] as String?) ?? '—';
      } else {
        text = '${whose('user_id')} তথ্য বদলেছে';
      }
    case 'notices':
      final title = row['title'] ?? '';
      if (action == 'insert') {
        text = 'notice দিয়েছে: $title';
      } else if (action == 'delete') {
        text = 'notice মুছে দিয়েছে: $title';
      } else if (changed('pinned')) {
        text = '${newRow['pinned'] == true ? 'notice pin করেছে' : 'notice-এর pin সরিয়েছে'}: $title';
      } else {
        text = 'notice edit করেছে: $title';
      }
    case 'duty_types':
      final dn = row['name'] ?? 'duty';
      if (action == 'insert') {
        text = 'নতুন duty যোগ করেছে: $dn';
      } else if (action == 'delete') {
        text = '$dn duty মুছে দিয়েছে';
      } else if (changed('is_active') && newRow['is_active'] == false) {
        text = '$dn duty বন্ধ করেছে';
      } else if (changed('name')) {
        text = 'duty-র নাম বদলেছে';
        old = '${oldRow['name']}';
        now = '${newRow['name']}';
      } else {
        text = '$dn duty-র পালা নতুন করে সাজিয়েছে';
      }
    case 'messes':
      if (action == 'insert') {
        text = 'mess খুলেছে: ${row['name'] ?? ''}';
      } else if (changed('name')) {
        text = 'mess-এর নাম বদলেছে';
        old = '${oldRow['name']}';
        now = '${newRow['name']}';
      } else if (changed('menu_enabled')) {
        text = 'সাপ্তাহিক menu ${newRow['menu_enabled'] == true ? 'চালু' : 'বন্ধ'} করেছে';
      } else if (changed('menu_repeat_weekly')) {
        text = newRow['menu_repeat_weekly'] == true
            ? 'menu প্রতি সপ্তাহে একই রেখেছে'
            : 'menu এখন থেকে সপ্তাহে সপ্তাহে আলাদা';
      } else if (changed('invite_code')) {
        text = 'নতুন invite code বানিয়েছে';
      } else if (changed('default_split')) {
        text = 'Shared খরচ ভাগের নিয়ম বদলেছে';
      } else {
        text = 'mess-এর তথ্য বদলেছে';
      }
    default:
      text = 'পরিবর্তন করেছে';
  }
  return ActivityLine(
    who: who,
    text: text,
    at: at,
    action: action,
    category: _category(table),
    old: old,
    now: old != null && now == null ? '—' : now,
  );
}

const _pageSize = 40;

/// Newest first; [before] pages back by id. [tables] empty = everything.
Future<List<Map<String, dynamic>>> loadActivity(
  SupabaseClient db,
  String mess, {
  List<String> tables = const [],
  int? before,
}) async {
  var q = db
      .from('activity_log')
      .select('id, table_name, action, old_data, new_data, actor_id, created_at')
      .eq('mess_id', mess);
  if (tables.isNotEmpty) q = q.inFilter('table_name', tables);
  if (before != null) q = q.lt('id', before);
  final rows = await q.order('id', ascending: false).limit(_pageSize);
  return List<Map<String, dynamic>>.from(rows);
}

bool activityHasMore(int got) => got >= _pageSize;
