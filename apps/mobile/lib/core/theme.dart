import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One set of app colours. [light] is the design canvas; [dark] keeps the same
/// roles with contrast checked on its dark ground (text 4.5:1, white on accents 3:1).
class Palette {
  const Palette({
    required this.brightness,
    required this.ground,
    required this.surface,
    required this.surfaceAlt,
    required this.ink,
    required this.muted,
    required this.hint,
    required this.line,
    required this.field,
    required this.primary,
    required this.primaryDark,
    required this.primarySoft,
    required this.hero,
    required this.mint,
    required this.shared,
    required this.sharedSoft,
    required this.heroShared,
    required this.due,
    required this.dueSoft,
    required this.dueInk,
    required this.dueLine,
    required this.amber,
    required this.amberSoft,
    required this.danger,
    required this.ok,
    required this.scrim,
    required this.lineSoft,
    required this.body,
    required this.outline,
    required this.track,
    required this.trackOn,
    required this.cream,
    required this.creamInk,
    required this.amberLine,
    required this.okLine,
    required this.barStrong,
    required this.chatBg,
    required this.mineBubble,
  });
  final Brightness brightness;
  final Color ground; // page background
  final Color surface; // cards, sheets, fields (white in light)
  final Color surfaceAlt; // a quieter surface: inputs on cards, chips
  final Color ink; // main text
  final Color muted; // secondary text
  final Color hint; // placeholder text, inactive icons
  final Color line; // card borders, dividers
  final Color field; // input borders, empty states
  final Color primary; // accent: buttons, links, active
  final Color primaryDark; // strong green text on [primarySoft]
  final Color primarySoft; // tinted green background
  final Color hero; // big green header cards (white text on it)
  final Color mint; // highlight on [hero]
  final Color shared; // shared khata accent
  final Color sharedSoft;
  final Color heroShared; // big blue header cards
  final Color due; // money owed, warnings
  final Color dueSoft;
  final Color dueInk; // strong orange text on [dueSoft]
  final Color dueLine; // orange border (objections)
  final Color amber; // brown text on [amberSoft]
  final Color amberSoft;
  final Color danger;
  final Color ok; // "solved", "paid" green text
  final Color scrim; // behind dialogs and sheets
  final Color lineSoft; // row dividers inside cards
  final Color body; // long body text, a little softer than ink
  final Color outline; // unchecked boxes, empty bars
  final Color track; // pill-tab track
  final Color trackOn; // the selected pill in a track
  final Color cream; // warm yellow background: guests, food, open month
  final Color creamInk; // brown text on cream
  final Color amberLine; // border of amber boxes
  final Color okLine; // border of green "settled" boxes
  final Color barStrong; // leading poll bar
  final Color chatBg; // chat wallpaper
  final Color mineBubble; // my chat bubbles

  bool get isDark => brightness == Brightness.dark;
}

const lightPalette = Palette(
  brightness: Brightness.light,
  ground: Color(0xFFF4F6F3),
  surface: Color(0xFFFFFFFF),
  surfaceAlt: Color(0xFFF8FAF8),
  ink: Color(0xFF16211C),
  muted: Color(0xFF5B6660),
  hint: Color(0xFF8A958F),
  line: Color(0xFFE3E8E4),
  field: Color(0xFFDCE2DD),
  primary: Color(0xFF0F5E4A),
  primaryDark: Color(0xFF0A4537),
  primarySoft: Color(0xFFE3F1EB),
  hero: Color(0xFF0F5E4A),
  mint: Color(0xFF7EE2B8),
  shared: Color(0xFF1E40AF),
  sharedSoft: Color(0xFFE6EDFB),
  heroShared: Color(0xFF1E40AF),
  due: Color(0xFFB4400F),
  dueSoft: Color(0xFFFCEDE4),
  dueInk: Color(0xFF8A2F08),
  dueLine: Color(0xFFF1C3A6),
  amber: Color(0xFF7A5410),
  amberSoft: Color(0xFFFFF7E8),
  danger: Color(0xFFB42318),
  ok: Color(0xFF0F6B45),
  scrim: Color(0x7316211C),
  lineSoft: Color(0xFFEEF1EE),
  body: Color(0xFF3D4A43),
  outline: Color(0xFFA9B4AD),
  track: Color(0xFFE6EAE6),
  trackOn: Color(0xFFFFFFFF),
  cream: Color(0xFFFFF4DC),
  creamInk: Color(0xFF6B4300),
  amberLine: Color(0xFFF2DEB5),
  okLine: Color(0xFFB9DCCB),
  barStrong: Color(0xFFCDEBDD),
  chatBg: Color(0xFFE9EFE8),
  mineBubble: Color(0xFFD7F2E4),
);

const darkPalette = Palette(
  brightness: Brightness.dark,
  ground: Color(0xFF0E1411),
  surface: Color(0xFF172019),
  surfaceAlt: Color(0xFF1D2721),
  ink: Color(0xFFE4EBE6),
  muted: Color(0xFF9AA7A0),
  hint: Color(0xFF6F7C75),
  line: Color(0xFF2A352F),
  field: Color(0xFF3A4740),
  primary: Color(0xFF2B9A76),
  primaryDark: Color(0xFF9FE0C4),
  primarySoft: Color(0xFF12302A),
  hero: Color(0xFF1A5C48),
  mint: Color(0xFF7EE2B8),
  shared: Color(0xFF5B86E8),
  sharedSoft: Color(0xFF17213D),
  heroShared: Color(0xFF2A4F9E),
  due: Color(0xFFD2662F),
  dueSoft: Color(0xFF3B2116),
  dueInk: Color(0xFFF2B08C),
  dueLine: Color(0xFF7A3C1E),
  amber: Color(0xFFE5C07A),
  amberSoft: Color(0xFF33290F),
  danger: Color(0xFFE5605A),
  ok: Color(0xFF6FD3A5),
  scrim: Color(0xA6000000),
  lineSoft: Color(0xFF212A25),
  body: Color(0xFFC3CEC8),
  outline: Color(0xFF56635C),
  track: Color(0xFF0B100D),
  trackOn: Color(0xFF2A352F),
  cream: Color(0xFF33290F),
  creamInk: Color(0xFFE8C27A),
  amberLine: Color(0xFF5A4618),
  okLine: Color(0xFF2D5A47),
  barStrong: Color(0xFF1F4D3D),
  chatBg: Color(0xFF0B110E),
  mineBubble: Color(0xFF1E4A3A),
);

/// The colours in use right now. [ThemeScope] switches [current] and rebuilds
/// every widget, so screens just read `AppColors.x` while building.
class AppColors {
  static Palette current = lightPalette;

  static bool get isDark => current.isDark;
  static Color get ground => current.ground;
  static Color get surface => current.surface;
  static Color get surfaceAlt => current.surfaceAlt;
  static Color get ink => current.ink;
  static Color get muted => current.muted;
  static Color get hint => current.hint;
  static Color get line => current.line;
  static Color get field => current.field;
  static Color get primary => current.primary;
  static Color get primaryDark => current.primaryDark;
  static Color get primarySoft => current.primarySoft;
  static Color get hero => current.hero;
  static Color get mint => current.mint;
  static Color get shared => current.shared;
  static Color get sharedSoft => current.sharedSoft;
  static Color get heroShared => current.heroShared;
  static Color get due => current.due;
  static Color get dueSoft => current.dueSoft;
  static Color get dueInk => current.dueInk;
  static Color get dueLine => current.dueLine;
  static Color get amber => current.amber;
  static Color get amberSoft => current.amberSoft;
  static Color get danger => current.danger;
  static Color get ok => current.ok;
  static Color get scrim => current.scrim;
  static Color get lineSoft => current.lineSoft;
  static Color get body => current.body;
  static Color get outline => current.outline;
  static Color get track => current.track;
  static Color get trackOn => current.trackOn;
  static Color get cream => current.cream;
  static Color get creamInk => current.creamInk;
  static Color get amberLine => current.amberLine;
  static Color get okLine => current.okLine;
  static Color get barStrong => current.barStrong;
  static Color get chatBg => current.chatBg;
  static Color get mineBubble => current.mineBubble;
}

/// Bangla digits and ৳ come from Anek Bangla (a digits-only subset);
/// every other character falls back to Hind Siliguri.
const kFontFamily = 'BnDigits';
const kFontFallback = ['HindSiliguri'];

/// The app theme for [p]; screens still read [AppColors], so pair this with [AppColors.current] = p.
ThemeData buildTheme([Palette p = lightPalette]) {
  final prev = AppColors.current;
  AppColors.current = p;
  try {
    return _buildTheme(p);
  } finally {
    AppColors.current = prev;
  }
}

ThemeData _buildTheme(Palette p) {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: p.brightness,
      primary: AppColors.primary,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      error: AppColors.danger,
    ),
    scaffoldBackgroundColor: AppColors.ground,
    fontFamily: kFontFamily,
    fontFamilyFallback: kFontFallback,
  );
  final text = base.textTheme.apply(bodyColor: AppColors.ink, displayColor: AppColors.ink);
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );
  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.ground,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 19),
      systemOverlayStyle: p.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      border: border(AppColors.field),
      enabledBorder: border(AppColors.field),
      focusedBorder: border(AppColors.primary, 1.5),
      errorBorder: border(AppColors.danger),
      focusedErrorBorder: border(AppColors.danger, 1.5),
      labelStyle: TextStyle(color: AppColors.muted),
      hintStyle: TextStyle(color: AppColors.hint),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 17),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink,
        minimumSize: const Size.fromHeight(50),
        side: BorderSide(color: AppColors.field),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        textStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.line),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: AppColors.scrim,
      showDragHandle: true,
      dragHandleColor: AppColors.field,
      dragHandleSize: Size(40, 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      side: BorderSide(color: p.isDark ? AppColors.field : const Color(0xFFA9B4AD), width: 1.6),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? AppColors.primary : AppColors.surface,
      ),
      checkColor: const WidgetStatePropertyAll(Colors.white),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : AppColors.hint,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? AppColors.primary : AppColors.surfaceAlt,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? AppColors.primary : AppColors.field,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: AppColors.primary,
      circularTrackColor: Colors.transparent,
    ),
    dividerTheme: DividerThemeData(color: AppColors.line, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(
      iconColor: AppColors.ink,
      textColor: AppColors.ink,
      titleTextStyle: text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
      minVerticalPadding: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      elevation: 2,
      highlightElevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      extendedTextStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: TextStyle(color: AppColors.ground, fontSize: 13),
    ),
  );
}
