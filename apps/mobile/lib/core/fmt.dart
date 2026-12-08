import 'package:easy_localization/easy_localization.dart';

import 'language.dart';

const _bnDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];

bool get _english => appLanguage.value == AppLanguage.en;

/// "12,450.5" -> "১২,৪৫০.৫" (unchanged in English)
String bnDigits(Object value) => _english
    ? value.toString()
    : value.toString().replaceAllMapped(RegExp(r'[0-9]'), (m) => _bnDigits[int.parse(m[0]!)]);

/// Number with lakh grouping: 125000 -> "১,২৫,০০০" ("1,25,000" in English)
String bnNumber(num value, {int maxDecimals = 2}) {
  final pattern = maxDecimals == 0 ? '#,##,##0' : '#,##,##0.${'#' * maxDecimals}';
  return bnDigits(NumberFormat(pattern, 'en_IN').format(value));
}

/// The taka sign, for text fields that show it apart from the number.
const takaSign = '৳';

/// Characters an amount field accepts: Latin or Bangla digits and a dot.
final amountChars = RegExp(r'[0-9০-৯.]');

/// Taka with sign: 120 -> "৳১২০" ("৳120" in English), -850 -> "−৳৮৫০"; withPlus adds "+" for positives.
String bnMoney(num value, {bool withPlus = false}) {
  final abs = bnNumber(value.abs());
  if (value < 0) return '−৳$abs';
  if (withPlus && value > 0) return '+৳$abs';
  return '৳$abs';
}

String _month(DateTime d) => 'common.month.${d.month}'.tr();

/// DateTime(2026, 12) -> "ডিসেম্বর ২০২৬"
String bnMonthYear(DateTime d) => '${_month(d)} ${bnDigits(d.year)}';

/// "1.4.2" < "1.10.0" aware comparison. Returns negative if a < b.
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.split('+').first.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// DateTime(2026, 12, 7) -> "৭ ডিসেম্বর"
String bnDayMonth(DateTime d) => '${bnDigits(d.day)} ${_month(d)}';

/// "আজ" / "কাল" / "৯ ডিসেম্বর" relative to [today] (dates without time).
String bnRelativeDay(DateTime d, DateTime today) {
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  if (diff == 0) return 'common.today'.tr();
  if (diff == 1) return 'common.tomorrow'.tr();
  return bnDayMonth(d);
}

/// "তানভীর" -> "তানভীরের", "নাঈমা" -> "নাঈমার"; "Rahim" -> "Rahim's" in English.
String bnPossessiveName(String name) {
  if (name.isEmpty) return name;
  if (_english) return "$name's";
  const vowels = 'ািীুূৃেৈোৌ';
  return vowels.contains(name[name.length - 1]) ? '$nameর' : '$nameের';
}

/// Saturday-first weekday names (index = menuDay: 0 = Saturday).
String weekdayShort(int index) => 'common.weekday.short.$index'.tr();
String weekdayFull(int index) => 'common.weekday.full.$index'.tr();

/// "common.meals" with a count: "১২ মিল" / "1 meal" / "2 meals". The count is
/// formatted here so neither language shows the other's digits.
String countLabel(String key, num count) => key.plural(count, args: [bnNumber(count)]);

const _vowelSigns = {0x09BE, 0x09BF, 0x09C0, 0x09C1, 0x09C2, 0x09C3, 0x09C7, 0x09C8, 0x09CB, 0x09CC};

bool _bnLetter(int c) => c >= 0x0980 && c <= 0x09FF && !(c >= 0x09E6 && c <= 0x09EF);

/// Adds the Bangla possessive: "সাকিব" -> "সাকিবের", "রাজু" -> "রাজুর", "২০২৬" / "Fahim" -> "-এর".
/// In English: "Fahim's".
String bnPossessive(String word) {
  if (word.isEmpty) return word;
  if (_english) return "$word's";
  final last = word.runes.last;
  if (_vowelSigns.contains(last) || (last >= 0x0985 && last <= 0x0994)) return '$wordর';
  if (_bnLetter(last)) return '$wordের';
  return '$word-এর';
}

/// "সাকিব" -> "সাকিবকে", "Fahim" -> "Fahim-কে"; unchanged in English.
String bnObject(String word) {
  if (_english) return word;
  return word.isNotEmpty && _bnLetter(word.runes.last) ? '$wordকে' : '$word-কে';
}
