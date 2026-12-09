import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../deposit/deposit_data.dart' show Ledger;
import '../mess/home_data.dart';

/// One member's line in the month table (current month only, no carry).
class MemberLine {
  const MemberLine({
    required this.userId,
    this.name,
    required this.active,
    required this.meals,
    required this.mealDeposit,
    required this.mealCost,
    required this.sharedDeposit,
    required this.sharedCost,
  });

  final String userId;
  // null = no name saved (a former member)
  final String? name;
  final bool active;
  final num meals, mealDeposit, mealCost, sharedDeposit, sharedCost;

  /// The name to show, resolved in the current language.
  String get displayName => name ?? 'summary.formerMember'.tr();

  num deposit(Ledger l) => l == Ledger.meal ? mealDeposit : sharedDeposit;
  num cost(Ledger l) => l == Ledger.meal ? mealCost : sharedCost;
  num balance(Ledger l) => ((deposit(l) - cost(l)) * 100).round() / 100;

  factory MemberLine.fromRow(Map r) => MemberLine(
    userId: r['user_id'] as String,
    name: r['full_name'] as String?,
    active: r['is_active'] == true,
    meals: (r['meals'] as num?) ?? 0,
    mealDeposit: (r['meal_deposit'] as num?) ?? 0,
    mealCost: (r['meal_cost'] as num?) ?? 0,
    sharedDeposit: (r['shared_deposit'] as num?) ?? 0,
    sharedCost: (r['shared_cost'] as num?) ?? 0,
  );
}

/// The whole mess's account for one month. Money never carries to the next month;
/// only leftover bazar goods (stock, as a money value) do.
class MonthSummary {
  const MonthSummary({
    required this.month,
    this.monthId,
    this.closed = false,
    this.totalMeals = 0,
    this.mealRate = 0,
    this.mealDeposits = 0,
    this.bazarTotal = 0,
    this.bazarFund = 0,
    this.stockIn = 0,
    this.stockInManual = false,
    this.hasPrevMonth = false,
    this.stockOut = 0,
    this.mealCost = 0,
    this.sharedDeposits = 0,
    this.sharedTotal = 0,
    this.members = const [],
  });

  final DateTime month; // first day
  final String? monthId; // null = nothing was ever recorded for that month
  final bool closed;
  final num totalMeals, mealRate;
  final num mealDeposits; // includes bazar paid by members
  final num bazarTotal, bazarFund; // all bazar / paid from the mess fund
  final num stockIn, stockOut, mealCost; // mealCost = stockIn + bazarTotal - stockOut
  final bool stockInManual;
  final bool hasPrevMonth; // false = the mess's first month: nothing to take the stock in from
  final num sharedDeposits, sharedTotal;
  final List<MemberLine> members;

  bool get exists => monthId != null;

  /// Bazar paid by members (each also counts as that member's meal deposit).
  num get bazarMembers => bazarTotal - bazarFund;

  /// Deposits that came in as money (a member paying for a bazar is not cash in hand).
  num cashDeposits(Ledger l) => l == Ledger.meal ? mealDeposits - bazarMembers : sharedDeposits;

  /// What the cash spent: mess-fund bazar, or all shared costs.
  num cashSpent(Ledger l) => l == Ledger.meal ? bazarFund : sharedTotal;

  /// Cash the mess holds this month (settled at month end, never carried).
  num cash(Ledger l) => ((cashDeposits(l) - cashSpent(l)) * 100).round() / 100;
}

num _n(Map m, String k) => (m[k] as num?) ?? 0;

/// The current month is created on demand; a past month that never had a row stays empty.
Future<MonthSummary> loadMonthSummary(SupabaseClient db, String mess, DateTime month) async {
  final first = DateTime(month.year, month.month);
  final today = todayBd();
  String? id;
  if (first == DateTime(today.year, today.month)) {
    id = await db.rpc('get_or_create_month', params: {'p_mess': mess}) as String;
  } else {
    final row = await db.from('months').select('id').eq('mess_id', mess).eq('period', isoDate(first)).maybeSingle();
    id = row?['id'] as String?;
  }
  if (id == null) return MonthSummary(month: first);

  final r = await Future.wait<dynamic>([
    db.rpc('month_totals', params: {'p_month': id}),
    db.rpc('member_balances', params: {'p_month': id}),
    db.from('months').select('closed_at').eq('id', id).single(),
    db.from('months').select('id').eq('mess_id', mess).lt('period', isoDate(first)).limit(1),
  ]);
  final t = ((r[0] as List).firstOrNull as Map?) ?? const {};
  final members = (r[1] as List).cast<Map>().map(MemberLine.fromRow).toList()
    ..sort((a, b) {
      if (a.active != b.active) return a.active ? -1 : 1; // former members last
      if (a.name == null || b.name == null) return a.name == null ? (b.name == null ? 0 : 1) : -1;
      return a.name!.compareTo(b.name!);
    });
  final mo = r[2] as Map;

  return MonthSummary(
    month: first,
    monthId: id,
    closed: mo['closed_at'] != null,
    totalMeals: _n(t, 'total_meals'),
    mealRate: _n(t, 'meal_rate'),
    mealDeposits: _n(t, 'meal_deposits'),
    bazarTotal: _n(t, 'bazar_total'),
    bazarFund: _n(t, 'bazar_fund'),
    stockIn: _n(t, 'stock_in'),
    stockInManual: t['stock_in_manual'] == true,
    hasPrevMonth: (r[3] as List).isNotEmpty,
    stockOut: _n(t, 'stock_out'),
    mealCost: _n(t, 'meal_cost'),
    sharedDeposits: _n(t, 'shared_deposits'),
    sharedTotal: _n(t, 'shared_total'),
    members: members,
  );
}

/// Manager sets the leftover stock. [stockIn] null = take it from last month's stock out again.
Future<void> setStock(SupabaseClient db, MonthSummary s, {required num? stockIn, required num stockOut}) => db.rpc(
  'set_month_stock',
  params: {'p_month': s.monthId, 'p_stock_in': stockIn, 'p_stock_out': stockOut},
);

Future<void> closeMonth(SupabaseClient db, String monthId, {required bool close}) =>
    db.rpc('close_month', params: {'p_month': monthId, 'p_close': close});
