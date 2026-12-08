import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:mess_manager/core/language.dart';

/// Loads the real translation file so `.tr()` works in tests without a widget tree.
Future<void> useLanguage(AppLanguage lang) async {
  final raw = File('assets/translations/${lang.name}.json').readAsStringSync();
  Localization.load(
    lang.locale,
    translations: Translations(json.decode(raw) as Map<String, dynamic>),
  );
  appLanguage.value = lang;
}
