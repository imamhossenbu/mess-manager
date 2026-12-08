import 'package:easy_localization/easy_localization.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../mess/home_data.dart';

/// Which khata a deposit goes to: meal (bazar + meals) or shared (rent, bills, buya).
enum Ledger { meal, shared }

const depositMethods = ['cash', 'bkash', 'nagad', 'bank'];

String methodLabel(String? m) => switch (m) {
  'cash' => 'Cash',
  'bkash' => 'bKash',
  'nagad' => 'Nagad',
  'bank' => 'Bank',
  'other' => 'deposit.method.other'.tr(),
  _ => '',
};

class Deposit {
  const Deposit({
    required this.id,
    required this.userId,
    required this.ledger,
    required this.amount,
    required this.date,
    this.method,
    this.note,
    this.bazarId,
  });

  final String id;
  final String userId;
  final Ledger ledger;
  final num amount;
  final DateTime date;
  final String? method;
  final String? note; // transaction id or a short note
  final String? bazarId; // set when it came from a bazar paid from the shopper's own pocket

  bool get fromBazar => bazarId != null;

  factory Deposit.fromRow(Map r) => Deposit(
    id: r['id'] as String,
    userId: r['user_id'] as String,
    ledger: r['ledger'] == 'shared' ? Ledger.shared : Ledger.meal,
    amount: r['amount'] as num,
    date: DateTime.parse(r['date'] as String),
    method: r['method'] as String?,
    note: r['note'] as String?,
    bazarId: r['bazar_id'] as String?,
  );
}

/// Both khatas' deposits for one calendar month, newest first.
Future<List<Deposit>> loadDeposits(SupabaseClient db, String mess, DateTime month) async {
  final first = DateTime(month.year, month.month);
  final next = DateTime(first.year, first.month + 1);
  final rows =
      await db
              .from('deposits')
              .select('id, user_id, ledger, amount, date, method, note, bazar_id')
              .eq('mess_id', mess)
              .gte('date', isoDate(first))
              .lt('date', isoDate(next))
              .order('date', ascending: false)
              .order('created_at', ascending: false)
          as List;
  return rows.cast<Map>().map(Deposit.fromRow).toList();
}

num depositTotal(Iterable<Deposit> list) => list.fold<num>(0, (a, b) => a + b.amount);

Future<void> saveDeposit(
  SupabaseClient db, {
  required String mess,
  String? id,
  required String userId,
  required Ledger ledger,
  required num amount,
  required DateTime date,
  String? method,
  String? note,
}) async {
  final row = {
    'user_id': userId,
    'ledger': ledger.name,
    'amount': amount,
    'date': isoDate(date),
    'method': method,
    'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
  };
  if (id == null) {
    await db.from('deposits').insert({...row, 'mess_id': mess});
  } else {
    await db.from('deposits').update(row).eq('id', id);
  }
}
