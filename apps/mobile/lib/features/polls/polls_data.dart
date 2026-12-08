import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';

class PollOption {
  const PollOption({required this.id, required this.label, this.createdBy, this.voters = const []});
  final String id, label;
  final String? createdBy;
  final List<String> voters; // user ids
}

class Poll {
  const Poll({
    required this.id,
    required this.question,
    required this.multiple,
    required this.memberOptions,
    required this.createdAt,
    required this.options,
    this.createdBy,
    this.closesAt,
  });
  final String id, question;
  final bool multiple, memberOptions;
  final DateTime createdAt;
  final DateTime? closesAt;
  final String? createdBy;
  final List<PollOption> options; // in the order they were added

  bool closedAt(DateTime now) => closesAt != null && !closesAt!.isAfter(now);

  /// Everyone who voted at least once.
  Set<String> get voters => {for (final o in options) ...o.voters};

  Set<String> myChoices(String me) => {
    for (final o in options)
      if (o.voters.contains(me)) o.id,
  };

  int get topVotes => options.fold(0, (m, o) => o.voters.length > m ? o.voters.length : m);

  /// Options with the most votes (empty when nobody voted).
  List<PollOption> get leaders => topVotes == 0 ? const [] : options.where((o) => o.voters.length == topVotes).toList();

  bool canManage(String me, bool manager) => manager || createdBy == me;
}

Poll _poll(Map r) {
  final votes = <String, List<String>>{};
  for (final v in (r['poll_votes'] as List? ?? const [])) {
    (votes[v['option_id'] as String] ??= []).add(v['user_id'] as String);
  }
  return Poll(
    id: r['id'] as String,
    question: r['question'] as String,
    multiple: r['allow_multiple'] as bool? ?? false,
    memberOptions: r['allow_member_options'] as bool? ?? true,
    createdBy: r['created_by'] as String?,
    createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
    closesAt: r['closes_at'] == null ? null : DateTime.parse(r['closes_at'] as String).toLocal(),
    options: [
      for (final o in (r['poll_options'] as List? ?? const []))
        PollOption(
          id: o['id'] as String,
          label: o['label'] as String,
          createdBy: o['created_by'] as String?,
          voters: votes[o['id']] ?? const [],
        ),
    ],
  );
}

/// Newest first, with options (oldest first) and every vote.
Future<List<Poll>> loadPolls(SupabaseClient db, String mess) async {
  final rows = await db
      .from('polls')
      .select(
        'id, question, allow_multiple, allow_member_options, closes_at, created_by, created_at, '
        'poll_options(id, label, created_by, created_at), poll_votes(option_id, user_id)',
      )
      .eq('mess_id', mess)
      .order('created_at', ascending: false)
      .order('created_at', referencedTable: 'poll_options', ascending: true)
      .limit(40);
  return [for (final r in rows) _poll(r)];
}

/// Tap on an option: single choice moves my vote there (tap again to take it back),
/// multiple choice toggles that one option.
Future<void> togglePollVote(SupabaseClient db, Poll p, String option, String me) async {
  if (p.myChoices(me).contains(option)) {
    await db.from('poll_votes').delete().eq('option_id', option).eq('user_id', me);
  } else {
    // for single choice the database drops my earlier vote
    await db.from('poll_votes').insert({'poll_id': p.id, 'option_id': option, 'user_id': me});
  }
}

Future<void> addPollOption(SupabaseClient db, String poll, String label, String me) =>
    db.from('poll_options').insert({'poll_id': poll, 'label': label.trim(), 'created_by': me});

Future<void> closePoll(SupabaseClient db, String poll) => db.rpc('close_poll', params: {'p_poll': poll});

Future<void> deletePoll(SupabaseClient db, String poll) => db.from('polls').delete().eq('id', poll);

Future<void> createPoll(
  SupabaseClient db, {
  required String mess,
  required String question,
  required List<String> options,
  required bool multiple,
  required bool memberOptions,
  DateTime? closesAt,
}) => db.rpc(
  'create_poll',
  params: {
    'p_mess': mess,
    'p_question': question.trim(),
    'p_options': [for (final o in options) o.trim()],
    'p_multiple': multiple,
    'p_member_options': memberOptions,
    'p_closes_at': closesAt?.toUtc().toIso8601String(),
  },
);

const _weekdays = ['সোমবার', 'মঙ্গলবার', 'বুধবার', 'বৃহস্পতিবার', 'শুক্রবার', 'শনিবার', 'রবিবার'];

/// 22:00 -> "রাত ১০টা", 13:30 -> "দুপুর ১:৩০"
String bnClock(DateTime t) {
  final part = switch (t.hour) {
    < 4 => 'রাত',
    < 6 => 'ভোর',
    < 12 => 'সকাল',
    < 15 => 'দুপুর',
    < 18 => 'বিকেল',
    < 20 => 'সন্ধ্যা',
    _ => 'রাত',
  };
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return t.minute == 0
      ? '$part ${bnDigits(h)}টা'
      : '$part ${bnDigits(h)}:${bnDigits(t.minute.toString().padLeft(2, '0'))}';
}

/// "আজ" / "কাল" / "শুক্রবার" (this week) / "১৫ ডিসেম্বর"
String bnDayWord(DateTime d, DateTime now) {
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  if (diff == 0) return 'আজ';
  if (diff == 1) return 'কাল';
  if (diff == -1) return 'গতকাল';
  if (diff > 1 && diff < 7) return _weekdays[d.weekday - 1];
  return bnDayMonth(d);
}

/// "চলছে" / "চলছে · কাল রাত ১০টায় শেষ" / "শেষ হয়েছে · ২৯ নভেম্বর"
String pollStatus(Poll p, DateTime now) {
  if (p.closedAt(now)) return 'শেষ হয়েছে · ${bnDayWord(p.closesAt!, now)}';
  if (p.closesAt == null) return 'চলছে';
  final c = bnClock(p.closesAt!);
  return 'চলছে · ${bnDayWord(p.closesAt!, now)} ${c.endsWith('টা') ? '$cয়' : '$c-এ'} শেষ';
}

/// "জয়ী: খিচুড়ি (৪ ভোট)" / "সমান: রুটি ও খিচুড়ি (২ ভোট করে)" / "কেউ ভোট দেয়নি"
String pollResult(Poll p) {
  final top = p.leaders;
  if (top.isEmpty) return 'কেউ ভোট দেয়নি';
  final n = bnDigits(p.topVotes);
  if (top.length == 1) return 'জয়ী: ${top.first.label} ($n ভোট)';
  return 'সমান: ${top.map((o) => o.label).join(' ও ')} ($n ভোট করে)';
}
