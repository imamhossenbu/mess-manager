import 'package:intl/intl.dart';

const _bnDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];

/// "12,450.5" -> "১২,৪৫০.৫"
String bnDigits(Object value) =>
    value.toString().replaceAllMapped(RegExp(r'[0-9]'), (m) => _bnDigits[int.parse(m[0]!)]);

/// Bangla number with lakh grouping: 125000 -> "১,২৫,০০০"
String bnNumber(num value, {int maxDecimals = 2}) {
  final pattern = maxDecimals == 0 ? '#,##,##0' : '#,##,##0.${'#' * maxDecimals}';
  return bnDigits(NumberFormat(pattern, 'en_IN').format(value));
}

/// Taka with sign: 120 -> "৳১২০", -850 -> "−৳৮৫০"; withPlus adds "+" for positives.
String bnMoney(num value, {bool withPlus = false}) {
  final abs = bnNumber(value.abs());
  if (value < 0) return '−৳$abs';
  if (withPlus && value > 0) return '+৳$abs';
  return '৳$abs';
}

const _bnMonths = [
  'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
  'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
];

/// DateTime(2026, 12) -> "ডিসেম্বর ২০২৬"
String bnMonthYear(DateTime d) => '${_bnMonths[d.month - 1]} ${bnDigits(d.year)}';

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
