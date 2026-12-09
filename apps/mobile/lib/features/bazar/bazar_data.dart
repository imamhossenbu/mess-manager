import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data_words.dart' show bazarDutyName;
import '../mess/home_data.dart';

class BazarEntry {
  const BazarEntry({
    required this.id,
    required this.date,
    required this.shopperId,
    required this.amount,
    this.items,
    this.receiptPath,
    this.createdBy,
    this.paidBy,
  });

  final String id;
  final DateTime date;
  final String shopperId;
  final num amount;
  final String? items;
  final String? receiptPath; // object path inside the "receipts" bucket
  final String? createdBy;
  final String? paidBy; // member who paid (counted as their meal deposit); null = the mess fund

  bool get paidByMember => paidBy != null;

  factory BazarEntry.fromRow(Map r) => BazarEntry(
    id: r['id'] as String,
    date: DateTime.parse(r['date'] as String),
    shopperId: r['shopper_id'] as String,
    amount: r['amount'] as num,
    items: r['items'] as String?,
    receiptPath: r['receipt_url'] as String?,
    createdBy: r['created_by'] as String?,
    paidBy: r['paid_by'] as String?,
  );
}

const _cols = 'id, date, shopper_id, amount, items, receipt_url, created_by, paid_by';

/// One calendar month of bazar, newest first.
Future<List<BazarEntry>> loadBazarMonth(SupabaseClient db, String mess, DateTime month) async {
  final first = DateTime(month.year, month.month);
  final next = DateTime(first.year, first.month + 1);
  final rows =
      await db
              .from('bazar_entries')
              .select(_cols)
              .eq('mess_id', mess)
              .gte('date', isoDate(first))
              .lt('date', isoDate(next))
              .order('date', ascending: false)
              .order('created_at', ascending: false)
          as List;
  return rows.cast<Map>().map(BazarEntry.fromRow).toList();
}

num bazarTotal(Iterable<BazarEntry> list) => list.fold<num>(0, (a, b) => a + b.amount);
int bazarDays(Iterable<BazarEntry> list) => list.map((e) => e.date).toSet().length;

/// The mess's bazar duty type: an active duty whose name contains "বাজার".
class BazarDuty {
  const BazarDuty({required this.id, required this.rotation, required this.frequency, required this.intervalDays});
  final String id;
  final List<String> rotation;
  final String frequency; // daily | weekly | every_n_days
  final int intervalDays;

  /// Days between turns.
  int get step => frequency == 'daily'
      ? 1
      : frequency == 'weekly'
      ? 7
      : intervalDays;
}

Future<BazarDuty?> loadBazarDuty(SupabaseClient db, String mess) async {
  final rows =
      await db
              .from('duty_types')
              .select('id, name, rotation, frequency, interval_days')
              .eq('mess_id', mess)
              .eq('is_active', true)
              .or('name.ilike.%$bazarDutyName%,name.ilike.%bazar%')
              .order('created_at', ascending: true)
              .limit(1)
          as List;
  final r = rows.cast<Map>().firstOrNull;
  if (r == null) return null;
  return BazarDuty(
    id: r['id'] as String,
    rotation: List<String>.from(r['rotation'] as List),
    frequency: r['frequency'] as String,
    intervalDays: r['interval_days'] as int,
  );
}

class BazarTurn {
  const BazarTurn({required this.date, required this.userId, required this.done});
  final DateTime date;
  final String userId;
  final bool done;
}

/// Bazar turns from [from] for [days] days, oldest first.
Future<List<BazarTurn>> loadBazarTurns(SupabaseClient db, String dutyId, DateTime from, {int days = 14}) async {
  final rows =
      await db
              .from('duty_roster')
              .select('date, user_id, done_at')
              .eq('duty_type_id', dutyId)
              .gte('date', isoDate(from))
              .lte('date', isoDate(from.add(Duration(days: days - 1))))
              .order('date', ascending: true)
          as List;
  return [
    for (final r in rows.cast<Map>())
      BazarTurn(date: DateTime.parse(r['date'] as String), userId: r['user_id'] as String, done: r['done_at'] != null),
  ];
}

/// Creates or updates the bazar rotation and rebuilds the next 30 days of turns from [start].
Future<void> saveBazarRotation(
  SupabaseClient db, {
  required String mess,
  required BazarDuty? existing,
  required List<String> rotation,
  required int step,
  required DateTime start,
}) async {
  final values = {
    'rotation': rotation,
    'frequency': step == 1
        ? 'daily'
        : step == 7
        ? 'weekly'
        : 'every_n_days',
    'interval_days': step,
    'start_date': isoDate(start),
    'is_active': true,
  };
  final String id;
  if (existing == null) {
    final row = await db
        .from('duty_types')
        .insert({...values, 'mess_id': mess, 'name': bazarDutyName, 'icon': 'shopping_bag'})
        .select('id')
        .single();
    id = row['id'] as String;
  } else {
    await db.from('duty_types').update(values).eq('id', existing.id);
    id = existing.id;
  }
  await db.rpc(
    'generate_duty_roster',
    params: {'p_type': id, 'p_from': isoDate(start), 'p_to': isoDate(start.add(const Duration(days: 29)))},
  );
}

/// Meal rate before and after adding/editing a bazar of [amount] (replacing [oldAmount] in the same month).
({num before, num after, num meals}) ratePreview({
  required num monthBazar,
  required num monthMeals,
  required num amount,
  num oldAmount = 0,
}) {
  if (monthMeals <= 0) return (before: 0, after: 0, meals: 0);
  return (before: monthBazar / monthMeals, after: (monthBazar - oldAmount + amount) / monthMeals, meals: monthMeals);
}

/// "১,২৫০" or "1250.50" -> 1250.5; null when not a positive amount.
num? parseAmount(String raw) {
  const bn = '০১২৩৪৫৬৭৮৯';
  final ascii = raw
      .split('')
      .map((c) {
        final i = bn.indexOf(c);
        return i >= 0 ? '$i' : c;
      })
      .join()
      .replaceAll(',', '')
      .trim();
  final v = num.tryParse(ascii);
  if (v == null || v <= 0 || v > 9999999999) return null;
  return (v * 100).round() / 100;
}
