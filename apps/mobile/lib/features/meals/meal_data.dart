import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../mess/home_data.dart';
import '../session/session_controller.dart';

/// Tap cycle for a meal cell: 0 → 0.5 → 1 → 1.5 → 2 → 0
/// Most one box can hold: 2 meals, or 10 guest meals.
num mealCap({bool guest = false}) => guest ? 10 : 2;

/// Tap: half a meal more, stopping at the cap.
num raiseMeal(num v, {bool guest = false}) => v >= mealCap(guest: guest) ? v : v + 0.5;

/// The − button: half a meal less, never below 0.
num lowerMeal(num v) => v <= 0.5 ? 0 : v - 0.5;

num liveRate(num bazar, num meals) => meals > 0 ? bazar / meals : 0;

String initialOf(String name) => name.trim().isEmpty ? '?' : name.trim().characters.first;

String firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

class MemberLite {
  const MemberLite({required this.userId, required String name, required this.active, required this.isManager})
      // ignore: prefer_initializing_formals
      : _name = name;
  final String userId;
  final String _name;
  final bool active;
  final bool isManager;

  /// "No name" is looked up when shown, so a cached list follows a language switch.
  String get name => _name.trim().isEmpty ? 'meals.noName'.tr() : _name;
}

/// Everyone who has ever been in the mess, active first, in join order.
final messMembersProvider = FutureProvider.autoDispose<List<MemberLite>>((ref) async {
  final s = ref.watch(sessionProvider);
  final rows = await s.client
      .from('mess_members')
      .select('user_id, role, left_at, profiles(full_name)')
      .eq('mess_id', s.membership!.messId)
      .order('joined_at', ascending: true) as List;
  final list = [
    for (final r in rows.cast<Map>())
      MemberLite(
        userId: r['user_id'] as String,
        name: ((r['profiles'] as Map?)?['full_name'] as String?) ?? '',
        active: r['left_at'] == null,
        isManager: r['role'] == 'manager',
      ),
  ];
  // List.sort is not stable: split instead, keeping join order inside each group
  return [...list.where((m) => m.active), ...list.where((m) => !m.active)];
});

/// Column names for [breakfast, lunch, dinner, guest], in the current language.
List<String> get mealColumnLabels => [
  'meals.time.breakfast'.tr(),
  'meals.time.lunch'.tr(),
  'meals.time.dinner'.tr(),
  'meals.time.guest'.tr(),
];

/// [breakfast, lunch, dinner, guest]
typedef MealRow = List<num>;

MealRow mealRowOf(Map r) => [
      (r['breakfast'] as num?) ?? 0,
      (r['lunch'] as num?) ?? 0,
      (r['dinner'] as num?) ?? 0,
      (r['guest'] as num?) ?? 0,
    ];

num rowTotal(MealRow r) => r.fold<num>(0, (a, b) => a + b);

bool sameRow(MealRow a, MealRow b) => a.length == b.length && List.generate(a.length, (i) => a[i] == b[i]).every((x) => x);

DateTime monthStart(DateTime d) => DateTime(d.year, d.month);

/// Month totals without creating a month row (browsing must not add empty months).
/// [bazar] is the meal cost (leftover stock in + bazar − stock out), which the meal rate divides.
Future<({num meals, num bazar, num cash})> monthTotalsFor(SupabaseClient db, String mess, DateTime anyDay) async {
  final month = await db
      .from('months')
      .select('id')
      .eq('mess_id', mess)
      .eq('period', isoDate(monthStart(anyDay)))
      .maybeSingle();
  if (month == null) return (meals: 0, bazar: 0, cash: 0);
  final t = (await db.rpc('month_totals', params: {'p_month': month['id']}) as List).first as Map;
  return (
    meals: (t['total_meals'] as num?) ?? 0,
    bazar: (t['meal_cost'] as num?) ?? (t['bazar_total'] as num?) ?? 0,
    cash: (t['meal_carry_out'] as num?) ?? 0,
  );
}

Future<Map<String, MealRow>> mealsOn(SupabaseClient db, String mess, DateTime day) async {
  final rows = await db
      .from('meals')
      .select('user_id, breakfast, lunch, dinner, guest')
      .eq('mess_id', mess)
      .eq('date', isoDate(day)) as List;
  return {for (final r in rows.cast<Map>()) r['user_id'] as String: mealRowOf(r)};
}

class MonthMeals {
  const MonthMeals({required this.byUserDay, required this.meals, required this.bazar, this.ids = const {}});
  final Map<String, Map<int, MealRow>> byUserDay; // user -> day of month -> row
  final Map<String, Map<int, String>> ids; // user -> day of month -> meals.id (for reporting)
  final num meals;
  final num bazar;
  num get rate => liveRate(bazar, meals);

  /// null user = everyone
  num dayTotal(int day, String? user) {
    if (user != null) return rowTotal(byUserDay[user]?[day] ?? const [0, 0, 0, 0]);
    return byUserDay.values.fold<num>(0, (a, m) => a + rowTotal(m[day] ?? const [0, 0, 0, 0]));
  }

  bool hasDay(int day, String? user) =>
      user == null ? byUserDay.values.any((m) => m.containsKey(day)) : (byUserDay[user]?.containsKey(day) ?? false);

  num total(String? user) {
    final maps = user == null ? byUserDay.values : [byUserDay[user] ?? const <int, MealRow>{}];
    return maps.fold<num>(0, (a, m) => a + m.values.fold<num>(0, (b, r) => b + rowTotal(r)));
  }
}

Future<MonthMeals> loadMonthMeals(SupabaseClient db, String mess, DateTime month) async {
  final first = monthStart(month);
  final next = DateTime(first.year, first.month + 1);
  // typed futures, so a change to the totals record cannot break this at runtime
  final rowsF = db
      .from('meals')
      .select('id, user_id, date, breakfast, lunch, dinner, guest')
      .eq('mess_id', mess)
      .gte('date', isoDate(first))
      .lt('date', isoDate(next));
  final totalsF = monthTotalsFor(db, mess, first);
  final rows = await rowsF as List;
  final t = await totalsF;
  final by = <String, Map<int, MealRow>>{};
  final ids = <String, Map<int, String>>{};
  for (final r in rows.cast<Map>()) {
    final day = DateTime.parse(r['date'] as String).day;
    final user = r['user_id'] as String;
    (by[user] ??= {})[day] = mealRowOf(r);
    (ids[user] ??= {})[day] = r['id'] as String;
  }
  return MonthMeals(byUserDay: by, meals: t.meals, bazar: t.bazar, ids: ids);
}
