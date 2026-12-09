import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data_words.dart' show dutyNameText;
import '../../core/fmt.dart';
import '../../core/language.dart';
import '../../core/theme.dart';
import '../meals/meal_data.dart' show firstName;
import '../shared/shared_data.dart' show sharedTitleOf, sharedTitleToSave;

/// Filter chips: (label, tables). The first one shows everything.
List<(String, List<String>)> get activityFilters => [
  ('activity.cat.all'.tr(), const []),
  ('activity.cat.meals'.tr(), const ['meals']),
  ('activity.cat.bazar'.tr(), const ['bazar_entries']),
  ('activity.cat.deposit'.tr(), const ['deposits']),
  ('activity.cat.shared'.tr(), const ['shared_expenses']),
  ('activity.cat.month'.tr(), const ['months']),
  ('activity.cat.member'.tr(), const ['mess_members']),
  ('activity.cat.other'.tr(), const ['notices', 'duty_types', 'messes']),
];

String _category(String table) => switch (table) {
  'meals' => 'activity.cat.meals'.tr(),
  'bazar_entries' => 'activity.cat.bazar'.tr(),
  'deposits' => 'activity.cat.deposit'.tr(),
  'shared_expenses' => 'activity.cat.shared'.tr(),
  'months' => 'activity.cat.month'.tr(),
  'mess_members' => 'activity.cat.member'.tr(),
  'notices' => 'activity.cat.notice'.tr(),
  'duty_types' => 'activity.cat.duty'.tr(),
  'messes' => 'activity.cat.mess'.tr(),
  _ => 'activity.cat.other'.tr(),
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
    'insert' => 'activity.act.insert'.tr(),
    'delete' => 'activity.act.delete'.tr(),
    _ => 'activity.act.update'.tr(),
  };
  String get kind => '$category · $actionLabel';
  Color get color => switch (action) {
    'insert' => AppColors.ok,
    'delete' => AppColors.due,
    _ => AppColors.shared,
  };
}

bool get _en => appLanguage.value == AppLanguage.en;

/// "রাকিব হাসান" -> "রাকিবের"
String bnOf(String name) => bnPossessive(firstName(name));

/// "আজ" / "গতকাল" / "কাল" / "৭ ডিসেম্বর" (relative words in lower case in English: "today")
String _day(Object? iso, DateTime today) {
  if (iso is! String) return '';
  final d = DateTime.parse(iso);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  if (diff == 0) return 'common.today'.tr().toLowerCase();
  if (diff == -1) return 'chat.yesterday'.tr().toLowerCase();
  if (diff == 1) return 'common.tomorrow'.tr().toLowerCase();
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
  if (diff == 1) return 'chat.yesterday'.tr();
  if (d.year != today.year) return '${bnDayMonth(d)} ${bnDigits(d.year)}';
  return bnDayMonth(d);
}

/// "আজকের" / "গতকালের" / "কালকের" / "৭ ডিসেম্বরের" (English templates use the plain day instead)
String _dayOf(Object? iso, DateTime today) {
  if (iso is! String) return '';
  final date = DateTime.parse(iso);
  return switch (DateTime(date.year, date.month, date.day).difference(today).inDays) {
    0 => 'activity.dayOf.today'.tr(),
    -1 => 'activity.dayOf.yesterday'.tr(),
    1 => 'activity.dayOf.tomorrow'.tr(),
    _ => _en ? _day(iso, today) : bnPossessive(_day(iso, today)),
  };
}

String _money(Object? v) => v is num ? bnMoney(v) : '—';
String _num(Object? v) => v is num ? bnNumber(v, maxDecimals: 1) : bnDigits(0);

const _meals = ['breakfast', 'lunch', 'dinner', 'guest'];

String _mealLabel(String k) => 'meals.time.$k'.tr();

/// "গেস্টের" in Bangla, "guest" in English ("changed Sakib's guest meals")
String _mealFor(String k) => _en ? _mealLabel(k).toLowerCase() : bnPossessive(_mealLabel(k));

/// "ডিসেম্বর ২০২৬-এর" in Bangla, plain in English ("for December 2026")
String _periodFor(String period) => _en ? period : bnPossessive(period);

/// Turns one activity_log row into a line. [names] maps user ids to full names.
ActivityLine describeActivity(Map r, Map<String, String> names, DateTime today) {
  final table = r['table_name'] as String;
  final action = r['action'] as String;
  final oldRow = Map<String, dynamic>.from((r['old_data'] ?? const {}) as Map);
  final newRow = Map<String, dynamic>.from((r['new_data'] ?? const {}) as Map);
  final row = action == 'delete' ? oldRow : newRow;
  final actorId = r['actor_id'] as String?;
  final former = 'entry.formerMember'.tr();
  final who = actorId == null ? 'App' : firstName(names[actorId] ?? former);
  final at = DateTime.parse(r['created_at'] as String).toLocal();
  bool changed(String k) => action == 'update' && oldRow[k] != newRow[k];
  String t(String key, [Map<String, String> args = const {}]) => 'activity.$key'.tr(namedArgs: args);

  /// "সাকিবের" for someone else, "নিজের" for the actor themselves ("Sakib's" / "their own").
  String whose(String key) {
    final id = row[key] as String?;
    if (id != null && id == actorId) return t('self');
    return bnOf(names[id] ?? former);
  }

  String name(String key) => firstName(names[row[key]] ?? former);
  String objectName(String key) => bnObject(name(key));

  String text;
  String? old, now;
  switch (table) {
    case 'meals':
      final day = _day(row['date'], today);
      final dayOf = _dayOf(row['date'], today);
      final diffs = [
        for (final k in _meals)
          if (changed(k)) (k, oldRow[k], newRow[k]),
      ];
      if (action == 'insert') {
        final parts = [
          for (final k in _meals)
            if ((row[k] as num? ?? 0) > 0) '${_mealLabel(k)} ${_num(row[k])}',
        ];
        text = t('meals.insert', {
          'whose': whose('user_id'),
          'dayOf': dayOf,
          'day': day,
          'parts': parts.isEmpty ? '' : ' · ${parts.join(', ')}',
        });
      } else if (action == 'delete') {
        text = t('meals.delete', {'whose': whose('user_id'), 'dayOf': dayOf, 'day': day});
      } else if (diffs.length == 1) {
        final (k, o, n) = diffs.first;
        text = t('meals.one', {'whose': whose('user_id'), 'day': day, 'meal': _mealFor(k)});
        old = _num(o);
        now = _num(n);
      } else {
        text = t('meals.many', {'whose': whose('user_id'), 'dayOf': dayOf, 'day': day});
        if (diffs.isNotEmpty) {
          old = diffs.map((d) => '${_mealLabel(d.$1)} ${_num(d.$2)}').join(', ');
          now = diffs.map((d) => '${_mealLabel(d.$1)} ${_num(d.$3)}').join(', ');
        }
      }
    case 'bazar_entries':
      final items = (row['items'] as String?)?.trim();
      final dayOf = _dayOf(row['date'], today);
      final day = _day(row['date'], today);
      if (action == 'insert') {
        final args = {
          'whose': whose('shopper_id'),
          'amount': _money(row['amount']),
          'items': items == null || items.isEmpty ? '' : ', $items',
        };
        text = t(row['shopper_id'] == actorId ? 'bazar.insert' : 'bazar.insertFor', args);
      } else if (action == 'delete') {
        text = t('bazar.delete', {'whose': whose('shopper_id'), 'dayOf': dayOf, 'day': day});
        old = _money(row['amount']);
      } else {
        text = t('bazar.edit', {'whose': whose('shopper_id'), 'dayOf': dayOf, 'day': day});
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
      final args = {'whose': whose('user_id'), 'ledger': ledger};
      if (action == 'insert') {
        text = t('deposit.insert', {
          ...args,
          'amount': _money(row['amount']),
          'method': method == null ? '' : ' ($method)',
        });
      } else if (action == 'delete') {
        text = t('deposit.delete', args);
        old = _money(row['amount']);
      } else {
        text = t('deposit.edit', args);
        if (changed('amount')) {
          old = _money(oldRow['amount']);
          now = _money(newRow['amount']);
        }
      }
    case 'shared_expenses':
      final category = row['category'] as String?;
      final title = '"${sharedTitleOf((row['title'] as String?) ?? sharedTitleToSave('', category), category)}"';
      if (action == 'insert') {
        text = t('shared.insert', {'title': title, 'amount': _money(row['amount'])});
      } else if (action == 'delete') {
        text = t('shared.delete', {'title': title});
        old = _money(row['amount']);
      } else {
        text = t('shared.edit', {'title': title});
        if (changed('amount')) {
          old = _money(oldRow['amount']);
          now = _money(newRow['amount']);
        }
      }
    case 'months':
      final period = row['period'] is String
          ? bnMonthYear(DateTime.parse(row['period'] as String))
          : 'activity.cat.month'.tr();
      if (action == 'insert') {
        text = t('month.start', {'period': period});
      } else if (action == 'delete') {
        text = t('month.delete', {'period': period});
      } else if (changed('closed_at')) {
        text = t(newRow['closed_at'] == null ? 'month.reopen' : 'month.close', {'period': period});
      } else if (changed('stock_out')) {
        text = t('month.stockOut', {'period': _periodFor(period)});
        old = _money(oldRow['stock_out']);
        now = _money(newRow['stock_out']);
      } else if (changed('stock_in') || changed('stock_in_manual')) {
        text = t('month.stockIn', {'period': _periodFor(period)});
        old = _money(oldRow['stock_in']);
        now = _money(newRow['stock_in']);
      } else if (changed('meal_carry_in') || changed('shared_carry_in')) {
        final meal = changed('meal_carry_in');
        text = t('month.carry', {'period': _periodFor(period), 'kind': meal ? 'Meal' : 'Shared'});
        final k = meal ? 'meal_carry_in' : 'shared_carry_in';
        old = _money(oldRow[k]);
        now = _money(newRow[k]);
      } else {
        text = t('month.accounts', {'period': _periodFor(period)});
      }
    case 'mess_members':
      if (action == 'insert') {
        text = row['user_id'] == actorId ? t('member.joined') : t('member.added', {'name': objectName('user_id')});
      } else if (action == 'delete') {
        text = t('member.removed', {'name': objectName('user_id')});
      } else if (changed('left_at') && newRow['left_at'] != null) {
        text = row['user_id'] == actorId ? t('member.left') : t('member.kicked', {'name': objectName('user_id')});
      } else if (changed('left_at')) {
        text = t('member.back', {'name': objectName('user_id')});
      } else if (changed('role')) {
        final toManager = newRow['role'] == 'manager';
        text = t(toManager ? 'member.toManager' : 'member.toMember', {'name': objectName('user_id')});
        old = toManager ? 'Member' : 'Manager';
        now = toManager ? 'Manager' : 'Member';
      } else if (changed('room')) {
        text = t('member.room', {'whose': whose('user_id')});
        old = (oldRow['room'] as String?) ?? '—';
        now = (newRow['room'] as String?) ?? '—';
      } else {
        text = t('member.info', {'whose': whose('user_id')});
      }
    case 'notices':
      final args = {'title': '${row['title'] ?? ''}'};
      if (action == 'insert') {
        text = t('notice.insert', args);
      } else if (action == 'delete') {
        text = t('notice.delete', args);
      } else if (changed('pinned')) {
        text = t(newRow['pinned'] == true ? 'notice.pin' : 'notice.unpin', args);
      } else {
        text = t('notice.edit', args);
      }
    case 'duty_types':
      final args = {'name': row['name'] == null ? t('duty.word') : dutyNameText('${row['name']}')};
      if (action == 'insert') {
        text = t('duty.insert', args);
      } else if (action == 'delete') {
        text = t('duty.delete', args);
      } else if (changed('is_active') && newRow['is_active'] == false) {
        text = t('duty.stop', args);
      } else if (changed('name')) {
        text = t('duty.rename');
        old = dutyNameText('${oldRow['name']}');
        now = dutyNameText('${newRow['name']}');
      } else {
        text = t('duty.reshuffle', args);
      }
    case 'messes':
      if (action == 'insert') {
        text = t('mess.insert', {'name': '${row['name'] ?? ''}'});
      } else if (changed('name')) {
        text = t('mess.rename');
        old = dutyNameText('${oldRow['name']}');
        now = dutyNameText('${newRow['name']}');
      } else if (changed('menu_enabled')) {
        text = t(newRow['menu_enabled'] == true ? 'mess.menuOn' : 'mess.menuOff');
      } else if (changed('menu_repeat_weekly')) {
        text = t(newRow['menu_repeat_weekly'] == true ? 'mess.repeat' : 'mess.noRepeat');
      } else if (changed('invite_code')) {
        text = t('mess.invite');
      } else if (changed('default_split')) {
        text = t('mess.split');
      } else {
        text = t('mess.info');
      }
    default:
      text = t('other');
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
