import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data_words.dart' show dutyNameText, isBazarDutyName;
import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../mess/home_data.dart' show isoDate, todayBd;

/// One colour per duty type, in the order the types were created.
/// The dark set is lighter so the dots stand out on a dark card.
List<Color> get dutyPalette => AppColors.isDark ? _dutyDark : _dutyLight;
const _dutyLight = [
  Color(0xFFD97706),
  Color(0xFF0F5E4A),
  Color(0xFF1E40AF),
  Color(0xFF0891B2),
  Color(0xFF7C3AED),
  Color(0xFFBE185D),
  Color(0xFF4D7C0F),
];
const _dutyDark = [
  Color(0xFFF59E0B),
  Color(0xFF34B58A),
  Color(0xFF6B93F0),
  Color(0xFF22B8D8),
  Color(0xFFA98BF5),
  Color(0xFFEC6AA6),
  Color(0xFF84B83A),
];

class DutyType {
  const DutyType({
    required this.id,
    required this.name,
    required this.step,
    required this.rotation,
    required this.colorIndex,
    this.turnDays = 1,
  });
  final String id, name;
  final int step; // days between turns
  final int turnDays; // duty-days one person keeps it before the next takes over
  final List<String> rotation;
  final int colorIndex;

  /// Read at build time so it follows light / dark.
  Color get color => dutyPalette[colorIndex % dutyPalette.length];

  bool get isBazar => isBazarDutyName(name);

  /// The name to show: the app's own bazar name follows the language.
  String get displayName => dutyNameText(name);
}

/// "প্রতিদিন" / "একদিন পর পর" / "সপ্তাহে ১ দিন" / "৩ দিন পর পর"
String stepLabel(int step) => switch (step) {
  1 => 'duty.step.daily'.tr(),
  2 => 'duty.step.alternate'.tr(),
  7 => 'duty.step.weekly'.tr(),
  _ => 'duty.step.everyN'.tr(namedArgs: {'n': bnDigits(step)}),
};

/// How long one person keeps the duty: "১ সপ্তাহ" / "৩ দিন" for daily duties, "২ বার" otherwise.
String turnLabel(int turn, int step) => step == 1
    ? (turn == 7 ? 'duty.turn.week'.tr() : countLabel('common.days', turn))
    : countLabel('duty.turn.times', turn);

class DutyEntry {
  const DutyEntry({required this.id, required this.typeId, required this.date, required this.userId, this.doneAt});
  final String id, typeId, userId;
  final DateTime date;
  final DateTime? doneAt;
  bool get done => doneAt != null;
}

class DutySwap {
  const DutySwap({
    required this.id,
    required this.rosterId,
    required this.from,
    required this.to,
    required this.date,
    required this.typeId,
    this.message,
  });
  final String id, rosterId, from, to, typeId;
  final DateTime date;
  final String? message;
}

class DutyBoard {
  const DutyBoard({required this.types, required this.entries, required this.swaps, this.next});
  final List<DutyType> types;
  final List<DutyEntry> entries; // in the asked range, by date
  final List<DutySwap> swaps; // pending, to or from me
  final DutyEntry? next; // my next duty that is not done yet

  DutyType? type(String id) => types.where((t) => t.id == id).firstOrNull;
}

DutyEntry _entry(Map r) => DutyEntry(
  id: r['id'] as String,
  typeId: r['duty_type_id'] as String,
  date: DateTime.parse(r['date'] as String),
  userId: r['user_id'] as String,
  doneAt: r['done_at'] == null ? null : DateTime.parse(r['done_at'] as String),
);

const _entryCols = 'id, duty_type_id, date, user_id, done_at';

/// Fills in missing future days first (best effort), then loads [from]..[to].
Future<DutyBoard> loadDutyBoard(SupabaseClient db, String mess, String me, DateTime from, DateTime to) async {
  try {
    await db.rpc('extend_duty_rosters', params: {'p_mess': mess});
  } catch (_) {
    // the roster still shows whatever is there
  }
  final today = isoDate(todayBd());
  final res = await Future.wait([
    db
        .from('duty_types')
        .select('id, name, frequency, interval_days, turn_days, rotation')
        .eq('mess_id', mess)
        .eq('is_active', true)
        .order('created_at', ascending: true),
    db
        .from('duty_roster')
        .select(_entryCols)
        .eq('mess_id', mess)
        .gte('date', isoDate(from))
        .lte('date', isoDate(to))
        .order('date', ascending: true),
    db
        .from('duty_swaps')
        .select(
          'id, roster_id, requested_by, requested_to, message, duty_roster!duty_swaps_roster_id_fkey(date, duty_type_id)',
        )
        .eq('mess_id', mess)
        .eq('status', 'pending')
        .or('requested_to.eq.$me,requested_by.eq.$me')
        .order('created_at', ascending: true),
    db
        .from('duty_roster')
        .select(_entryCols)
        .eq('mess_id', mess)
        .eq('user_id', me)
        .isFilter('done_at', null)
        .gte('date', today)
        .order('date', ascending: true)
        .limit(1),
  ]);
  final types = <DutyType>[];
  for (final r in res[0]) {
    final step = switch (r['frequency']) {
      'daily' => 1,
      'weekly' => 7,
      _ => r['interval_days'] as int,
    };
    types.add(
      DutyType(
        id: r['id'] as String,
        name: r['name'] as String,
        step: step,
        turnDays: (r['turn_days'] as int?) ?? 1,
        rotation: List<String>.from(r['rotation'] as List),
        colorIndex: types.length,
      ),
    );
  }
  final active = {for (final t in types) t.id};
  return DutyBoard(
    types: types,
    entries: [for (final r in res[1]) _entry(r)].where((e) => active.contains(e.typeId)).toList(),
    swaps: [
      for (final r in res[2])
        if (r['duty_roster'] != null)
          DutySwap(
            id: r['id'] as String,
            rosterId: r['roster_id'] as String,
            from: r['requested_by'] as String,
            to: r['requested_to'] as String,
            message: r['message'] as String?,
            date: DateTime.parse((r['duty_roster'] as Map)['date'] as String),
            typeId: (r['duty_roster'] as Map)['duty_type_id'] as String,
          ),
    ],
    next: [for (final r in res[3]) _entry(r)].where((e) => active.contains(e.typeId)).firstOrNull,
  );
}

Future<void> markDutyDone(SupabaseClient db, String roster, bool done) =>
    db.rpc('mark_duty_done', params: {'p_roster': roster, 'p_done': done});

/// Manager hands one day's duty to someone else.
Future<void> reassignDuty(SupabaseClient db, String roster, String user) =>
    db.from('duty_roster').update({'user_id': user}).eq('id', roster);

/// Manager gives every not-done turn of [type] from [from] to [to] to [user].
Future<void> assignDutyRange(SupabaseClient db, String type, DateTime from, DateTime to, String user) =>
    db.rpc('assign_duty_range', params: {'p_type': type, 'p_from': isoDate(from), 'p_to': isoDate(to), 'p_user': user});

Future<void> requestDutySwap(SupabaseClient db, String roster, String to, String? message) => db.rpc(
  'request_duty_swap',
  params: {'p_roster': roster, 'p_to': to, 'p_message': (message ?? '').trim().isEmpty ? null : message!.trim()},
);

Future<void> respondDutySwap(SupabaseClient db, String swap, bool accept) =>
    db.rpc('respond_duty_swap', params: {'p_swap': swap, 'p_accept': accept});

/// Creates or changes a duty type, then lays out turns from today for the next 30 days.
/// Turns already ticked off stay as they are.
Future<void> saveDutyType(
  SupabaseClient db, {
  required String mess,
  DutyType? existing,
  required String name,
  required int step,
  int turnDays = 1,
  required List<String> rotation,
}) async {
  final today = todayBd();
  final values = {
    'name': name.trim(),
    'frequency': step == 1
        ? 'daily'
        : step == 7
        ? 'weekly'
        : 'every_n_days',
    'interval_days': step,
    'turn_days': turnDays,
    'rotation': rotation,
    'start_date': isoDate(today),
    'is_active': true,
  };
  final String id;
  if (existing == null) {
    final row = await db.from('duty_types').insert({...values, 'mess_id': mess}).select('id').single();
    id = row['id'] as String;
  } else {
    await db.from('duty_types').update(values).eq('id', existing.id);
    id = existing.id;
  }
  // generate_duty_roster clears the undone turns in the range before laying them out again
  await db.rpc(
    'generate_duty_roster',
    params: {'p_type': id, 'p_from': isoDate(today), 'p_to': isoDate(today.add(const Duration(days: 30)))},
  );
}

/// Stops a duty type: no new turns, future undone turns removed, history kept.
Future<void> stopDutyType(SupabaseClient db, String id) async {
  await db.from('duty_types').update({'is_active': false}).eq('id', id);
  await db
      .from('duty_roster')
      .delete()
      .eq('duty_type_id', id)
      .gte('date', isoDate(todayBd()))
      .isFilter('done_at', null);
}
