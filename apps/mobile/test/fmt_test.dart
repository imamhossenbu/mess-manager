import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mess_manager/core/fmt.dart';
import 'package:mess_manager/core/language.dart';

import 'support/lang.dart';

final _bangla = RegExp('[০-৯]');

void main() {
  Map<String, String> outputs() {
    final today = DateTime(2026, 12, 7);
    return {
      'number': bnNumber(125000),
      'money': bnMoney(-850),
      'plus': bnMoney(120, withPlus: true),
      'monthYear': bnMonthYear(DateTime(2026, 12)),
      'dayMonth': bnDayMonth(DateTime(2026, 12, 7)),
      'today': bnRelativeDay(today, today),
      'tomorrow': bnRelativeDay(today.add(const Duration(days: 1)), today),
      'later': bnRelativeDay(DateTime(2026, 12, 9), today),
      'weekShort': weekdayShort(0),
      'weekFull': weekdayFull(6),
      'meals': countLabel('common.meals', 12),
    };
  }

  group('bn', () {
    setUpAll(() => useLanguage(AppLanguage.bn));

    test('numbers and money', () {
      expect(bnNumber(125000), '১,২৫,০০০');
      expect(bnMoney(-850), '−৳৮৫০');
      expect(bnMoney(120, withPlus: true), '+৳১২০');
    });

    test('dates', () {
      expect(bnMonthYear(DateTime(2026, 12)), 'ডিসেম্বর ২০২৬');
      expect(bnDayMonth(DateTime(2026, 12, 7)), '৭ ডিসেম্বর');
      final today = DateTime(2026, 12, 7);
      expect(bnRelativeDay(today, today), 'আজ');
      expect(bnRelativeDay(today.add(const Duration(days: 1)), today), 'কাল');
    });

    test('weekdays', () {
      expect(weekdayShort(0), 'শনি');
      expect(weekdayShort(5), 'বৃহঃ');
      expect(weekdayFull(6), 'শুক্রবার');
    });

    test('possessive and plural keep Bangla digits', () {
      expect(bnPossessiveName('তানভীর'), 'তানভীরের');
      expect(countLabel('common.meals', 12), '১২ মিল');
    });
  });

  group('en', () {
    setUpAll(() => useLanguage(AppLanguage.en));
    tearDownAll(() => useLanguage(AppLanguage.bn));

    test('numbers and money', () {
      expect(bnNumber(125000), '1,25,000');
      expect(bnMoney(-850), '−৳850');
      expect(bnMoney(120, withPlus: true), '+৳120');
    });

    test('dates', () {
      expect(bnMonthYear(DateTime(2026, 12)), 'December 2026');
      expect(bnDayMonth(DateTime(2026, 12, 7)), '7 December');
      final today = DateTime(2026, 12, 7);
      expect(bnRelativeDay(today, today), 'Today');
      expect(bnRelativeDay(today.add(const Duration(days: 1)), today), 'Tomorrow');
    });

    test('weekdays', () {
      expect(weekdayShort(0), 'Sat');
      expect(weekdayFull(6), 'Friday');
    });

    test('possessive name', () => expect(bnPossessiveName('Rahim'), "Rahim's"));

    test('plurals', () {
      expect('common.meals'.plural(1), '1 meal');
      expect('common.meals'.plural(2), '2 meals');
      expect(countLabel('common.members', 1), '1 member');
      expect(countLabel('common.days', 3), '3 days');
      expect(countLabel('common.meals', 1250), '1,250 meals');
    });

    test('no Bangla digits in English', () {
      for (final e in outputs().entries) {
        expect(_bangla.hasMatch(e.value), isFalse, reason: '${e.key}: ${e.value}');
      }
    });
  });
}
