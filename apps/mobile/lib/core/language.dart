import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'theme_mode.dart' show rebuildAllWidgets;

/// The two languages of the app. Kept on this phone and on the profile.
enum AppLanguage { bn, en }

extension AppLanguageInfo on AppLanguage {
  Locale get locale => Locale(name);

  /// Always written in its own language.
  String get nativeLabel => switch (this) {
    AppLanguage.bn => 'বাংলা',
    AppLanguage.en => 'English',
  };
}

/// Current language, readable without a context (formatters, data files).
final appLanguage = ValueNotifier<AppLanguage>(AppLanguage.bn);

/// One line under the picker, in the current language.
String get languageHint => 'settings.language.hint'.tr();

AppLanguage languageFromCode(String? code) =>
    AppLanguage.values.asNameMap()[code] ?? AppLanguage.bn;

// Set by the app once it is built under EasyLocalization, so a sign-in
// (which has no context) can switch the language too.
Future<void> Function(Locale)? _applyLocale;
bool Function()? _phoneHasChoice;

// easy_localization reads its saved locale once at start-up and never refreshes it,
// so a pick made in this run is remembered here.
bool _pickedThisRun = false;

/// Called from the widget just under [EasyLocalization].
void bindLanguage(BuildContext context) {
  _applyLocale = context.setLocale;
  _phoneHasChoice = () => context.savedLocale != null;
  final current = languageFromCode(context.locale.languageCode);
  if (appLanguage.value == current) return;
  // not while building: listeners (the Settings picker) would be marked dirty mid-build
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (appLanguage.value != current) appLanguage.value = current;
  });
}

@visibleForTesting
void resetLanguageBinding() {
  _pickedThisRun = false;
  _applyLocale = null;
  _phoneHasChoice = null;
}

/// Whether a language was picked on this phone before.
bool get phoneHasLanguageChoice => _pickedThisRun || (_phoneHasChoice?.call() ?? false);

/// Saves the language on the signed-in user's profile.
Future<void> saveLanguageToProfile(String locale) async {
  final c = Supabase.instance.client;
  final uid = c.auth.currentUser?.id;
  if (uid == null) return;
  await c.from('profiles').update({'locale': locale}).eq('id', uid);
}

/// Repaints every screen now, and once more after the new translations are loaded
/// (easy_localization loads them a moment after the locale changes).
void _repaint() {
  rebuildAllWidgets();
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => Future(rebuildAllWidgets),
  );
}

/// Switches the whole app. The profile save is best effort (offline, signed out).
Future<void> setLanguage(
  BuildContext context,
  AppLanguage lang, {
  Future<void> Function(String locale)? saveToProfile,
}) async {
  await context.setLocale(lang.locale);
  _pickedThisRun = true;
  appLanguage.value = lang;
  _repaint();
  try {
    await (saveToProfile ?? saveLanguageToProfile)(lang.name);
  } catch (_) {}
}

/// After sign-in: this phone's choice wins (and is saved); otherwise take the profile's.
Future<void> syncLanguageOnSignIn({
  required String profileLocale,
  required bool phoneHasChoice,
  required Future<void> Function(String) saveToProfile,
}) async {
  if (phoneHasChoice) {
    try {
      await saveToProfile(appLanguage.value.name);
    } catch (_) {}
    return;
  }
  final lang = languageFromCode(profileLocale);
  if (lang == appLanguage.value) return;
  await _applyLocale?.call(lang.locale);
  appLanguage.value = lang;
  _repaint();
}
