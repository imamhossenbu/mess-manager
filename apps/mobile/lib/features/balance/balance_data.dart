import 'package:supabase_flutter/supabase_flutter.dart';

import '../deposit/deposit_data.dart';
import '../mess/home_data.dart';
import '../shared/shared_data.dart';

/// One member's own account for a month, both khatas.
class MyBalance {
  const MyBalance({
    this.meals = 0,
    this.mealRate = 0,
    this.mealCost = 0,
    this.mealDeposit = 0,
    this.sharedCost = 0,
    this.sharedDeposit = 0,
    this.deposits = const [],
    this.shared = const [],
  });

  final num meals;
  final num mealRate;
  final num mealCost;
  final num mealDeposit;
  final num sharedCost;
  final num sharedDeposit;
  final List<Deposit> deposits; // mine, both khatas, newest first
  final List<SharedExpense> shared; // costs I have a share in, newest first

  /// positive = gets money back, negative = has to pay
  num get mealBalance => _paisa(mealDeposit - mealCost);
  num get sharedBalance => _paisa(sharedDeposit - sharedCost);

  static num _paisa(num v) => (v * 100).round() / 100;
}

Future<MyBalance> loadMyBalance(SupabaseClient db, String mess, String me, DateTime month) async {
  final first = DateTime(month.year, month.month);
  final mo = await db.from('months').select('id').eq('mess_id', mess).eq('period', isoDate(first)).maybeSingle();
  if (mo == null) return const MyBalance(); // nothing was ever recorded for that month

  final monthId = mo['id'] as String;
  final r = await Future.wait<dynamic>([
    db.rpc('month_totals', params: {'p_month': monthId}),
    db.rpc('member_balances', params: {'p_month': monthId}),
    loadDeposits(db, mess, first),
    loadSharedMonth(db, mess, first),
  ]);
  final totals = ((r[0] as List).firstOrNull as Map?) ?? const {};
  final mine = (r[1] as List).cast<Map>().where((b) => b['user_id'] == me).firstOrNull ?? const {};
  num n(Map m, String k) => (m[k] as num?) ?? 0;

  return MyBalance(
    meals: n(mine, 'meals'),
    mealRate: n(totals, 'meal_rate'),
    mealCost: n(mine, 'meal_cost'),
    mealDeposit: n(mine, 'meal_deposit'),
    sharedCost: n(mine, 'shared_cost'),
    sharedDeposit: n(mine, 'shared_deposit'),
    deposits: (r[2] as List<Deposit>).where((d) => d.userId == me).toList(),
    shared: (r[3] as List<SharedExpense>).where((e) => e.shares.containsKey(me)).toList(),
  );
}
