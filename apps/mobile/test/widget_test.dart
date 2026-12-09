import 'dart:io' show SocketException;
import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException;
import 'package:mess_manager/core/errors.dart';
import 'package:mess_manager/widgets/common.dart' show validateEmail;
import 'package:mess_manager/core/language.dart';
import 'support/lang.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mess_manager/widgets/report_sheet.dart';
import 'package:mess_manager/core/theme.dart';
import 'package:mess_manager/core/theme_mode.dart';
import 'package:mess_manager/features/entry/entry_data.dart';
import 'package:mess_manager/features/entry/entry_detail_screen.dart' show EntryDetailScreen, CommentCard;
import 'package:mess_manager/features/support/support_screens.dart' show AdminChatScreen, SupportScreen, TicketScreen;
import 'package:mess_manager/core/fmt.dart';
import 'package:mess_manager/core/data_words.dart' show dutyNameText, isBazarDutyName;
import 'package:mess_manager/features/gate/gate_screens.dart' show maintenanceTimeLabel, blockedMessage;
import 'package:mess_manager/features/activity/activity_data.dart';
import 'package:mess_manager/features/balance/balance_data.dart';
import 'package:mess_manager/features/balance/my_balance_screen.dart' show balanceTone, shareBasis;
import 'package:mess_manager/features/bazar/add_bazar_screen.dart' show bnFullDate;
import 'package:mess_manager/features/bazar/bazar_data.dart';
import 'package:mess_manager/features/chat/chat_data.dart';
import 'package:mess_manager/features/chat/chat_bubble.dart' show splitMessageText, voiceLength;
import 'package:mess_manager/features/chat/chat_screen.dart' show messInitials, chatListItems, ChatDayItem, ChatUnreadItem;
import 'package:mess_manager/features/deposit/deposit_data.dart';
import 'package:mess_manager/features/deposit/deposit_screen.dart' show depositMeta, depositNoteText;
import 'package:mess_manager/features/duty/duty_data.dart' show DutyType, stepLabel, turnLabel;
import 'package:mess_manager/features/duty/duty_screen.dart' show dutyDayLabel, dutyWhen;
import 'package:mess_manager/features/meals/meal_data.dart';
import 'package:mess_manager/features/members/members_data.dart';
import 'package:mess_manager/features/members/members_screen.dart' show memberSub;
import 'package:mess_manager/features/notices/notice_create_screen.dart' show showUntil;
import 'package:mess_manager/features/notices/notices_data.dart';
import 'package:mess_manager/features/notifications/notifications_data.dart';
import 'package:mess_manager/features/notifications/notifications_screen.dart' show notificationTab, notificationPage;
import 'package:mess_manager/features/deposit/deposit_screen.dart' show DepositScreen;
import 'package:mess_manager/features/duty/duty_screen.dart' show DutyScreen;
import 'package:mess_manager/features/notices/notices_screen.dart' show NoticesScreen;
import 'package:mess_manager/features/shared/shared_screen.dart' show SharedScreen;
import 'package:mess_manager/features/menu/menu_data.dart';
import 'package:mess_manager/features/menu/menu_edit_screen.dart' show splitMenuItems;
import 'package:mess_manager/features/mess/home_data.dart';
import 'package:mess_manager/features/mess/home_screen.dart' show ledgerTone;
import 'package:mess_manager/features/polls/poll_create_sheet.dart' show pollEndChoices;
import 'package:mess_manager/features/polls/polls_data.dart';
import 'package:mess_manager/features/session/session_controller.dart';
import 'package:mess_manager/features/settings/settings_data.dart' show normalizePhone;
import 'package:mess_manager/features/settings/account_screens.dart' show deleteConfirmWord, deleteWordMatches;
import 'package:mess_manager/features/settings/settings_screen.dart' show initialOfName;
import 'package:mess_manager/features/shared/shared_data.dart';
import 'package:mess_manager/features/shared/shared_screen.dart' show splitSummary;
import 'package:mess_manager/features/summary/month_summary_screen.dart' show tableMoney;
import 'package:mess_manager/features/summary/summary_export.dart' show ReportData, reportSections, reportShareText;
import 'package:mess_manager/features/summary/summary_data.dart';
import 'package:mess_manager/router.dart';

void main() {
  setUpAll(() => useLanguage(AppLanguage.bn));

  group('bn formatting', () {
    test('digits', () => expect(bnDigits('2026-12'), '২০২৬-১২'));
    test('lakh grouping', () => expect(bnNumber(125000), '১,২৫,০০০'));
    test('money signs', () {
      expect(bnMoney(12450), '৳১২,৪৫০');
      expect(bnMoney(-850), '−৳৮৫০');
      expect(bnMoney(120, withPlus: true), '+৳১২০');
      expect(bnMoney(46.46), '৳৪৬.৪৬');
    });
    test('month', () => expect(bnMonthYear(DateTime(2026, 12)), 'ডিসেম্বর ২০২৬'));
  });

  group('version compare', () {
    test('numeric, not string', () => expect(compareVersions('1.4.2', '1.10.0'), lessThan(0)));
    test('equal with build suffix', () => expect(compareVersions('1.0.0+3', '1.0.0'), 0));
    test('newer', () => expect(compareVersions('2.0.0', '1.9.9'), greaterThan(0)));
  });

  group('router redirect', () {
    String? r(
      String loc, {
      GateStatus gate = GateStatus.ok,
      bool signedIn = true,
      bool loaded = true,
      bool error = false,
      bool hasMess = true,
      bool blocked = false,
    }) => redirectFor(
      location: loc,
      gate: gate,
      signedIn: signedIn,
      membershipLoaded: loaded,
      membershipError: error,
      hasMess: hasMess,
      messBlocked: blocked,
    );

    test('loading config -> splash', () => expect(r('/login', gate: GateStatus.loading), '/splash'));
    test('maintenance wins', () => expect(r('/home', gate: GateStatus.maintenance), '/maintenance'));
    test('force update', () => expect(r('/home', gate: GateStatus.forceUpdate), '/update'));
    test('signed out stays on auth pages', () {
      expect(r('/signup', signedIn: false), isNull);
      expect(r('/home', signedIn: false), '/login');
      expect(r('/maintenance', signedIn: false), '/login');
    });
    test('signed in without mess -> setup', () => expect(r('/verify', hasMess: false), '/setup'));
    test('signed in with mess leaves auth pages', () {
      expect(r('/login'), '/home');
      expect(r('/setup'), '/home');
      expect(r('/home'), isNull);
    });
    test('membership error -> splash with retry', () => expect(r('/home', error: true), '/splash'));
    test('blocked mess -> blocked screen, and back home once unblocked', () {
      expect(r('/home', blocked: true), '/blocked');
      expect(r('/blocked', blocked: true), isNull);
      expect(r('/blocked'), '/home');
      expect(r('/home', blocked: true, signedIn: false), '/login');
    });
  });

  group('home helpers', () {
    test('day month', () => expect(bnDayMonth(DateTime(2026, 12, 7)), '৭ ডিসেম্বর'));
    test('relative day', () {
      final today = DateTime(2026, 12, 7);
      expect(bnRelativeDay(DateTime(2026, 12, 7), today), 'আজ');
      expect(bnRelativeDay(DateTime(2026, 12, 8), today), 'কাল');
      expect(bnRelativeDay(DateTime(2026, 12, 10), today), '১০ ডিসেম্বর');
    });
    test('menu day: 0 = শনিবার', () {
      expect(menuDay(DateTime(2026, 12, 5)), 0); // Saturday
      expect(menuDay(DateTime(2026, 12, 6)), 1); // Sunday
      expect(menuDay(DateTime(2026, 12, 11)), 6); // Friday
    });
    test('meal counts add up', () {
      final c = const MealCounts() + {'breakfast': 1, 'lunch': 1, 'dinner': 0.5, 'guest': 2};
      expect(c.total, 4.5);
    });
  });

  group('meals', () {
    test('tap raises by 0.5 and stops at the cap; − lowers to 0', () {
      var v = 0 as num;
      final seen = <num>[];
      for (var i = 0; i < 5; i++) {
        v = raiseMeal(v);
        seen.add(v);
      }
      expect(seen, [0.5, 1, 1.5, 2, 2]);
      expect(raiseMeal(2, guest: true), 2.5);
      expect(raiseMeal(10, guest: true), 10);
      expect([lowerMeal(2), lowerMeal(0.5), lowerMeal(0)], [1.5, 0, 0]);
    });
    test('live rate', () {
      expect(liveRate(6000, 83), closeTo(72.289, 0.001));
      expect(liveRate(500, 0), 0);
    });
    test('month totals per day and person', () {
      const m = MonthMeals(
        byUserDay: {
          'a': {
            1: [1, 1, 1, 0],
            2: [0, 1, 0, 0],
          },
          'b': {
            1: [0, 1, 1, 1],
          },
        },
        meals: 7,
        bazar: 700,
      );
      expect(m.dayTotal(1, null), 6);
      expect(m.dayTotal(1, 'b'), 3);
      expect(m.total('a'), 4);
      expect(m.total(null), 7);
      expect(m.hasDay(2, 'b'), isFalse);
      expect(m.rate, 100);
    });
    test('first name and initial', () {
      expect(firstName('সাকিব  হোসেন'), 'সাকিব');
      expect(initialOf('রাকিব'), 'রা');
    });
  });

  group('bazar', () {
    test('parse amount: ascii, bangla, commas, invalid', () {
      expect(parseAmount('1250'), 1250);
      expect(parseAmount('১,২৫০.৫'), 1250.5);
      expect(parseAmount('99.999'), 100);
      expect(parseAmount(''), isNull);
      expect(parseAmount('0'), isNull);
      expect(parseAmount('abc'), isNull);
    });
    test('rate preview, add and edit', () {
      final add = ratePreview(monthBazar: 6000, monthMeals: 100, amount: 1000);
      expect(add.before, 60);
      expect(add.after, 70);
      final edit = ratePreview(monthBazar: 6000, monthMeals: 100, amount: 500, oldAmount: 1000);
      expect(edit.after, 55);
      expect(ratePreview(monthBazar: 0, monthMeals: 0, amount: 500).meals, 0);
    });
    test('month total and distinct days', () {
      final list = [
        BazarEntry(id: '1', date: DateTime(2026, 12, 7), shopperId: 'a', amount: 850),
        BazarEntry(id: '2', date: DateTime(2026, 12, 7), shopperId: 'b', amount: 150),
        BazarEntry(id: '3', date: DateTime(2026, 12, 5), shopperId: 'a', amount: 1000),
      ];
      expect(bazarTotal(list), 2000);
      expect(bazarDays(list), 2);
    });
    test('rotation step', () {
      expect(const BazarDuty(id: 'x', rotation: [], frequency: 'daily', intervalDays: 1).step, 1);
      expect(const BazarDuty(id: 'x', rotation: [], frequency: 'weekly', intervalDays: 1).step, 7);
      expect(const BazarDuty(id: 'x', rotation: [], frequency: 'every_n_days', intervalDays: 3).step, 3);
    });
    test('full Bangla date', () => expect(bnFullDate(DateTime(2026, 12, 7)), '৭ ডিসেম্বর ২০২৬, সোমবার'));
  });

  group('deposit', () {
    Deposit dep(num amount, {String ledger = 'meal', String? method}) => Deposit.fromRow({
      'id': 'x',
      'user_id': 'u',
      'ledger': ledger,
      'amount': amount,
      'date': '2026-12-06',
      'method': method,
      'note': null,
    });
    test('row parsing and ledger', () {
      expect(dep(1, ledger: 'shared').ledger, Ledger.shared);
      expect(dep(1).ledger, Ledger.meal);
    });
    test('total', () => expect(depositTotal([dep(2000), dep(1500.5)]), 3500.5));
    test('method labels', () {
      expect(methodLabel('bkash'), 'bKash');
      expect(methodLabel(null), '');
    });
    test('meta line', () {
      expect(depositMeta(dep(1, method: 'bkash')), '৬ ডিসেম্বর · bKash');
      expect(depositMeta(dep(1)), '৬ ডিসেম্বর');
    });
  });

  group('system text in the chosen language', () {
    tearDown(() => useLanguage(AppLanguage.bn));

    AppNotification notif({String? titleEn, String? bodyEn}) => AppNotification.fromRow({
      'id': 'n',
      'type': 'bazar',
      'title': 'বাজার যোগ হয়েছে',
      'body': 'রহিম ৫০০ টাকা',
      'title_en': titleEn,
      'body_en': bodyEn,
      'data': {},
      'created_at': '2026-12-07T10:00:00Z',
      'read_at': null,
    });
    ChatMsg line({String type = 'system', String? senderId, bool deleted = false, String? bodyEn = 'Rahim joined'}) =>
        ChatMsg(
          id: 'c',
          senderId: senderId,
          type: type,
          body: 'রহিম যোগ দিয়েছেন',
          bodyEn: bodyEn,
          mediaPath: null,
          replyTo: null,
          mentionAll: false,
          deleted: deleted,
          at: DateTime(2026, 12, 7),
        );

    test('notification uses the English copy in en, Bangla in bn', () async {
      final n = notif(titleEn: 'Bazar added', bodyEn: 'Rahim 500 taka');
      expect(n.displayTitle, 'বাজার যোগ হয়েছে');
      expect(n.displayBody, 'রহিম ৫০০ টাকা');
      await useLanguage(AppLanguage.en);
      expect(n.displayTitle, 'Bazar added');
      expect(n.displayBody, 'Rahim 500 taka');
    });
    test('notification without English copy stays Bangla in en', () async {
      await useLanguage(AppLanguage.en);
      final n = notif();
      expect(n.displayTitle, 'বাজার যোগ হয়েছে');
      expect(n.displayBody, 'রহিম ৫০০ টাকা');
    });
    test('system chat line follows the language, with fallback', () async {
      expect(line().displayBody, 'রহিম যোগ দিয়েছেন');
      await useLanguage(AppLanguage.en);
      expect(line().displayBody, 'Rahim joined');
      expect(line(bodyEn: null).displayBody, 'রহিম যোগ দিয়েছেন');
      expect(line(deleted: true).displayBody, 'রহিম যোগ দিয়েছেন');
    });
    test('a person\'s own text always shows what they wrote', () async {
      await useLanguage(AppLanguage.en);
      expect(line(type: 'text', senderId: 'u').displayBody, 'রহিম যোগ দিয়েছেন');
    });
    test('deposit note', () async {
      Deposit d({String? bazarId, String? note}) => Deposit.fromRow({
        'id': 'x',
        'user_id': 'u',
        'ledger': 'meal',
        'amount': 1,
        'date': '2026-12-06',
        'note': note,
        'bazar_id': bazarId,
      });
      expect(depositNoteText(d(bazarId: 'b')), 'বাজারের টাকা দিয়েছেন');
      expect(depositNoteText(d(note: 'TX1')), 'TX1');
      expect(depositNoteText(d()), '');
      await useLanguage(AppLanguage.en);
      expect(depositNoteText(d(bazarId: 'b')), 'Paid for a bazar');
      expect(depositNoteText(d(note: 'TX1')), 'TX1');
      expect(depositMeta(d(bazarId: 'b')), '6 December · Paid for a bazar');
    });
  });

  group('shared', () {
    test('equal shares match the database rule', () {
      expect(equalShares(1000, ['a', 'b', 'c']), {'a': 333.34, 'b': 333.33, 'c': 333.33});
      expect(equalShares(100.01, ['a', 'b']), {'a': 50.01, 'b': 50.0});
      expect(equalShares(500, []), isEmpty);
    });
    test('shares sum is paisa exact', () => expect(sharesSum([0.1, 0.2, 1799.7]), 1800));
    test('split summary', () {
      SharedExpense e(bool custom) => SharedExpense.fromRow({
        'id': 'x',
        'date': '2026-12-01',
        'title': 'বিদ্যুৎ',
        'amount': 1800,
        'split': custom ? 'custom' : 'equal',
        'shared_expense_shares': [
          for (final u in ['a', 'b', 'c', 'd', 'e']) {'user_id': u, 'amount': 360},
        ],
      });
      expect(splitSummary(e(false)), '৫ জনে সমান ভাগ · ৳৩৬০ করে');
      expect(splitSummary(e(true)), 'Custom ভাগ · ৫ জন');
    });
    test('my share total', () {
      final e = SharedExpense.fromRow({
        'id': 'x',
        'date': '2026-12-01',
        'title': 't',
        'amount': 10,
        'split': 'equal',
        'shared_expense_shares': [
          {'user_id': 'me', 'amount': 4},
          {'user_id': 'o', 'amount': 6},
        ],
      });
      expect(myShareTotal([e, e], 'me'), 8);
    });
  });

  group('my balance', () {
    test('balance = deposit - cost, rounded to paisa', () {
      const b = MyBalance(mealCost: 2694.68, mealDeposit: 2000, sharedCost: 4350, sharedDeposit: 3500);
      expect(b.mealBalance, -694.68);
      expect(b.sharedBalance, -850);
      expect(const MyBalance(mealCost: 0.1 + 0.2, mealDeposit: 0.3).mealBalance, 0);
    });

    test('tone words follow the sign', () {
      expect(balanceTone(-695).caption, 'আপনাকে দিতে হবে');
      expect(balanceTone(120).caption, 'আপনি ফেরত পাবেন');
      expect(balanceTone(0).caption, 'হিসাব সমান');
    });

    test('share basis text', () {
      SharedExpense e(bool custom) => SharedExpense(
        id: 'x',
        date: DateTime(2026, 12, 1),
        title: 'ভাড়া',
        amount: 15000,
        custom: custom,
        shares: const {'a': 3000, 'b': 3000, 'c': 3000, 'd': 3000, 'e': 3000},
      );
      expect(shareBasis(e(false)), '৳১৫,০০০ ÷ ৫ জন');
      expect(shareBasis(e(true)), '৳১৫,০০০-এর Custom ভাগ');
    });

    test('tone words and share basis in English', () async {
      await useLanguage(AppLanguage.en);
      addTearDown(() => useLanguage(AppLanguage.bn));
      expect(balanceTone(-695).caption, 'you owe');
      expect(balanceTone(120).caption, 'you get back');
      expect(balanceTone(0).caption, 'you are all settled');
      SharedExpense e(bool custom) => SharedExpense(
        id: 'x',
        date: DateTime(2026, 12, 1),
        title: 'Rent',
        amount: 15000,
        custom: custom,
        shares: const {'a': 3000, 'b': 3000, 'c': 3000, 'd': 3000, 'e': 3000},
      );
      expect(shareBasis(e(false)), '৳15,000 ÷ 5 people');
      expect(shareBasis(e(true)), 'Custom split of ৳15,000');
    });

    test('home tone word', () async {
      expect(ledgerTone(10).word, 'পাবে');
      expect(ledgerTone(10, member: true).word, 'পাবেন');
      expect(ledgerTone(-10).word, 'দেবে');
      await useLanguage(AppLanguage.en);
      addTearDown(() => useLanguage(AppLanguage.bn));
      expect(ledgerTone(10).word, 'will get');
      expect(ledgerTone(10, member: true).word, 'you will get');
      expect(ledgerTone(-10).word, 'owes');
      expect(ledgerTone(-10, member: true).word, 'you owe');
      expect(ledgerTone(0).word, 'even');
    });
  });

  group('month summary', () {
    test('cash = money deposits - money spent, per khata; member-paid bazar is not cash', () {
      final s = MonthSummary(
        month: DateTime(2026, 12),
        mealDeposits: 3900, // 3000 cash + 900 bazar paid by a member
        bazarTotal: 1500,
        bazarFund: 600,
        sharedDeposits: 11333.33,
        sharedTotal: 11500,
      );
      expect(s.bazarMembers, 900);
      expect(s.cashDeposits(Ledger.meal), 3000);
      expect(s.cashSpent(Ledger.meal), 600);
      expect(s.cash(Ledger.meal), 2400);
      expect(s.cash(Ledger.shared), -166.67);
    });

    test('member line balance', () async {
      final m = MemberLine.fromRow({
        'user_id': 'u',
        'full_name': null,
        'is_active': false,
        'meal_deposit': 2000,
        'meal_cost': 2694.68,
        'shared_deposit': 3500,
        'shared_cost': 4350,
      });
      expect(m.displayName, 'সাবেক সদস্য');
      await useLanguage(AppLanguage.en);
      expect(m.displayName, 'Former member');
      await useLanguage(AppLanguage.bn);
      expect(m.balance(Ledger.meal), -694.68);
      expect(m.balance(Ledger.shared), -850);
    });

    test('table money rounds to whole taka', () {
      expect(tableMoney(2694.68), '২,৬৯৫');
      expect(tableMoney(-694.68, sign: true), '−৬৯৫');
      expect(tableMoney(120, sign: true), '+১২০');
      expect(tableMoney(0.3, sign: true), '০');
    });
  });

  group('members', () {
    test('fromRow cleans blanks and reads role', () {
      final m = MessMember.fromRow({
        'user_id': 'u1',
        'role': 'manager',
        'room': '  ',
        'joined_at': '2026-11-01T00:00:00Z',
        'left_at': null,
        'profiles': {'full_name': ' রাকিব ', 'phone': ''},
      });
      expect(m.name, 'রাকিব');
      expect(m.isManager, isTrue);
      expect(m.active, isTrue);
      expect(m.room, isNull);
      expect(m.phone, isNull);
    });

    test('sub line shows room, self and leaving date', () {
      final base = MessMember(userId: 'u', name: 'X', isManager: false, joinedAt: DateTime(2026, 10, 1), room: '2');
      expect(memberSub(base, me: true), 'রুম ২ · আপনি');
      final gone = MessMember(
        userId: 'u',
        name: 'X',
        isManager: false,
        joinedAt: DateTime(2026, 10, 1),
        leftAt: DateTime(2026, 11, 3),
      );
      expect(memberSub(gone, me: false), 'রুম নেই · ৩ নভেম্বর ছেড়েছে');
    });

    test('sub line in English', () async {
      addTearDown(() => useLanguage(AppLanguage.bn));
      await useLanguage(AppLanguage.en);
      final base = MessMember(userId: 'u', name: 'X', isManager: false, joinedAt: DateTime(2026, 10, 1), room: '2');
      expect(memberSub(base, me: true), 'Room 2 · You');
      final gone = MessMember(
        userId: 'u',
        name: 'X',
        isManager: false,
        joinedAt: DateTime(2026, 10, 1),
        leftAt: DateTime(2026, 11, 3),
      );
      expect(memberSub(gone, me: false), 'No room · Left 3 November');
    });
  });

  group('notices', () {
    test('kind maps from the DB value', () {
      expect(NoticeKind.of('urgent'), NoticeKind.urgent);
      expect(NoticeKind.of('bogus'), NoticeKind.general);
      expect(NoticeKind.money.label, 'টাকা-পয়সা');
    });

    test('expiry is the start of the day after, Dhaka time', () {
      expect(expiryFor(DateTime(2026, 12, 31)), '2027-01-01T00:00:00+06:00');
      final n = Notice(
        id: 'n',
        kind: NoticeKind.general,
        title: 't',
        createdAt: DateTime(2026, 12, 1),
        pinned: false,
        push: true,
        seenBy: const {},
        comments: 0,
        expiresAt: DateTime.parse('2026-12-12T00:00:00+06:00'),
      );
      expect(n.lastDay, DateTime(2026, 12, 11));
      expect(n.expiredAt(DateTime.parse('2026-12-11T17:59:00Z')), isFalse);
      expect(n.expiredAt(DateTime.parse('2026-12-11T18:00:00Z')), isTrue);
    });

    test('show-until wording', () {
      final today = DateTime(2026, 12, 7); // সোমবার
      expect(showUntil(null, today), 'সবসময় দেখাবে');
      expect(showUntil(today, today), 'আজ পর্যন্ত');
      expect(showUntil(DateTime(2026, 12, 8), today), 'কাল পর্যন্ত');
      expect(showUntil(DateTime(2026, 12, 11), today), 'শুক্রবার পর্যন্ত');
      expect(showUntil(DateTime(2026, 12, 20), today), '২০ ডিসেম্বর পর্যন্ত');
    });

    test('show-until wording in English', () async {
      await useLanguage(AppLanguage.en);
      addTearDown(() => useLanguage(AppLanguage.bn));
      final today = DateTime(2026, 12, 7);
      expect(showUntil(null, today), 'Always shown');
      expect(showUntil(today, today), 'Until today');
      expect(showUntil(DateTime(2026, 12, 8), today), 'Until tomorrow');
      expect(showUntil(DateTime(2026, 12, 11), today), 'Until Friday');
      expect(showUntil(DateTime(2026, 12, 20), today), 'Until 20 December');
    });

    test('when line', () {
      final today = DateTime(2026, 12, 7);
      expect(noticeWhen(DateTime(2026, 12, 7, 21, 5), today), 'আজ, ৯:০৫');
      expect(noticeWhen(DateTime(2026, 12, 6, 0, 30), today), 'গতকাল, ১২:৩০');
      expect(noticeWhen(DateTime(2026, 12, 1, 9), today), '১ ডিসেম্বর');
      expect(noticeWhen(DateTime(2025, 12, 1, 9), today), '১ ডিসেম্বর ২০২৫');
    });
  });

  group('duty', () {
    final today = DateTime(2026, 12, 7); // সোমবার

    test('day headers', () {
      expect(dutyDayLabel(today, today), 'আজ · সোমবার ৭');
      expect(dutyDayLabel(DateTime(2026, 12, 8), today), 'কাল · মঙ্গলবার ৮');
      expect(dutyDayLabel(DateTime(2026, 12, 9), today), 'বুধবার ৯');
    });

    test('one-line when', () {
      expect(dutyWhen(today, today), 'আজ, সোমবার, ৭ ডিসেম্বর');
      expect(dutyWhen(DateTime(2026, 12, 11), today), 'শুক্রবার, ১১ ডিসেম্বর');
    });

    test('step labels', () {
      expect(stepLabel(1), 'প্রতিদিন');
      expect(stepLabel(2), 'একদিন পর পর');
      expect(stepLabel(7), 'সপ্তাহে ১ দিন');
      expect(stepLabel(3), '৩ দিন পর পর');
      expect(turnLabel(7, 1), '১ সপ্তাহ');
      expect(turnLabel(3, 1), '৩ দিন');
      expect(turnLabel(2, 7), '২ বার');
    });

    test('labels in English', () async {
      await useLanguage(AppLanguage.en);
      addTearDown(() => useLanguage(AppLanguage.bn));
      expect(dutyDayLabel(today, today), 'Today · Monday 7');
      expect(dutyDayLabel(DateTime(2026, 12, 8), today), 'Tomorrow · Tuesday 8');
      expect(dutyDayLabel(DateTime(2026, 12, 9), today), 'Wednesday 9');
      expect(dutyWhen(today, today), 'Today, Monday, 7 December');
      expect(stepLabel(1), 'Every day');
      expect(stepLabel(2), 'Every other day');
      expect(stepLabel(7), 'Once a week');
      expect(stepLabel(3), 'Every 3 days');
      expect(turnLabel(7, 1), '1 week');
      expect(turnLabel(3, 1), '3 days');
      expect(turnLabel(2, 7), '2 times');
      expect('duty.done'.tr(), 'Done');
      expect('duty.title'.tr(), 'Duty Roster');
    });

    test('bazar duty is matched by name in both forms', () {
      expect(isBazarDutyName('বাজার'), isTrue);
      expect(isBazarDutyName('সকালের বাজার'), isTrue);
      expect(isBazarDutyName('Bazar'), isTrue);
      expect(isBazarDutyName('রান্না'), isFalse);
      expect(const DutyType(id: 'x', name: 'বাজার', step: 1, rotation: [], colorIndex: 0).isBazar, isTrue);
      expect(DutySlot(date: today, userId: 'u', duty: 'Bazar').isBazar, isTrue);
      expect(DutySlot(date: today, userId: 'u', duty: 'বাজার').isBazar, isTrue);
      expect(DutySlot(date: today, userId: 'u', duty: 'রান্না').isBazar, isFalse);
    });
  });

  group('bazar duty name', () {
    test('the app-created bazar name follows the language; typed names stay', () async {
      addTearDown(() => useLanguage(AppLanguage.bn));
      expect(dutyNameText('বাজার'), 'বাজার');
      expect(dutyNameText('রান্না'), 'রান্না');
      await useLanguage(AppLanguage.en);
      expect(dutyNameText('বাজার'), 'Bazar');
      expect(dutyNameText('রান্না'), 'রান্না');
      expect(dutyNameText('Cleaning'), 'Cleaning');
      expect(dutyNameText('সকালের বাজার'), 'সকালের বাজার');
      const t = DutyType(id: 'i', name: 'বাজার', step: 1, rotation: [], colorIndex: 0);
      expect(t.displayName, 'Bazar');
    });
  });

  group('member names resolved at display', () {
    test('an empty profile name shows the current language word', () async {
      addTearDown(() => useLanguage(AppLanguage.bn));
      const m = MemberLite(userId: 'u', name: '', active: true, isManager: false);
      const named = MemberLite(userId: 'u', name: 'Rahim', active: true, isManager: false);
      expect(m.name, 'নাম নেই');
      await useLanguage(AppLanguage.en);
      expect(m.name, 'No name');
      expect(named.name, 'Rahim');
    });
  });

  group('shared title prefill', () {
    test('a default title starts empty in the edit form, a typed one is kept', () async {
      addTearDown(() => useLanguage(AppLanguage.bn));
      await useLanguage(AppLanguage.en);
      expect(sharedTitleForEdit('ভাড়া', 'ভাড়া'), '');
      expect(sharedTitleForEdit('Shared খরচ', null), '');
      expect(sharedTitleForEdit('Dec bill', 'ভাড়া'), 'Dec bill');
    });
  });

  group('polls', () {
    final now = DateTime(2026, 12, 7, 15, 0); // Monday
    Poll poll({DateTime? closes, List<List<String>> votes = const [[], []]}) => Poll(
      id: 'p',
      question: 'q',
      multiple: false,
      memberOptions: true,
      createdAt: now,
      closesAt: closes,
      options: [
        for (final (i, v) in votes.indexed) PollOption(id: 'o$i', label: ['রুটি', 'খিচুড়ি', 'পরোটা'][i], voters: v),
      ],
    );

    test('clock words', () {
      expect(bnClock(DateTime(2026, 1, 1, 22)), 'রাত ১০টা');
      expect(bnClock(DateTime(2026, 1, 1, 13, 30)), 'দুপুর ১:৩০');
      expect(bnClock(DateTime(2026, 1, 1, 7, 5)), 'সকাল ৭:০৫');
    });

    test('status line', () {
      expect(pollStatus(poll(), now), 'চলছে');
      expect(pollStatus(poll(closes: DateTime(2026, 12, 8, 22)), now), 'চলছে · কাল রাত ১০টায় শেষ');
      expect(pollStatus(poll(closes: DateTime(2026, 12, 11, 13, 30)), now), 'চলছে · শুক্রবার দুপুর ১:৩০-এ শেষ');
      expect(pollStatus(poll(closes: DateTime(2026, 11, 29, 22)), now), 'শেষ হয়েছে · ২৯ নভেম্বর');
    });

    test('status line in English: relative day is lower case mid-sentence', () async {
      addTearDown(() => useLanguage(AppLanguage.bn));
      await useLanguage(AppLanguage.en);
      expect(pollStatus(poll(closes: DateTime(2026, 12, 8, 22)), now), 'Open · ends tomorrow 10 PM');
      expect(pollStatus(poll(closes: DateTime(2026, 12, 11, 13, 30)), now), 'Open · ends Friday 1:30 PM');
    });

    test('result line', () {
      expect(pollResult(poll()), 'কেউ ভোট দেয়নি');
      expect(
        pollResult(
          poll(
            votes: [
              ['a'],
              ['b', 'c', 'd'],
            ],
          ),
        ),
        'জয়ী: খিচুড়ি (৩ ভোট)',
      );
      expect(
        pollResult(
          poll(
            votes: [
              ['a', 'b'],
              ['c', 'd'],
              ['e'],
            ],
          ),
        ),
        'সমান: রুটি ও খিচুড়ি (২ ভোট করে)',
      );
      expect(
        poll(
          votes: [
            ['a', 'b'],
            ['a'],
          ],
        ).voters.length,
        2,
      );
    });

    test('ending choices drop tonight once it is late', () {
      expect(pollEndChoices(now).map((c) => c.$1), contains('আজ রাত ১০টা'));
      expect(pollEndChoices(DateTime(2026, 12, 7, 21, 45)).map((c) => c.$1), isNot(contains('আজ রাত ১০টা')));
    });

    test('ending choices in English', () async {
      await useLanguage(AppLanguage.en);
      addTearDown(() => useLanguage(AppLanguage.bn));
      expect(pollEndChoices(now).map((c) => c.$1), [
        'Until I end it',
        'Tonight 10 PM',
        'Tomorrow 10 PM',
        'In 3 days',
      ]);
    });
  });

  group('weekly menu', () {
    test('week starts on Saturday', () {
      expect(menuWeekStart(DateTime(2026, 12, 7, 15)), DateTime(2026, 12, 5)); // Monday
      expect(menuWeekStart(DateTime(2026, 12, 5)), DateTime(2026, 12, 5)); // Saturday itself
      expect(menuWeekStart(DateTime(2026, 12, 11)), DateTime(2026, 12, 5)); // Friday
    });

    test('week label', () {
      expect(menuWeekLabel(DateTime(2026, 12, 5)), '৫ – ১১ ডিসেম্বর');
      expect(menuWeekLabel(DateTime(2026, 11, 28)), '২৮ নভেম্বর – ৪ ডিসেম্বর');
    });

    test('comma separated items', () {
      expect(splitMenuItems(' ডাল, ভাত ,, ডিম '), ['ডাল', 'ভাত', 'ডিম']);
      expect(splitMenuItems('  '), isEmpty);
    });

    test('a week of its own wins only when the menu does not repeat', () {
      MenuWeek week(bool repeat) => MenuWeek(
        enabled: true,
        repeat: repeat,
        weekStart: DateTime(2026, 12, 5),
        repeating: {
          2: {
            'lunch': ['মুরগি'],
          },
        },
        thisWeek: {
          2: {
            'lunch': ['বিরিয়ানি'],
          },
        },
      );
      expect(week(true).items(2, 'lunch'), ['মুরগি']);
      expect(week(false).items(2, 'lunch'), ['বিরিয়ানি']);
      expect(week(false).items(3, 'lunch'), isEmpty);
      expect(week(true).editWeek, isNull);
      expect(week(false).editWeek, '2026-12-05');
    });
  });

  group('activity log', () {
    final today = DateTime(2026, 12, 7);
    const names = {'a': 'রাকিব হাসান', 'b': 'সাকিব হোসেন', 't': 'তানভীর আহমেদ'};
    ActivityLine line(String table, String action, {Map? old, Map? now, String? actor = 'a'}) => describeActivity(
      {
        'table_name': table,
        'action': action,
        'old_data': old,
        'new_data': now,
        'actor_id': actor,
        'created_at': '2026-12-07T04:20:00Z',
      },
      names,
      today,
    );

    test('Bangla suffixes', () {
      expect(bnPossessive('সাকিব'), 'সাকিবের');
      expect(bnPossessive('রাজু'), 'রাজুর');
      expect(bnPossessive('২০২৬'), '২০২৬-এর');
      expect(bnPossessive('Fahim'), 'Fahim-এর');
      expect(bnObject('তানভীর'), 'তানভীরকে');
      expect(bnObject('Fahim'), 'Fahim-কে');
      expect(bnOf('রাকিব হাসান'), 'রাকিবের');
    });

    test('bazar edit shows the amount change', () {
      final l = line(
        'bazar_entries',
        'update',
        old: {'shopper_id': 'b', 'date': '2026-12-07', 'amount': 850},
        now: {'shopper_id': 'b', 'date': '2026-12-07', 'amount': 800},
      );
      expect(l.who, 'রাকিব');
      expect(l.text, 'সাকিবের আজকের বাজার edit করেছে');
      expect((l.old, l.now), ('৳৮৫০', '৳৮০০'));
      expect(l.kind, 'বাজার · বদল');
    });

    test('own entries say নিজের, one meal change is shown as a number', () {
      final l = line(
        'meals',
        'update',
        old: {'user_id': 'a', 'date': '2026-12-06', 'dinner': 1, 'guest': 0},
        now: {'user_id': 'a', 'date': '2026-12-06', 'dinner': 1, 'guest': 2},
      );
      expect(l.text, 'নিজের গতকাল গেস্টের মিল');
      expect((l.old, l.now), ('০', '২'));
    });

    test('role change, leaving, deletes and automatic changes', () {
      final role = line(
        'mess_members',
        'update',
        old: {'user_id': 't', 'role': 'member'},
        now: {'user_id': 't', 'role': 'manager'},
      );
      expect(role.text, 'তানভীরকে Manager বানিয়েছে');
      expect((role.old, role.now), ('Member', 'Manager'));
      final left = line(
        'mess_members',
        'update',
        old: {'user_id': 'b', 'left_at': null},
        now: {'user_id': 'b', 'left_at': '2026-12-07'},
        actor: 'b',
      );
      expect(left.text, 'mess ছেড়ে দিয়েছে');
      final gone = line('shared_expenses', 'delete', old: {'title': 'ইন্টারনেট বিল', 'amount': 1200});
      expect(gone.text, '"ইন্টারনেট বিল" মুছে দিয়েছে');
      expect((gone.old, gone.now), ('৳১,২০০', '—'));
      expect(line('months', 'insert', now: {'period': '2026-12-01'}, actor: null).who, 'App');
    });

    test('a meal edit reads before and after in English', () async {
      await useLanguage(AppLanguage.en);
      addTearDown(() => useLanguage(AppLanguage.bn));
      final l = line(
        'meals',
        'update',
        old: {'user_id': 'a', 'date': '2026-12-06', 'dinner': 1, 'guest': 0},
        now: {'user_id': 'a', 'date': '2026-12-06', 'dinner': 1, 'guest': 2},
      );
      expect(l.text, 'changed their own guest meal for yesterday');
      expect((l.old, l.now), ('0', '2'));
      expect(l.kind, 'Meals · Changed');
      expect(activityFilters.map((f) => f.$1).first, 'All');
    });

    test('time on the right', () {
      expect(activityTime(DateTime(2026, 12, 7, 22, 5), today), '১০:০৫');
      expect(activityTime(DateTime(2026, 12, 6, 9), today), 'গতকাল');
      expect(activityTime(DateTime(2026, 12, 2, 9), today), '২ ডিসেম্বর');
    });
  });

  group('settings', () {
    test('phone numbers normalise to 01XXXXXXXXX', () {
      expect(normalizePhone('01712345678'), '01712345678');
      expect(normalizePhone('+880 1712-345678'), '01712345678');
      expect(normalizePhone('8801712345678'), '01712345678');
      expect(normalizePhone('০১৭১২৩৪৫৬৭৮'), '01712345678');
      expect(normalizePhone('0171234567'), isNull);
      expect(normalizePhone('01212345678'), isNull);
    });

    test('avatar initial', () {
      expect(initialOfName('রাকিব'), 'রা');
      expect(initialOfName('sakib'), 'S');
      expect(initialOfName(''), '?');
    });
  });

  group('chat', () {
    tearDown(() => useLanguage(AppLanguage.bn));
    final names = {'u1': 'সাকিব রহমান', 'u2': 'সাকিব', 'u3': 'তানভীর'};

    test('mentions match full names, longest first', () {
      final r = findMentions('@সাকিব রহমান ভাই, @তানভীর কই?', names);
      expect(r.users, unorderedEquals(['u1', 'u3']));
      expect(r.all, isFalse);
      expect(findMentions('@সবাই আজ মিটিং', names).all, isTrue);
      expect(findMentions('email@test.com', names).users, isEmpty);
    });

    test('mention-all is read in both languages whatever the app language', () async {
      for (final lang in AppLanguage.values) {
        await useLanguage(lang);
        expect(findMentions('@সবাই আজ মিটিং', names).all, isTrue);
        expect(findMentions('@all dinner at 9', names).all, isTrue);
        expect(findMentions('no mention here', names).all, isFalse);
        expect(splitMessageText('@all hi @সবাই', const []).map((p) => p.kind).toList(), ['mention', 'plain', 'mention']);
      }
      await useLanguage(AppLanguage.en);
      expect(mentionAllWord, 'all');
      await useLanguage(AppLanguage.bn);
      expect(mentionAllWord, 'সবাই');
    });

    test('mention-all matches whole words only, any case, in both app languages', () async {
      for (final lang in AppLanguage.values) {
        await useLanguage(lang);
        addTearDown(() => useLanguage(AppLanguage.bn));
        for (final yes in ['@all', '@All', '@ALL hi', 'hey @all, dinner', '@সবাই', '@সবাই আজ', 'x @all!']) {
          expect(findMentions(yes, names).all, isTrue, reason: yes);
        }
        for (final no in ['@allow', '@alliance', '@all_x', '@all2', '@সবাইকে', 'mail@all.com x', '@alls']) {
          expect(findMentions(no, names).all, isFalse, reason: no);
        }
        expect(splitMessageText('@allow @all', const []).map((p) => p.kind).toList(), ['plain', 'mention']);
        expect(splitMessageText('@All hi', const []).first.kind, 'mention');
      }
    });

    test('list items: day labels in English', () async {
      await useLanguage(AppLanguage.en);
      ChatMsg msg(String id, DateTime at) => ChatMsg(
        id: id,
        senderId: 'x',
        type: 'text',
        body: id,
        mediaPath: null,
        replyTo: null,
        mentionAll: false,
        deleted: false,
        at: at,
      );
      final items = chatListItems(
        [msg('a', DateTime(2026, 12, 6, 10)), msg('b', DateTime(2026, 12, 7, 9))],
        'me',
        null,
        DateTime(2026, 12, 7, 12),
      );
      expect(items.whereType<ChatDayItem>().map((d) => d.label).toList(), ['Today', 'Yesterday']);
    });

    test('mention query only after @ at a word start', () {
      expect(mentionQuery('হাই @সা', 7), 'সা');
      expect(mentionQuery('@', 1), '');
      expect(mentionQuery('mail@x', 6), isNull);
      expect(mentionQuery('হাই', 3), isNull);
    });

    test('ticks: seen only when every other member looked', () {
      final m = ChatMsg(
        id: '1',
        senderId: 'me',
        type: 'text',
        body: 'hi',
        mediaPath: null,
        replyTo: null,
        mentionAll: false,
        deleted: false,
        at: DateTime(2026, 12, 7, 10),
      );
      final later = DateTime(2026, 12, 7, 11);
      final earlier = DateTime(2026, 12, 7, 9);
      expect(tickFor(m, 'me', ['me', 'a', 'b'], {}), Tick.sent);
      expect(
        tickFor(m, 'me', ['me', 'a', 'b'], {
          'a': (delivered: later, seen: later),
          'b': (delivered: later, seen: earlier),
        }),
        Tick.delivered,
      );
      expect(
        tickFor(m, 'me', ['me', 'a', 'b'], {
          'a': (delivered: later, seen: later),
          'b': (delivered: later, seen: later),
        }),
        Tick.seen,
      );
    });

    test('labels', () {
      final today = DateTime(2026, 12, 7, 15);
      expect(chatDayLabel(DateTime(2026, 12, 7, 1), today), 'আজ');
      expect(chatDayLabel(DateTime(2026, 12, 6, 23), today), 'গতকাল');
      expect(chatDayLabel(DateTime(2026, 12, 2), today), '২ ডিসেম্বর');
      expect(chatClock(DateTime(2026, 1, 1, 22, 5)), '১০:০৫');
      expect(chatClock(DateTime(2026, 1, 1, 0, 30)), '১২:৩০');
      expect(messInitials('সবুজ ছায়া মেস'), 'সছ');
      expect(bnPossessiveName('তানভীর'), 'তানভীরের');
      expect(bnPossessiveName('রাকিব'), 'রাকিবের');
      expect(bnPossessiveName('নাঈমা'), 'নাঈমার');
    });

    test('text splits into mentions and links', () {
      final parts = splitMessageText('হাই @সাকিব রহমান দেখো https://x.com/a ok', names.values);
      expect(parts.map((p) => p.kind).toList(), ['plain', 'mention', 'plain', 'link', 'plain']);
      expect(parts[1].text, '@সাকিব রহমান');
      expect(parts[3].text, 'https://x.com/a');
      expect(voiceLength(78), '১:১৮');
    });

    test('list items: day labels and one unread line', () {
      ChatMsg msg(String id, String from, DateTime at) => ChatMsg(
        id: id,
        senderId: from,
        type: 'text',
        body: id,
        mediaPath: null,
        replyTo: null,
        mentionAll: false,
        deleted: false,
        at: at,
      );
      final list = [
        msg('a', 'x', DateTime(2026, 12, 6, 10)),
        msg('b', 'me', DateTime(2026, 12, 7, 9)),
        msg('c', 'x', DateTime(2026, 12, 7, 10)),
        msg('d', 'y', DateTime(2026, 12, 7, 11)),
      ];
      final items = chatListItems(list, 'me', DateTime(2026, 12, 7, 9, 30), DateTime(2026, 12, 7, 12));
      String tag(Object o) => switch (o) {
        ChatMsg m => m.id,
        ChatDayItem d => d.label,
        ChatUnreadItem u => 'unread${u.count}',
        _ => '?',
      };
      // reversed list: newest first, labels sit after (= above) what they head
      expect(items.map(tag).toList(), ['d', 'c', 'unread2', 'b', 'আজ', 'a', 'গতকাল']);
    });

    test('edit window is 15 minutes, own text only', () {
      final m = ChatMsg(
        id: '1',
        senderId: 'me',
        type: 'text',
        body: 'x',
        mediaPath: null,
        replyTo: null,
        mentionAll: false,
        deleted: false,
        at: DateTime(2026, 12, 7, 10),
      );
      expect(m.canEdit('me', DateTime(2026, 12, 7, 10, 14)), isTrue);
      expect(m.canEdit('me', DateTime(2026, 12, 7, 10, 16)), isFalse);
      expect(m.canEdit('other', DateTime(2026, 12, 7, 10, 1)), isFalse);
    });
  });

  group('notifications', () {
    test('a notification opens the right tab or screen', () {
      expect(notificationTab('chat', {}), 3);
      expect(notificationTab('mention', {}), 3);
      expect(notificationTab('bazar', {}), 2);
      expect(notificationTab('objection', {'entry_type': 'meal'}), 1);
      expect(notificationTab('objection', {'entry_type': 'bazar'}), 2);
      expect(notificationTab('notice', {}), isNull);
      expect(notificationPage('notice', {}), isA<NoticesScreen>());
      expect(notificationPage('deposit', {}), isA<DepositScreen>());
      expect(notificationPage('duty', {}), isA<DutyScreen>());
      expect(notificationPage('duty_swap', {}), isA<DutyScreen>());
      expect(notificationPage('objection', {'entry_type': 'shared_expense'}), isA<SharedScreen>());
      expect(notificationPage('ticket_reply', {}), isA<SupportScreen>());
      expect(notificationPage('ticket_reply', {'ticket_id': 't1'}), isA<TicketScreen>());
      expect(notificationPage('admin_message', {}), isA<AdminChatScreen>());
      expect(notificationPage('broadcast', {}), isNull);
      final page = notificationPage('comment', {'entry_type': 'bazar', 'entry_id': 'b1'});
      expect(page, isA<EntryDetailScreen>());
      expect((page as EntryDetailScreen).type, EntryType.bazar);
      expect(page.id, 'b1');
      expect(notificationPage('objection', {'entry_type': 'meal', 'entry_id': 'm1'}), isA<EntryDetailScreen>());
      expect(notificationPage('objection_resolved', {'entry_type': 'shared_expense', 'entry_id': 's1'}), isA<EntryDetailScreen>());
      expect(notificationTab('objection', {'entry_type': 'bazar', 'entry_id': 'b1'}), isNull);
    });

    test('push categories match the database check and hide manager-only rows', () {
      expect(pushCategories.map((c) => c.key).toSet(),
          {'chat', 'mention', 'notice', 'bazar', 'deposit', 'objection', 'comment', 'duty', 'poll'});
      expect(pushCategories.where((c) => c.managerOnly).map((c) => c.key), ['objection']);
    });

    test('push category titles follow a language switch', () async {
      addTearDown(() => useLanguage(AppLanguage.bn));
      expect(pushCategories.firstWhere((c) => c.key == 'bazar').title, 'বাজার');
      expect(pushCategories.firstWhere((c) => c.key == 'objection').title, 'আপত্তি');
      await useLanguage(AppLanguage.en);
      expect(pushCategories.firstWhere((c) => c.key == 'bazar').title, 'Bazar');
      expect(pushCategories.firstWhere((c) => c.key == 'objection').title, 'Objection');
      expect(pushCategories.every((c) => c.hint.isNotEmpty && !RegExp('[ঀ-৿]').hasMatch(c.hint)), isTrue);
    });

    test('delete-account word is the current language only', () async {
      addTearDown(() => useLanguage(AppLanguage.bn));
      expect(deleteConfirmWord, 'মুছে ফেলুন');
      expect(deleteWordMatches(' মুছে ফেলুন '), isTrue);
      expect(deleteWordMatches('DELETE'), isFalse);
      await useLanguage(AppLanguage.en);
      expect(deleteConfirmWord, 'DELETE');
      expect(deleteWordMatches('DELETE'), isTrue);
      expect(deleteWordMatches('মুছে ফেলুন'), isFalse);
      expect(deleteWordMatches(' delete '), isTrue);
      expect(deleteWordMatches('Delete'), isTrue);
      expect(deleteWordMatches('delet'), isFalse);
    });

    test('rows parse data values as strings and mark read', () {
      final n = AppNotification.fromRow({
        'id': 'n1',
        'type': 'deposit',
        'title': 'Meal-এর খাতায় ৳৫০০ জমা হয়েছে',
        'body': null,
        'data': {'deposit_id': 'd1', 'amount': 500},
        'created_at': '2026-12-07T05:00:00Z',
        'read_at': null,
      });
      expect(n.read, isFalse);
      expect(n.data['amount'], '500');
      expect(n.markedRead().read, isTrue);
    });
  });

  group('app config', () {
    test('feature switches default to on; only an explicit false turns one off', () {
      final c = AppConfig.fromJson({
        'latest_version': '1.1.0',
        'min_version': '1.0.0',
        'maintenance': false,
        'feature_flags': {'poll': false, 'chat': true},
      });
      expect(c.feature('poll'), isFalse);
      expect(c.feature('chat'), isTrue);
      expect(c.feature('duty'), isTrue); // not set
      expect(AppConfig.fromJson({}).feature('pdf'), isTrue);
    });
  });

  group('core and widget text in the chosen language', () {
    tearDown(() => useLanguage(AppLanguage.bn));

    test('friendlyError', () async {
      expect(friendlyError(const SocketException('x')), 'Internet নেই বা খুব ধীর। সংযোগ দেখে আবার চেষ্টা করুন।');
      await useLanguage(AppLanguage.en);
      expect(friendlyError(const SocketException('x')), 'No internet or it is very slow. Check your connection and try again.');
      expect(friendlyError(const AuthException('x', code: 'invalid_credentials')), 'Wrong email or password.');
      expect(friendlyError(const PostgrestException(message: 'x', hint: 'NOT_MANAGER')), 'Only a manager can do this.');
    });

    test('ThemeChoice.label', () async {
      expect(ThemeChoice.system.label, 'Phone অনুযায়ী');
      await useLanguage(AppLanguage.en);
      expect(ThemeChoice.system.label, 'Follow phone');
      expect(ThemeChoice.dark.label, 'Dark');
    });

    test('report reasons and email check follow the language', () async {
      expect(reportReasons[3].$2, 'অন্য কিছু');
      expect(validateEmail(''), 'Email লিখুন');
      await useLanguage(AppLanguage.en);
      expect(reportReasons[3].$2, 'Something else');
      expect(validateEmail(''), 'Enter your email');
    });
  });

  group('reports', () {
    test('target codes match reports.target_type in the database', () {
      expect(ReportTarget.values.map((t) => t.code), ['message', 'meal', 'bazar', 'deposit', 'shared_expense']);
      expect(reportReasons.map((r) => r.$1), ['abuse', 'wrong_entry', 'spam', 'other']);
    });

    testWidgets('report sheet sends the chosen reason and trimmed details, then closes', (tester) async {
      final sent = <(String, String?)>[];
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showModalBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => ReportSheet(
                      target: 'বাজার',
                      initialReason: 1,
                      onSend: (r, d) async => sent.add((r, d)),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      await open();
      await tester.tap(find.text('Report পাঠান'));
      await tester.pumpAndSettle();
      expect(sent.last, ('wrong_entry', null));
      expect(find.text('Report পাঠান'), findsNothing);

      await open();
      await tester.tap(find.text('Spam বা বিজ্ঞাপন'));
      await tester.enterText(find.byType(TextField), '  দুইবার লেখা  ');
      await tester.tap(find.text('Report পাঠান'));
      await tester.pumpAndSettle();
      expect(sent.last, ('spam', 'দুইবার লেখা'));
    });
  });

  group('entry comments', () {
    test('entry type codes match entry_comments.entry_type and the report targets', () {
      expect(EntryType.values.map((t) => t.code), ['meal', 'bazar', 'deposit', 'shared_expense']);
      for (final t in EntryType.values) {
        expect(entryTypeOf(t.code), t);
        expect(t.reportTarget.code, t.code);
      }
      expect(entryTypeOf('notice'), isNull);
      expect(entryTypeOf(null), isNull);
    });

    test('comment rows parse; an objection is open until resolved', () {
      final c = EntryComment.fromRow({
        'id': 'c1',
        'body': 'দাম বেশি',
        'created_at': '2026-12-08T04:00:00Z',
        'is_objection': true,
        'author_id': 'u1',
        'resolved_at': null,
        'resolved_by': null,
        'profiles': {'full_name': 'নাঈম খান'},
      });
      expect(c.authorName, 'নাঈম খান');
      expect(c.isOpenObjection, isTrue);
      final done = EntryComment.fromRow({
        'id': 'c2',
        'body': 'ঠিক আছে',
        'created_at': '2026-12-08T04:00:00Z',
        'is_objection': true,
        'resolved_at': '2026-12-08T05:00:00Z',
        'resolved_by': 'u2',
      });
      expect(done.isOpenObjection, isFalse);
      expect(done.authorName, isNull);
    });

    testWidgets('objection card shows its state and the manager action', (tester) async {
      bool? resolvedTo;
      EntryComment objection({String? resolvedAt}) => EntryComment.fromRow({
        'id': 'c1',
        'body': 'ডিমের দাম ভুল',
        'created_at': '2026-12-08T04:00:00Z',
        'is_objection': true,
        'resolved_at': resolvedAt,
        'resolved_by': resolvedAt == null ? null : 'u2',
        'profiles': {'full_name': 'নাঈম খান'},
      });
      Future<void> show(EntryComment c) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommentCard(
              comment: c,
              today: DateTime(2026, 12, 8),
              mine: false,
              resolvedByName: 'রাকিব হাসান',
              onResolve: (v) => resolvedTo = v,
            ),
          ),
        ),
      );

      await show(objection());
      expect(find.text('আপত্তি'), findsOneWidget);
      await tester.tap(find.text('সমাধান হয়েছে'));
      expect(resolvedTo, isTrue);

      await show(objection(resolvedAt: '2026-12-08T05:00:00Z'));
      expect(find.text('সমাধান হয়েছে'), findsOneWidget); // the tag
      expect(find.textContaining('সমাধান করেছে রাকিব'), findsOneWidget);
      await tester.tap(find.text('আবার খুলুন'));
      expect(resolvedTo, isFalse);
    });
  });

  group('dark mode', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
    }

    test('palette follows the choice, the phone and the admin switch', () {
      expect(paletteFor(ThemeChoice.system, Brightness.dark, allowed: true), same(darkPalette));
      expect(paletteFor(ThemeChoice.system, Brightness.light, allowed: true), same(lightPalette));
      expect(paletteFor(ThemeChoice.dark, Brightness.light, allowed: true), same(darkPalette));
      expect(paletteFor(ThemeChoice.light, Brightness.dark, allowed: true), same(lightPalette));
      expect(paletteFor(ThemeChoice.dark, Brightness.dark, allowed: false), same(lightPalette));
    });

    for (final p in [lightPalette, darkPalette]) {
      final name = p.isDark ? 'dark' : 'light';
      test('$name palette is readable', () {
        for (final (fg, bg, min, what) in [
          (p.ink, p.surface, 7.0, 'ink on card'),
          (p.muted, p.surface, 4.5, 'muted on card'),
          (p.muted, p.ground, 4.5, 'muted on page'),
          (p.primary, p.surface, 4.5, 'green text'),
          (p.shared, p.surface, 4.5, 'blue text'),
          (p.due, p.surface, 4.5, 'orange text'),
          (p.danger, p.surface, 4.5, 'red text'),
          (p.ok, p.surface, 4.5, 'ok text'),
          (p.primaryDark, p.primarySoft, 4.5, 'green on soft green'),
          (p.dueInk, p.dueSoft, 4.5, 'orange on soft orange'),
          (p.amber, p.amberSoft, 4.5, 'amber on soft amber'),
          (p.creamInk, p.cream, 4.5, 'brown on cream'),
          (p.ink, p.mineBubble, 4.5, 'my chat bubble'),
          (const Color(0xFFFFFFFF), p.primary, 3.0, 'white on green button'),
          (const Color(0xFFFFFFFF), p.shared, 3.0, 'white on blue button'),
          (const Color(0xFFFFFFFF), p.due, 3.0, 'white on orange button'),
          (const Color(0xFFFFFFFF), p.hero, 4.5, 'white on header card'),
          (const Color(0xFFFFFFFF), p.heroShared, 4.5, 'white on blue header'),
          (p.mint, p.hero, 4.0, 'mint on header card'),
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(min), reason: '$name: $what');
        }
      });
    }

    test('buildTheme uses the palette it is given and leaves the current one alone', () {
      AppColors.current = lightPalette;
      final t = buildTheme(darkPalette);
      expect(t.brightness, Brightness.dark);
      expect(t.scaffoldBackgroundColor, darkPalette.ground);
      expect(t.cardTheme.color, darkPalette.surface);
      expect(AppColors.current, same(lightPalette));
    });

    test('exports run with the light palette, then the dark one comes back', () async {
      AppColors.current = darkPalette;
      final during = await withLightPalette(() async => AppColors.surface);
      expect(during, lightPalette.surface);
      expect(AppColors.current, same(darkPalette));
      AppColors.current = lightPalette;
    });
  });

  group('bazar, deposit, shared, meals and menu text in English', () {
    tearDown(() => useLanguage(AppLanguage.bn));
    Deposit dep({String? method}) => Deposit.fromRow({
      'id': 'x',
      'user_id': 'u',
      'ledger': 'meal',
      'amount': 1,
      'date': '2026-12-06',
      'method': method,
      'note': null,
    });
    test('labels follow a language switch', () async {
      expect(mealTimes.map((e) => e.$2), ['সকাল', 'দুপুর', 'রাত']);
      expect(methodLabel('other'), 'অন্যভাবে');
      expect(categoryLabel('ভাড়া'), 'ভাড়া');
      await useLanguage(AppLanguage.en);
      expect(mealTimes.map((e) => e.$1), ['breakfast', 'lunch', 'dinner']);
      expect(mealTimes.map((e) => e.$2), ['Breakfast', 'Lunch', 'Dinner']);
      expect(methodLabel('other'), 'Other');
      expect(methodLabel('bkash'), 'bKash');
      expect(categoryLabel('ভাড়া'), 'Rent');
      expect(categoryLabel('অন্য'), 'Other');
      expect(sharedCategories.first.$1, 'ভাড়া');
    });
    test('dates, meta and week label', () async {
      await useLanguage(AppLanguage.en);
      expect(bnFullDate(DateTime(2026, 12, 7)), '7 December 2026, Monday');
      expect(depositMeta(dep(method: 'bkash')), '6 December · bKash');
      expect(menuWeekLabel(DateTime(2026, 12, 5)), '5 – 11 December');
      expect(splitMenuItems(' Dal, Rice ,, Egg '), ['Dal', 'Rice', 'Egg']);
    });
    test('shared titles: saved as data, translated on display', () async {
      for (final l in [AppLanguage.bn, AppLanguage.en]) {
        await useLanguage(l);
        expect(sharedTitleToSave('  ', 'ভাড়া'), 'ভাড়া');
        expect(sharedTitleToSave('', null), 'Shared খরচ');
        expect(sharedTitleToSave(' Dhaka bill ', 'ভাড়া'), 'Dhaka bill');
      }
      await useLanguage(AppLanguage.bn);
      SharedExpense e(String title, String? category) => SharedExpense.fromRow({
        'id': 'x',
        'date': '2026-12-01',
        'title': title,
        'category': category,
        'amount': 1,
        'split': 'equal',
      });
      expect(sharedTitleText(e('ভাড়া', 'ভাড়া')), 'ভাড়া');
      expect(sharedTitleText(e('Shared খরচ', null)), 'Shared খরচ');
      await useLanguage(AppLanguage.en);
      expect(sharedTitleText(e('ভাড়া', 'ভাড়া')), 'Rent');
      expect(sharedTitleText(e('Shared খরচ', null)), 'Shared expense');
      expect(sharedTitleText(e('November bill', 'ভাড়া')), 'November bill');
      expect(sharedTitleText(e('ভাড়া', 'গ্যাস')), 'ভাড়া');
    });
    test('split summary', () async {
      SharedExpense e(bool custom) => SharedExpense.fromRow({
        'id': 'x',
        'date': '2026-12-01',
        'title': 't',
        'amount': 1800,
        'split': custom ? 'custom' : 'equal',
        'shared_expense_shares': [
          for (final u in ['a', 'b', 'c', 'd', 'e']) {'user_id': u, 'amount': 360},
        ],
      });
      await useLanguage(AppLanguage.en);
      expect(splitSummary(e(false)), '5 people, equal split · ৳360 each');
      expect(splitSummary(e(true)), 'Custom split · 5 people');
    });
  });

  group('gate texts', () {
    tearDown(() => useLanguage(AppLanguage.bn));

    test('maintenance time follows the language', () async {
      final t = DateTime(2026, 12, 6, 15, 5);
      expect(maintenanceTimeLabel(t), '৬ ডিসেম্বর, ৩:০৫ PM');
      await useLanguage(AppLanguage.en);
      expect(maintenanceTimeLabel(t), '6 December, 3:05 PM');
      expect(maintenanceTimeLabel(DateTime(2026, 12, 6, 0, 0)), '6 December, 12:00 AM');
    });
    test('blocked message names the mess, with a fallback', () async {
      expect(
        blockedMessage('রহিম মেস'),
        '"রহিম মেস" admin সাময়িকভাবে block করেছে। এই সময় কোনো হিসাব দেখা বা লেখা যাবে না। আপনার হিসাব মুছে যায়নি।',
      );
      await useLanguage(AppLanguage.en);
      expect(
        blockedMessage('Rahim Mess'),
        '"Rahim Mess" was blocked by the admin for now. You cannot view or write any records right now. Your records are not deleted.',
      );
      expect(blockedMessage(null), contains('"your mess"'));
    });
    test('fixed gate labels', () async {
      expect('gate.update.title'.tr(), 'নতুন version এসেছে');
      expect('gate.update.yours'.tr(namedArgs: {'version': bnDigits('1.2.0')}), 'আপনার version: ১.২.০');
      await useLanguage(AppLanguage.en);
      expect('gate.update.title'.tr(), 'A new version is out');
      expect('gate.update.yours'.tr(namedArgs: {'version': '1.2.0'}), 'Your version: 1.2.0');
      expect('auth.verify.resendIn'.tr(namedArgs: {'time': '0:42'}), 'Resend (0:42)');
    });
  });

  group('summary report text in English', () {
    tearDown(() => useLanguage(AppLanguage.bn));
    final bangla = RegExp('[ঀ-৿]');
    ReportData data() => ReportData(
      summary: MonthSummary(
        month: DateTime(2026, 12),
        monthId: 'm',
        totalMeals: 40,
        mealRate: 62.5,
        mealDeposits: 3000,
        bazarTotal: 2500,
        sharedTotal: 900,
        members: const [
          MemberLine(userId: 'a', name: 'Rahim', active: true, meals: 20, mealDeposit: 1500, mealCost: 1250, sharedDeposit: 0, sharedCost: 450),
          MemberLine(userId: 'b', name: 'Karim', active: false, meals: 20, mealDeposit: 1500, mealCost: 1250, sharedDeposit: 500, sharedCost: 450),
        ],
      ),
      messName: 'Rahim Mess',
      mealParts: {'a': [10, 10, 0, 0]},
      bazar: [
        BazarEntry(id: '1', date: DateTime(2026, 12, 7), shopperId: 'a', amount: 850, items: 'Rice', paidBy: 'a'),
        BazarEntry(id: '2', date: DateTime(2026, 12, 8), shopperId: 'zz', amount: 150),
      ],
      shared: [
        SharedExpense(id: 's', date: DateTime(2026, 12, 1), title: 'ভাড়া', category: 'ভাড়া', amount: 900, custom: false, shares: const {'a': 450, 'b': 450}),
        SharedExpense(id: 't', date: DateTime(2026, 12, 2), title: 'Wifi', amount: 100, custom: true, shares: const {'a': 100}),
      ],
    );

    test('share text follows the language', () async {
      expect(reportShareText(data()), 'Rahim Mess · ডিসেম্বর ২০২৬-এর হিসাব');
      await useLanguage(AppLanguage.en);
      final text = reportShareText(data());
      expect(text, 'Rahim Mess · December 2026 summary');
      expect(bangla.hasMatch(text), isFalse);
    });

    for (final lang in AppLanguage.values) {
      testWidgets('the report builds in ${lang.name}', (tester) async {
        await useLanguage(lang);
        tester.view.physicalSize = const Size(1300, 20000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            home: Scaffold(
              body: SingleChildScrollView(child: Column(children: reportSections(data(), paged: false))),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final shown = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
        if (lang == AppLanguage.en) {
          expect(shown.map((s) => s.replaceAll(takaSign, '')).where(bangla.hasMatch), isEmpty);
          expect(find.text('Rent'), findsNWidgets(2));
          expect(find.text('Former member'), findsOneWidget);
        } else {
          expect(find.text('ভাড়া'), findsNWidgets(2));
          expect(find.text('সাবেক সদস্য'), findsOneWidget);
        }
      });
    }
  });
}
