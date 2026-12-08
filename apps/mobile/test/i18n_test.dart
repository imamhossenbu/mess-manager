import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mess_manager/core/language.dart';
import 'package:mess_manager/core/theme_mode.dart' show rebuildAllWidgets;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/lang.dart';

/// Paths under lib/ that still hold Bangla text. Each later task removes its
/// entries; the last one empties the list. lib/core/language.dart is always allowed.
const pending = <String>[
  'lib/features/summary',
];

Map<String, String> _flatten(Map<String, dynamic> m, [String prefix = '']) {
  final out = <String, String>{};
  m.forEach((k, v) {
    final key = prefix.isEmpty ? k : '$prefix.$k';
    if (v is Map<String, dynamic>) {
      out.addAll(_flatten(v, key));
    } else {
      out[key] = v.toString();
    }
  });
  return out;
}

Map<String, String> _load(String code) => _flatten(
  json.decode(File('assets/translations/$code.json').readAsStringSync())
      as Map<String, dynamic>,
);

/// Files that may always hold Bangla: language.dart (picker label) and fmt.dart
/// (digit table, ৳ sign, Bangla name endings: data for formatting, not copy).
const _alwaysAllowed = <String>['lib/core/language.dart', 'lib/core/fmt.dart'];

/// Lines that may hold Bangla because they are words people TYPE and the app
/// matches (data matching, not UI text). One exact pattern per file.
final _dataWordLines = <String, RegExp>{
  // accepted spellings of "@everyone" (the parser must read both app languages)
  'lib/features/chat/chat_data.dart': RegExp(r"^const mentionAllWords = \{'সবাই', 'all'\};$"),
  // "mess" as people write it in a mess name, dropped when making initials
  'lib/features/chat/chat_screen.dart': RegExp(r"^const _messNameWords = \{'মেস', 'Mess'\};$"),
  // Bangla digit table: phone numbers may be typed with Bangla digits
  'lib/features/settings/settings_data.dart': RegExp(r"^  const bn = '০১২৩৪৫৬৭৮৯';$"),
  'lib/features/bazar/bazar_data.dart': RegExp(
    r"^(  const bn = '০১২৩৪৫৬৭৮৯';|\s+\.ilike\('name', '%বাজার%'\)|\s+\.insert\(\{\.\.\.values, 'mess_id': mess, 'name': 'বাজার', 'icon': 'shopping_bag'\}\))$",
  ),
  'lib/features/meals/meal_data.dart': RegExp(r"^  const bn = '০১২৩৪৫৬৭৮৯';$"),
  // duty type names are typed by the admin ("বাজার" = bazar): matched, not shown
  'lib/core/data_words.dart': RegExp(r"^  return name.contains\('বাজার'\) \|\| name.toLowerCase\(\).contains\('bazar'\);$"),
  // category ids stored in shared_expenses.category (data, not copy)
  'lib/features/shared/shared_data.dart': RegExp(r"^(  \('[^']+', 'shared\.cat\.\w+', Icons\.\w+\),|const _oldDefaultTitle = 'Shared খরচ';)$"),
};

/// True when a non-comment line holds Bangla (comments may be in Bangla).
bool hasBanglaCode(String source, {RegExp? allowedLine}) {
  final bangla = RegExp('[ঀ-৿]');
  return source
      .split('\n')
      .any(
        (l) =>
            !l.trim().startsWith('//') &&
            !(allowedLine?.hasMatch(l) ?? false) &&
            bangla.hasMatch(l),
      );
}

bool _isPending(String path) =>
    pending.any((p) => path == p || path.startsWith('$p/'));

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  test('bn.json and en.json have the same keys and no empty values', () {
    final bn = _load('bn');
    final en = _load('en');
    expect(bn.keys.toSet(), en.keys.toSet());
    expect(bn.entries.where((e) => e.value.trim().isEmpty), isEmpty);
    expect(en.entries.where((e) => e.value.trim().isEmpty), isEmpty);
  });

  test('guard ignores Bangla comment lines but catches Bangla code lines', () {
    expect(hasBanglaCode('// আজ\n/// "৳১২০" example\nfinal a = 1;'), isFalse);
    expect(hasBanglaCode("// আজ\nfinal a = 'আজ';"), isTrue);
  });

  test('no Bangla literals outside translations', () {
    final offenders = <String>[];
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || _alwaysAllowed.contains(path)) continue;
      if (_isPending(path)) continue;
      if (hasBanglaCode(f.readAsStringSync(), allowedLine: _dataWordLines[path])) {
        offenders.add(path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'move these strings into assets/translations',
    );
  });

  test('every pending entry still has Bangla (remove finished ones)', () {
    for (final p in pending) {
      final files = FileSystemEntity.isDirectorySync(p)
          ? Directory(p)
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => f.path.endsWith('.dart'))
          : [File(p)];
      expect(
        files.any((f) => hasBanglaCode(f.readAsStringSync())),
        isTrue,
        reason: '$p is clean: drop it from pending',
      );
    }
  });

  test('setLanguage switches tr() and appLanguage', () async {
    await useLanguage(AppLanguage.en);
    expect('settings.language.title'.tr(), 'Language');
    expect(appLanguage.value, AppLanguage.en);
    await useLanguage(AppLanguage.bn);
    expect('settings.language.title'.tr(), 'ভাষা');
    expect(appLanguage.value, AppLanguage.bn);
  });

  testWidgets('setLanguage in a running app switches tr() and appLanguage', (
    tester,
  ) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();
    });
    late BuildContext ctx;
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: [for (final l in AppLanguage.values) l.locale],
        path: 'assets/translations',
        startLocale: AppLanguage.bn.locale,
        fallbackLocale: AppLanguage.bn.locale,
        useOnlyLangCode: true,
        child: Builder(
          builder: (c) {
            ctx = c;
            return MaterialApp(
              locale: c.locale,
              supportedLocales: c.supportedLocales,
              localizationsDelegates: c.localizationDelegates,
              home: Text('settings.language.title'.tr()),
            );
          },
        ),
      ),
    );
    // the translations load from the asset bundle on real time: wait for them
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('ভাষা'), findsOneWidget);

    final saved = <String>[];
    await tester.runAsync(
      () => setLanguage(
        ctx,
        AppLanguage.en,
        saveToProfile: (l) async => saved.add(l),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(appLanguage.value, AppLanguage.en);
    expect(saved, ['en']);

    await tester.runAsync(
      () => setLanguage(
        ctx,
        AppLanguage.bn,
        saveToProfile: (l) async => saved.add(l),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('ভাষা'), findsOneWidget);
  });

  testWidgets('profile save failure does not undo the switch', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: [for (final l in AppLanguage.values) l.locale],
        path: 'assets/translations',
        startLocale: AppLanguage.bn.locale,
        fallbackLocale: AppLanguage.bn.locale,
        useOnlyLangCode: true,
        child: Builder(
          builder: (c) {
            ctx = c;
            return MaterialApp(
              locale: c.locale,
              supportedLocales: c.supportedLocales,
              localizationsDelegates: c.localizationDelegates,
              home: const SizedBox(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => setLanguage(
        ctx,
        AppLanguage.en,
        saveToProfile: (_) async => throw Exception('offline'),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(appLanguage.value, AppLanguage.en);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone choice is read from the real saved locale, and binding does not write during build', (tester) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();
    });
    resetLanguageBinding();
    addTearDown(resetLanguageBinding);
    await useLanguage(AppLanguage.bn);
    var pickerBuilds = 0;
    late BuildContext ctx;
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: [for (final l in AppLanguage.values) l.locale],
        path: 'assets/translations',
        startLocale: AppLanguage.bn.locale,
        fallbackLocale: AppLanguage.bn.locale,
        saveLocale: true,
        useOnlyLangCode: true,
        child: Builder(
          builder: (c) {
            ctx = c;
            bindLanguage(c);
            return MaterialApp(
              locale: c.locale,
              supportedLocales: c.supportedLocales,
              localizationsDelegates: c.localizationDelegates,
              home: ValueListenableBuilder(
                valueListenable: appLanguage,
                builder: (_, lang, _) {
                  pickerBuilds++;
                  return Text(lang.nativeLabel);
                },
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(phoneHasLanguageChoice, isFalse, reason: 'fresh install: no pick yet');

    await tester.runAsync(() => setLanguage(ctx, AppLanguage.en, saveToProfile: (_) async {}));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(phoneHasLanguageChoice, isTrue, reason: 'a pick is saved on the phone');
    expect(find.text('English'), findsOneWidget);
    expect(pickerBuilds, greaterThan(0));

    // out of step with the locale, then a rebuild of the app: binding must repair it after the frame
    appLanguage.value = AppLanguage.bn;
    await tester.pump();
    expect(find.text('বাংলা'), findsOneWidget);
    rebuildAllWidgets();
    await tester.pump();
    await tester.pump();
    expect(appLanguage.value, AppLanguage.en);
    expect(find.text('English'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('sign-in sync', () {
    setUp(() => useLanguage(AppLanguage.bn));

    test('phone choice wins on sign-in', () async {
      await useLanguage(AppLanguage.en);
      final saved = <String>[];
      await syncLanguageOnSignIn(
        profileLocale: 'bn',
        phoneHasChoice: true,
        saveToProfile: (l) async => saved.add(l),
      );
      expect(saved, ['en']);
      expect(appLanguage.value, AppLanguage.en);
    });

    test('profile locale adopted when phone has none', () async {
      final saved = <String>[];
      await syncLanguageOnSignIn(
        profileLocale: 'en',
        phoneHasChoice: false,
        saveToProfile: (l) async => saved.add(l),
      );
      expect(saved, isEmpty);
      expect(appLanguage.value, AppLanguage.en);
    });

    test('a failing profile save on sign-in is swallowed', () async {
      await syncLanguageOnSignIn(
        profileLocale: 'bn',
        phoneHasChoice: true,
        saveToProfile: (_) async => throw Exception('offline'),
      );
    });
  });

  test('labels follow a language switch', () async {
    await useLanguage(AppLanguage.en);
    expect(languageHint, 'The app will show in English');
    await useLanguage(AppLanguage.bn);
    expect(languageHint, 'App বাংলায় দেখাবে');
    expect(
      [for (final l in AppLanguage.values) l.nativeLabel],
      ['বাংলা', 'English'],
    );
  });
}
