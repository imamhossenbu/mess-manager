import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data_words.dart' show isBazarDutyName;
import '../deposit/deposit_data.dart' show Ledger;
import '../deposit/deposit_screen.dart' show ledgerName;
import '../session/session_controller.dart';
import '../shared/shared_data.dart' show sharedTitleOf;

/// Bangladesh calendar day (the DB uses Asia/Dhaka too).
DateTime todayBd() {
  final n = DateTime.now().toUtc().add(const Duration(hours: 6));
  return DateTime(n.year, n.month, n.day);
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// weekly_menu.day: 0 = শনিবার ... 6 = শুক্রবার
int menuDay(DateTime d) => (d.weekday + 1) % 7;

class MealCounts {
  const MealCounts({this.breakfast = 0, this.lunch = 0, this.dinner = 0, this.guest = 0});
  final num breakfast, lunch, dinner, guest;
  num get total => breakfast + lunch + dinner + guest;

  MealCounts operator +(Map row) => MealCounts(
        breakfast: breakfast + ((row['breakfast'] as num?) ?? 0),
        lunch: lunch + ((row['lunch'] as num?) ?? 0),
        dinner: dinner + ((row['dinner'] as num?) ?? 0),
        guest: guest + ((row['guest'] as num?) ?? 0),
      );
}

class DutySlot {
  const DutySlot({required this.date, required this.userId, String? name, required this.duty, this.done = false})
      // ignore: prefer_initializing_formals
      : _name = name;
  final DateTime date;
  final bool done;
  final String userId;
  final String? _name;
  final String duty;

  /// Falls back to "Someone" in the current language when the profile has no name.
  String get name => _name ?? 'home.someone'.tr();

  /// Duty type names are written in the DB (Bangla by default), so match both words.
  bool get isBazar => isBazarDutyName(duty);
}

class ActivityItem {
  const ActivityItem(this._text, this.amount);
  final String Function() _text;
  final num? amount;

  /// Built when read, so it follows a language switch.
  String get text => _text();
}

class NoticeItem {
  const NoticeItem({required this.title, required this.author, required this.at, required this.urgent});
  final String title;
  final String author;
  final DateTime at;
  final bool urgent;
}

class HomeData {
  HomeData({
    required this.today,
    required this.period,
    required this.totals,
    required this.balances,
    required this.myId,
    required this.messMeals,
    required this.myMeals,
    required this.duties,
    required this.menu,
    required this.notice,
    required this.activity,
    required this.hasUnread,
  });

  final DateTime today;
  final DateTime period;
  final Map<String, dynamic> totals;
  final List<Map<String, dynamic>> balances;
  final String myId;
  final MealCounts messMeals;
  final MealCounts myMeals;
  final List<DutySlot> duties; // today .. +14 days, by date
  final Map<String, List<String>>? menu; // breakfast/lunch/dinner -> items, null = menu off
  final NoticeItem? notice;
  final List<ActivityItem> activity;
  final bool hasUnread;

  Map<String, dynamic>? get mine => balances.where((b) => b['user_id'] == myId).firstOrNull;
  num t(String k) => (totals[k] as num?) ?? 0;
  num m(String k) => (mine?[k] as num?) ?? 0;
  int get activeMembers => balances.where((b) => b['is_active'] == true).length;

  /// Everyone on duty today, the signed-in member first.
  List<DutySlot> get todayDuties => [
        ...duties.where((x) => x.date == today && x.userId == myId),
        ...duties.where((x) => x.date == today && x.userId != myId),
      ];

  DutySlot? bazarOn(DateTime d) => duties.where((x) => x.isBazar && x.date == d).firstOrNull;
  DutySlot? get myNextDuty => duties.where((x) => !x.isBazar && x.userId == myId).firstOrNull;
  DutySlot? get myNextBazar => duties.where((x) => x.isBazar && x.userId == myId).firstOrNull;
}

/// Optional sections must never take the whole home screen down.
Future<T?> _try<T>(Future<T> f) async {
  try {
    return await f;
  } catch (_) {
    return null;
  }
}

final homeDataProvider = FutureProvider.autoDispose<HomeData>((ref) async {
  final s = ref.watch(sessionProvider);
  final db = s.client;
  final mess = s.membership!.messId;
  final me = s.user!.id;
  final isManager = s.membership!.isManager;
  final today = todayBd();
  final todayIso = isoDate(today);

  final monthId = await db.rpc('get_or_create_month', params: {'p_mess': mess}) as String;

  final results = await Future.wait<dynamic>([
    db.rpc('month_totals', params: {'p_month': monthId}),
    db.rpc('member_balances', params: {'p_month': monthId}),
    _try(db.from('meals').select('user_id, breakfast, lunch, dinner, guest').eq('mess_id', mess).eq('date', todayIso)),
    _try(db
        .from('duty_roster')
        .select('date, user_id, done_at, duty_types(name), profiles!duty_roster_user_id_fkey(full_name)')
        .eq('mess_id', mess)
        .gte('date', todayIso)
        .lte('date', isoDate(today.add(const Duration(days: 14))))
        .order('date', ascending: true)),
    _try(db.from('messes').select('menu_enabled').eq('id', mess).single()),
    _try(db.from('weekly_menu').select('week_start, meal_time, items').eq('mess_id', mess).eq('day', menuDay(today))),
    _try(db
        .from('notices')
        .select('title, category, created_at, profiles!notices_author_id_fkey(full_name)')
        .eq('mess_id', mess)
        .or('expires_at.is.null,expires_at.gt.${DateTime.now().toUtc().toIso8601String()}')
        .order('pinned', ascending: false)
        .order('created_at', ascending: false)
        .limit(1)),
    isManager
        ? _try(db
            .from('activity_log')
            .select('table_name, action, new_data, old_data, actor_id')
            .eq('mess_id', mess)
            .inFilter('table_name', ['bazar_entries', 'deposits', 'shared_expenses', 'mess_members', 'notices'])
            .order('created_at', ascending: false)
            .limit(3))
        : Future.value(null),
    _try(db.from('notifications').select('id').eq('user_id', me).isFilter('read_at', null).limit(1)),
  ]);

  final totals = Map<String, dynamic>.from((results[0] as List).first as Map);
  final balances = (results[1] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final names = <String, String?>{for (final b in balances) b['user_id'] as String: b['full_name'] as String?};

  var messMeals = const MealCounts(), myMeals = const MealCounts();
  for (final r in (results[2] as List?) ?? const []) {
    messMeals = messMeals + (r as Map);
    if (r['user_id'] == me) myMeals = myMeals + r;
  }

  final duties = [
    for (final r in (results[3] as List?) ?? const [])
      DutySlot(
        date: DateTime.parse(r['date'] as String),
        userId: r['user_id'] as String,
        name: (r['profiles']?['full_name'] as String?) ?? names[r['user_id']],
        duty: (r['duty_types']?['name'] as String?) ?? '',
        done: r['done_at'] != null,
      ),
  ];

  Map<String, List<String>>? menu;
  if ((results[4] as Map?)?['menu_enabled'] == true) {
    final rows = ((results[5] as List?) ?? const []).cast<Map>();
    // a menu set for this specific week wins over the repeating (week_start = null) one
    final week = isoDate(today.subtract(Duration(days: menuDay(today))));
    final specific = rows.where((r) => r['week_start'] == week).toList();
    final chosen = specific.isNotEmpty ? specific : rows.where((r) => r['week_start'] == null).toList();
    if (chosen.isNotEmpty) {
      menu = {for (final r in chosen) r['meal_time'] as String: List<String>.from(r['items'] as List)};
    }
  }

  NoticeItem? notice;
  final n = ((results[6] as List?) ?? const []).cast<Map>().firstOrNull;
  if (n != null) {
    notice = NoticeItem(
      title: n['title'] as String,
      author: (n['profiles']?['full_name'] as String?) ?? '',
      at: DateTime.parse(n['created_at'] as String).toLocal(),
      urgent: n['category'] == 'urgent',
    );
  }

  final activity = [
    for (final r in ((results[7] as List?) ?? const []).cast<Map>()) _describe(r, names),
  ];

  return HomeData(
    today: today,
    period: DateTime.parse(totals['period'] as String),
    totals: totals,
    balances: balances,
    myId: me,
    messMeals: messMeals,
    myMeals: myMeals,
    duties: duties,
    menu: menu,
    notice: notice,
    activity: activity,
    hasUnread: ((results[8] as List?) ?? const []).isNotEmpty,
  );
});

ActivityItem _describe(Map r, Map<String, String?> names) {
  final action = r['action'] as String;
  final row = Map<String, dynamic>.from((r['new_data'] ?? r['old_data'] ?? const {}) as Map);
  String who(String key) => names[row[key]] ?? 'home.someone'.tr();
  final amount = row['amount'] as num?;
  String edited() => action == 'update'
      ? 'home.act.edited'.tr()
      : action == 'delete'
          ? 'home.act.deleted'.tr()
          : '';
  switch (r['table_name']) {
    case 'bazar_entries':
      return ActivityItem(
          () => 'home.act.bazar'.tr(namedArgs: {'name': who('shopper_id'), 'edit': edited()}), amount);
    case 'deposits':
      return ActivityItem(
          () => 'home.act.deposit'.tr(namedArgs: {
                'name': who('user_id'),
                'ledger': ledgerName(row['ledger'] == 'shared' ? Ledger.shared : Ledger.meal),
                'edit': edited(),
              }),
          amount);
    case 'shared_expenses':
      return ActivityItem(
          () => 'home.act.shared'.tr(namedArgs: {
                'title': (row['title'] as String?) == null
                    ? 'home.act.sharedTitle'.tr()
                    : sharedTitleOf(row['title'] as String, row['category'] as String?),
                'edit': edited(),
              }),
          amount);
    case 'mess_members':
      if (action == 'insert') return ActivityItem(() => 'home.act.joined'.tr(namedArgs: {'name': who('user_id')}), null);
      if (row['left_at'] != null) return ActivityItem(() => 'home.act.left'.tr(namedArgs: {'name': who('user_id')}), null);
      return ActivityItem(() => 'home.act.memberChanged'.tr(namedArgs: {'name': who('user_id')}), null);
    case 'notices':
      return ActivityItem(
          () => 'home.act.notice'.tr(namedArgs: {'title': (row['title'] as String?) ?? '', 'edit': edited()}), null);
  }
  return ActivityItem(() => 'home.act.changed'.tr(), null);
}
