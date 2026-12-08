import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../mess/home_data.dart' show isoDate, menuDay;

/// weekly_menu meal_time values (data ids), with their names in the current language, in the order shown.
List<(String, String)> get mealTimes => [
  ('breakfast', 'meals.time.breakfast'.tr()),
  ('lunch', 'meals.time.lunch'.tr()),
  ('dinner', 'meals.time.dinner'.tr()),
];

/// The Saturday a date's week starts on.
DateTime menuWeekStart(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: menuDay(day)));
}

/// "৫ – ১১ ডিসেম্বর" / "২৮ নভেম্বর – ৪ ডিসেম্বর"
String menuWeekLabel(DateTime start) {
  final end = start.add(const Duration(days: 6));
  if (start.month == end.month) return '${bnDigits(start.day)} – ${bnDayMonth(end)}';
  return '${bnDayMonth(start)} – ${bnDayMonth(end)}';
}

typedef DayMenu = Map<String, List<String>>; // meal_time -> items

class MenuWeek {
  const MenuWeek({
    required this.enabled,
    required this.repeat,
    required this.weekStart,
    required this.repeating,
    required this.thisWeek,
  });
  final bool enabled; // messes.menu_enabled
  final bool repeat; // messes.menu_repeat_weekly
  final DateTime weekStart;
  final Map<int, DayMenu> repeating; // week_start null
  final Map<int, DayMenu> thisWeek; // week_start = weekStart

  /// What a day shows: its own entry for this week if there is one, else the repeating day.
  /// When the menu repeats every week only the repeating menu counts.
  DayMenu day(int d) => (!repeat ? thisWeek[d] : null) ?? repeating[d] ?? const {};

  List<String> items(int d, String meal) => day(d)[meal] ?? const [];

  bool get isEmpty => List.generate(7, day).every((m) => m.values.every((l) => l.isEmpty));

  /// The week_start edits go to: null while repeating, else this week.
  String? get editWeek => repeat ? null : isoDate(weekStart);
}

Future<MenuWeek> loadMenu(SupabaseClient db, String mess, DateTime weekStart) async {
  final week = isoDate(weekStart);
  final res = await Future.wait<dynamic>([
    db.from('messes').select('menu_enabled, menu_repeat_weekly').eq('id', mess).single(),
    db
        .from('weekly_menu')
        .select('week_start, day, meal_time, items')
        .eq('mess_id', mess)
        .or('week_start.is.null,week_start.eq.$week'),
  ]);
  final m = res[0] as Map;
  final repeating = <int, DayMenu>{}, thisWeek = <int, DayMenu>{};
  for (final r in res[1] as List) {
    final target = r['week_start'] == null ? repeating : thisWeek;
    (target[r['day'] as int] ??= {})[r['meal_time'] as String] = List<String>.from(r['items'] as List);
  }
  return MenuWeek(
    enabled: m['menu_enabled'] as bool? ?? false,
    repeat: m['menu_repeat_weekly'] as bool? ?? true,
    weekStart: weekStart,
    repeating: repeating,
    thisWeek: thisWeek,
  );
}

Future<void> setMenuItems(SupabaseClient db, String mess, String? week, int day, String meal, List<String> items) =>
    db.rpc('set_menu_items', params: {'p_mess': mess, 'p_week': week, 'p_day': day, 'p_meal': meal, 'p_items': items});

Future<void> copyMenuDay(SupabaseClient db, String mess, String? week, int from, List<int> to) =>
    db.rpc('copy_menu_day', params: {'p_mess': mess, 'p_week': week, 'p_from': from, 'p_to': to});

Future<void> setMenuFlags(SupabaseClient db, String mess, {bool? enabled, bool? repeat}) =>
    db.from('messes').update({'menu_enabled': ?enabled, 'menu_repeat_weekly': ?repeat}).eq('id', mess);
