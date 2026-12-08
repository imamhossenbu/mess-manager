import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// The look a person picked in Settings. Kept on this phone only.
enum ThemeChoice { system, light, dark }

extension ThemeChoiceLabel on ThemeChoice {
  String get label => switch (this) {
    ThemeChoice.system => 'common.theme.system'.tr(),
    ThemeChoice.light => 'common.theme.light'.tr(),
    ThemeChoice.dark => 'common.theme.dark'.tr(),
  };
}

const _prefKey = 'theme_choice';

/// Current choice; [MessManagerApp] listens and repaints the app.
final themeChoice = ValueNotifier<ThemeChoice>(ThemeChoice.system);

Future<void> loadThemeChoice() async {
  try {
    final p = await SharedPreferences.getInstance();
    themeChoice.value = ThemeChoice.values.asNameMap()[p.getString(_prefKey)] ?? ThemeChoice.system;
  } catch (_) {
    // storage unavailable: keep the default
  }
}

Future<void> setThemeChoice(ThemeChoice c) async {
  themeChoice.value = c;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(_prefKey, c.name);
  } catch (_) {}
}

/// The palette to show. [allowed] is the admin's dark_mode switch: when off, always light.
Palette paletteFor(ThemeChoice c, Brightness platform, {required bool allowed}) {
  if (!allowed) return lightPalette;
  return switch (c) {
    ThemeChoice.light => lightPalette,
    ThemeChoice.dark => darkPalette,
    ThemeChoice.system => platform == Brightness.dark ? darkPalette : lightPalette,
  };
}

/// Screens read [AppColors] while building, so after the palette changes every
/// widget has to build again. Keeps all state (open screens, scroll, text).
void rebuildAllWidgets() {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  void visit(Element e) {
    e.markNeedsBuild();
    e.visitChildren(visit);
  }

  root.visitChildren(visit);
}

/// Runs [body] with the light palette (PDF and image exports are always light),
/// then puts the current one back and repaints anything built meanwhile.
Future<T> withLightPalette<T>(Future<T> Function() body) async {
  final prev = AppColors.current;
  if (!prev.isDark) return body();
  AppColors.current = lightPalette;
  try {
    return await body();
  } finally {
    AppColors.current = prev;
    rebuildAllWidgets();
  }
}
