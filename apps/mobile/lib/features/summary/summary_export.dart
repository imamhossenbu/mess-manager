import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../../core/theme_mode.dart';
import '../bazar/bazar_data.dart';
import '../deposit/deposit_data.dart' show Ledger;
import '../menu/menu_data.dart' show mealTimes;
import '../mess/home_data.dart';
import '../shared/shared_data.dart';
import '../deposit/deposit_screen.dart' show ledgerName;
import 'month_summary_screen.dart' show moneyColor, okGreen, rowLine, tableMoney;
import 'summary_data.dart';

/// The report is laid out wide (like a spreadsheet), not like the phone screen.
const reportWidth = 1240.0;
const _pad = 24.0;
const _rowsPerPage = 14; // member / list rows per PDF page image

// ------------------------------------------------------------------ data

/// Everything the printed report needs beyond the on-screen summary.
class ReportData {
  ReportData({
    required this.summary,
    required this.messName,
    required this.mealParts,
    required this.bazar,
    required this.shared,
  });

  final MonthSummary summary;
  final String messName;
  // user -> [breakfast, lunch, dinner, guest]
  final Map<String, List<num>> mealParts;
  final List<BazarEntry> bazar; // oldest first
  final List<SharedExpense> shared; // oldest first

  late final Map<String, String> names = {for (final m in summary.members) m.userId: m.displayName};
  String name(String id) => names[id] ?? 'summary.formerMember'.tr();
}

Future<ReportData> loadReportData(SupabaseClient db, String mess, String messName, MonthSummary s) async {
  final r = await Future.wait<dynamic>([
    db.from('meals').select('user_id, breakfast, lunch, dinner, guest').eq('month_id', s.monthId!),
    loadBazarMonth(db, mess, s.month),
    loadSharedMonth(db, mess, s.month),
  ]);
  final parts = <String, List<num>>{};
  for (final m in (r[0] as List).cast<Map>()) {
    final p = parts.putIfAbsent(m['user_id'] as String, () => [0, 0, 0, 0]);
    p[0] += (m['breakfast'] as num?) ?? 0;
    p[1] += (m['lunch'] as num?) ?? 0;
    p[2] += (m['dinner'] as num?) ?? 0;
    p[3] += (m['guest'] as num?) ?? 0;
  }
  return ReportData(
    summary: s,
    messName: messName,
    mealParts: parts,
    bazar: (r[1] as List<BazarEntry>).toList()..sort((a, b) => a.date.compareTo(b.date)),
    shared: (r[2] as List<SharedExpense>).toList()..sort((a, b) => a.date.compareTo(b.date)),
  );
}

// ------------------------------------------------------------------ output

/// Paints [child] off-screen and returns a PNG. Going through Flutter keeps Bangla
/// conjuncts shaped correctly, which PDF text drawing cannot do.
Future<Uint8List> renderImage(BuildContext context, Widget child, {double width = reportWidth}) =>
    withLightPalette(() => _renderImage(context, child, width: width));

Future<Uint8List> _renderImage(BuildContext context, Widget child, {required double width}) async {
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: -width * 3, // out of sight
      top: 0,
      width: width,
      child: MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.noScaling),
        child: RepaintBoundary(
          key: key,
          child: Theme(
            data: buildTheme(lightPalette),
            child: Material(color: Colors.white, child: child),
          ),
        ),
      ),
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  } finally {
    entry.remove();
  }
}

/// The caption shared with the report image (no Bangla in English).
String reportShareText(ReportData d) =>
    'summary.shareText'.tr(namedArgs: {'mess': d.messName, 'month': bnMonthYear(d.summary.month)});

/// The whole report as one tall image, for WhatsApp / Messenger.
Future<void> shareReportImage(BuildContext context, ReportData d, String file) async {
  // sections are built inside: their colours must come from the light palette too
  final png = await withLightPalette(
    () => renderImage(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: reportSections(d, paged: false).where((w) => w is! _PageBreak).toList(),
      ),
    ),
  );
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(png, mimeType: 'image/png')],
      fileNameOverrides: ['$file.png'],
      text: reportShareText(d),
    ),
  );
}

/// A4 landscape PDF, one image per section so nothing is cut across pages.
/// Opens the system print sheet, where "Save as PDF" downloads it.
Future<void> saveReportPdf(BuildContext context, ReportData d, String file) async {
  final images = <pw.MemoryImage?>[]; // null = start a new page
  await withLightPalette(() async {
    for (final section in reportSections(d, paged: true)) {
      if (!context.mounted) return;
      images.add(section is _PageBreak ? null : pw.MemoryImage(await renderImage(context, section)));
    }
  });
  if (!context.mounted) return;
  const format = PdfPageFormat(29.7 * PdfPageFormat.cm, 21.0 * PdfPageFormat.cm, marginAll: 20);
  final doc = pw.Document(title: file);
  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      build: (_) => [
        for (final img in images)
          if (img == null)
            pw.NewPage()
          else
            pw.Builder(
              builder: (_) {
                final w = format.availableWidth;
                final h = math.min(w * img.height! / img.width!, format.availableHeight - 20);
                return pw.Container(
                  width: w,
                  height: h,
                  child: pw.Image(img, fit: pw.BoxFit.contain),
                );
              },
            ),
      ],
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
      ),
    ),
  );
  final bytes = await doc.save();
  await Printing.layoutPdf(name: '$file.pdf', format: format, onLayout: (_) async => bytes);
}

// ------------------------------------------------------------------ layout

/// Header, member sheet, bazar list and shared list. [paged] splits long tables into
/// page-sized pieces for the PDF.
List<Widget> reportSections(ReportData d, {required bool paged}) {
  List<List<T>> chunks<T>(List<T> list) {
    if (!paged || list.length <= _rowsPerPage) return [list];
    return [
      for (var i = 0; i < list.length; i += _rowsPerPage) list.sublist(i, math.min(i + _rowsPerPage, list.length)),
    ];
  }

  final members = chunks(d.summary.members);
  final bazar = chunks(d.bazar);
  final shared = chunks(d.shared);
  return [
    _Section(child: _Header(d)),
    _Section(child: _Part('summary.partMeal'.tr(), AppColors.primary, 'summary.partMealSub'.tr())),
    for (var i = 0; i < members.length; i++)
      _Section(
        child: _MealSheet(d, members[i], title: i == 0, totals: i == members.length - 1),
      ),
    for (var i = 0; i < bazar.length; i++)
      _Section(
        child: _BazarList(d, bazar[i], title: i == 0, totals: i == bazar.length - 1),
      ),
    const _PageBreak(),
    _Section(child: _Part('summary.partShared'.tr(), AppColors.shared, 'summary.partSharedSub'.tr())),
    for (var i = 0; i < members.length; i++)
      _Section(
        child: _SharedSheet(d, members[i], title: i == 0, totals: i == members.length - 1),
      ),
    for (var i = 0; i < shared.length; i++)
      _Section(
        child: _SharedList(d, shared[i], title: i == 0, totals: i == shared.length - 1),
      ),
    for (var i = 0; i < members.length; i++) _Section(child: _TotalSheet(d, members[i], title: i == 0)),
    _Section(child: _Footnote(d)),
  ];
}

/// Marks where the PDF starts a new page; the shared image skips it.
class _PageBreak extends StatelessWidget {
  const _PageBreak();
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _Section extends StatelessWidget {
  const _Section({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(_pad, 12, _pad, 12), child: child);
}

class _Header extends StatelessWidget {
  const _Header(this.d);
  final ReportData d;

  @override
  Widget build(BuildContext context) {
    final s = d.summary;
    Widget box(Ledger l, List<(String, String, Color?)> items) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: l == Ledger.meal ? AppColors.primarySoft : AppColors.sharedSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'summary.ledgerBook'.tr(namedArgs: {'ledger': ledgerName(l)}),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: l == Ledger.meal ? AppColors.primary : AppColors.shared,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (k, v, c) in items)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(k, style: TextStyle(fontSize: 11, color: AppColors.muted)),
                      Text(
                        v,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c ?? AppColors.ink),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(d.messName, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            ),
            Text(
              'summary.headerLine'.tr(
                namedArgs: {
                  'month': bnMonthYear(s.month),
                  'status': (s.closed ? 'summary.monthClosed' : 'summary.monthOpen').tr(),
                },
              ),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 6,
              child: box(Ledger.meal, [
                ('summary.totalMeals'.tr(), bnNumber(s.totalMeals, maxDecimals: 1), null),
                ('summary.stockIn'.tr(), bnMoney(s.stockIn), null),
                ('summary.totalBazar'.tr(), bnMoney(s.bazarTotal), AppColors.due),
                ('summary.stockOut'.tr(), bnMoney(s.stockOut), null),
                ('summary.mealCost'.tr(), bnMoney(s.mealCost), AppColors.due),
                ('summary.mealRate'.tr(), '$takaSign${bnNumber(s.mealRate)}', null),
                ('summary.totalDeposit'.tr(), bnMoney(s.mealDeposits), okGreen),
                ('summary.cashLeft'.tr(), bnMoney(s.cash(Ledger.meal)), moneyColor(s.cash(Ledger.meal))),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: box(Ledger.shared, [
                ('summary.totalCost'.tr(), bnMoney(s.sharedTotal), AppColors.due),
                ('summary.totalDeposit'.tr(), bnMoney(s.sharedDeposits), okGreen),
                ('summary.cashLeft'.tr(), bnMoney(s.cash(Ledger.shared)), moneyColor(s.cash(Ledger.shared))),
              ]),
            ),
          ],
        ),
      ],
    );
  }
}

// ---- a small spreadsheet-like table

class _Col {
  const _Col(this.label, this.width, {this.left = false});
  final String label;
  final double width; // 0 = takes the rest
  final bool left;
}

class _Cell {
  const _Cell(this.text, {this.color, this.bold = false});
  final String text;
  final Color? color;
  final bool bold;
}

class _Table extends StatelessWidget {
  const _Table({required this.cols, required this.rows, this.totals, this.bands});
  final List<_Col> cols;
  final List<List<_Cell>> rows;
  final List<_Cell>? totals;
  final List<Color?>? bands; // background per column

  @override
  Widget build(BuildContext context) {
    Widget cell(int i, Widget child, {Color? bg}) {
      final c = cols[i];
      final box = Container(
        color: bg ?? bands?[i],
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        alignment: c.left ? Alignment.centerLeft : Alignment.centerRight,
        child: child,
      );
      return c.width == 0 ? Expanded(child: box) : SizedBox(width: c.width, child: box);
    }

    Widget line(List<Widget> cells, {bool top = true}) => Container(
      decoration: BoxDecoration(
        border: top ? Border(top: BorderSide(color: rowLine)) : null,
      ),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: cells),
      ),
    );

    TextStyle style(_Cell c, {double size = 13}) => TextStyle(
      fontSize: size,
      fontWeight: c.bold ? FontWeight.w700 : FontWeight.w400,
      color: c.color ?? AppColors.ink,
    );

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          line([
            for (var i = 0; i < cols.length; i++)
              cell(
                i,
                Text(
                  cols[i].label,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted),
                ),
                bg: const Color(0xFFF8FAF8),
              ),
          ], top: false),
          for (final r in rows)
            line([for (var i = 0; i < cols.length; i++) cell(i, Text(r[i].text, style: style(r[i])))]),
          if (totals != null)
            line([
              for (var i = 0; i < cols.length; i++)
                cell(i, Text(totals![i].text, style: style(totals![i], size: 13.5)), bg: const Color(0xFFF1F4F1)),
            ]),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.color});
  final String text;
  final Color? color; // default: ink

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: color ?? AppColors.ink),
    ),
  );
}

_Cell _money(num v, {bool sign = false, bool bold = false}) => _Cell(
  tableMoney(v, sign: sign),
  color: sign ? moneyColor(v.round()) : null,
  bold: bold,
);

String _meals(num v) => bnNumber(v, maxDecimals: 1);

/// A part heading with a coloured bar: "Meal হিসাব" / "Shared হিসাব".
class _Part extends StatelessWidget {
  const _Part(this.text, this.color, this.note);
  final String text, note;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      border: Border(left: BorderSide(color: color, width: 4)),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      children: [
        Text(
          text,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(note, style: TextStyle(fontSize: 13, color: AppColors.muted)),
        ),
      ],
    ),
  );
}

_Cell _final(num v, {bool bold = true}) {
  final r = v.round();
  return _Cell(
    r < 0
        ? 'summary.owes'.tr(namedArgs: {'amount': tableMoney(-v)})
        : r > 0
        ? 'summary.gets'.tr(namedArgs: {'amount': tableMoney(v)})
        : 'summary.even'.tr(),
    color: moneyColor(r),
    bold: bold,
  );
}

String _who(MemberLine m) => m.active ? m.displayName : 'summary.memberLeft'.tr(namedArgs: {'name': m.displayName});

/// Meal khata per member: meals by time, cost, deposit, owes / gets back.
class _MealSheet extends StatelessWidget {
  const _MealSheet(this.d, this.members, {required this.title, required this.totals});
  final ReportData d;
  final List<MemberLine> members;
  final bool title, totals;

  @override
  Widget build(BuildContext context) {
    const band = Color(0xFFF6FBF8);
    final all = d.summary.members;
    num part(MemberLine m, int i) => d.mealParts[m.userId]?[i] ?? 0;
    num sum(num Function(MemberLine) f) => all.fold<num>(0, (a, m) => a + f(m));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title) _Title('summary.mealTitle'.tr(), color: AppColors.primary),
        _Table(
          cols: [
            const _Col('Member', 0, left: true),
            for (final t in mealTimes) _Col(t.$2, 70),
            _Col('summary.guest'.tr(), 70),
            _Col('summary.colMeals'.tr(), 90),
            _Col('summary.colMealCost'.tr(), 110),
            _Col('summary.colDeposit'.tr(), 110),
            _Col('summary.colBalance'.tr(), 150),
          ],
          bands: [null, band, band, band, band, band, null, null, null],
          rows: [
            for (final m in members)
              [
                _Cell(_who(m), bold: true),
                for (var i = 0; i < 4; i++) _Cell(_meals(part(m, i))),
                _Cell(_meals(m.meals), bold: true),
                _money(m.mealCost),
                _money(m.mealDeposit),
                _final(m.balance(Ledger.meal)),
              ],
          ],
          totals: !totals
              ? null
              : [
                  _Cell('summary.total'.tr(), bold: true),
                  for (var i = 0; i < 4; i++) _Cell(_meals(sum((m) => part(m, i))), bold: true),
                  _Cell(_meals(sum((m) => m.meals)), bold: true),
                  _money(sum((m) => m.mealCost), bold: true),
                  _money(sum((m) => m.mealDeposit), bold: true),
                  const _Cell(''),
                ],
        ),
      ],
    );
  }
}

/// Shared khata per member: share of costs, deposit, owes / gets back.
class _SharedSheet extends StatelessWidget {
  const _SharedSheet(this.d, this.members, {required this.title, required this.totals});
  final ReportData d;
  final List<MemberLine> members;
  final bool title, totals;

  @override
  Widget build(BuildContext context) {
    final all = d.summary.members;
    num sum(num Function(MemberLine) f) => all.fold<num>(0, (a, m) => a + f(m));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title) _Title('summary.sharedTitle'.tr(), color: AppColors.shared),
        _Table(
          cols: [
            const _Col('Member', 0, left: true),
            _Col('summary.colShare'.tr(), 140),
            _Col('summary.colDeposit'.tr(), 140),
            _Col('summary.colBalance'.tr(), 170),
          ],
          rows: [
            for (final m in members)
              [
                _Cell(_who(m), bold: true),
                _money(m.sharedCost),
                _money(m.sharedDeposit),
                _final(m.balance(Ledger.shared)),
              ],
          ],
          totals: !totals
              ? null
              : [
                  _Cell('summary.total'.tr(), bold: true),
                  _money(sum((m) => m.sharedCost), bold: true),
                  _money(sum((m) => m.sharedDeposit), bold: true),
                  const _Cell(''),
                ],
        ),
      ],
    );
  }
}

/// Both khatas added up: the one amount each member settles with the manager.
class _TotalSheet extends StatelessWidget {
  const _TotalSheet(this.d, this.members, {required this.title});
  final ReportData d;
  final List<MemberLine> members;
  final bool title;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title) _Title('summary.allTitle'.tr()),
        _Table(
          cols: [
            const _Col('Member', 0, left: true),
            _Col('summary.colMealLedger'.tr(), 170),
            _Col('summary.colSharedLedger'.tr(), 170),
            _Col('summary.colAll'.tr(), 190),
          ],
          rows: [
            for (final m in members)
              [
                _Cell(_who(m), bold: true),
                _final(m.balance(Ledger.meal), bold: false),
                _final(m.balance(Ledger.shared), bold: false),
                _final(((m.balance(Ledger.meal) + m.balance(Ledger.shared)) * 100).round() / 100),
              ],
          ],
        ),
      ],
    );
  }
}

class _BazarList extends StatelessWidget {
  const _BazarList(this.d, this.items, {required this.title, required this.totals});
  final ReportData d;
  final List<BazarEntry> items;
  final bool title, totals;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title) _Title('summary.bazarTitle'.tr(), color: AppColors.primary),
        if (d.bazar.isEmpty)
          Text('summary.bazarNone'.tr(), style: TextStyle(fontSize: 13, color: AppColors.muted))
        else
          _Table(
            cols: [
              _Col('summary.colDate'.tr(), 110, left: true),
              _Col('summary.colWho'.tr(), 200, left: true),
              _Col('summary.colItems'.tr(), 0, left: true),
              _Col('summary.colPaidFrom'.tr(), 230, left: true),
              _Col('summary.colAmount'.tr(), 110),
            ],
            rows: [
              for (final b in items)
                [
                  _Cell(bnDayMonth(b.date)),
                  _Cell(d.name(b.shopperId), bold: true),
                  _Cell((b.items ?? '').trim().isEmpty ? '—' : b.items!.trim()),
                  _Cell(
                    b.paidBy == null
                        ? 'summary.messMoney'.tr()
                        : 'summary.paidByName'.tr(namedArgs: {'name': d.name(b.paidBy!)}),
                  ),
                  _money(b.amount),
                ],
            ],
            totals: !totals
                ? null
                : [
                    _Cell('summary.total'.tr(), bold: true),
                    _Cell(countLabel('summary.times', d.bazar.length), bold: true),
                    const _Cell(''),
                    const _Cell(''),
                    _money(d.summary.bazarTotal, bold: true),
                  ],
          ),
      ],
    );
  }
}

class _SharedList extends StatelessWidget {
  const _SharedList(this.d, this.items, {required this.title, required this.totals});
  final ReportData d;
  final List<SharedExpense> items;
  final bool title, totals;

  @override
  Widget build(BuildContext context) {
    String split(SharedExpense e) {
      final n = e.shares.length;
      if (e.custom) return countLabel('summary.splitCustom', n);
      final num each = e.shares.values.isEmpty ? 0 : e.shares.values.reduce(math.min);
      return '${countLabel('summary.splitEqual', n)} · ${'summary.each'.tr(namedArgs: {'amount': tableMoney(each)})}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title) _Title('summary.sharedListTitle'.tr(), color: AppColors.shared),
        if (d.shared.isEmpty)
          Text('summary.sharedNone'.tr(), style: TextStyle(fontSize: 13, color: AppColors.muted))
        else
          _Table(
            cols: [
              _Col('summary.colDate'.tr(), 110, left: true),
              _Col('summary.colExpense'.tr(), 0, left: true),
              _Col('summary.colType'.tr(), 130, left: true),
              _Col('summary.colSplit'.tr(), 260, left: true),
              _Col('summary.colAmount'.tr(), 110),
            ],
            rows: [
              for (final e in items)
                [
                  _Cell(bnDayMonth(e.date)),
                  _Cell(sharedTitleText(e), bold: true),
                  _Cell(e.category == null ? '—' : categoryLabel(e.category)),
                  _Cell(split(e)),
                  _money(e.amount),
                ],
            ],
            totals: !totals
                ? null
                : [
                    _Cell('summary.total'.tr(), bold: true),
                    const _Cell(''),
                    const _Cell(''),
                    const _Cell(''),
                    _money(d.summary.sharedTotal, bold: true),
                  ],
          ),
      ],
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.d);
  final ReportData d;

  @override
  Widget build(BuildContext context) {
    final today = todayBd();
    return Text(
      'summary.footnote'.tr(namedArgs: {'date': '${bnDayMonth(today)} ${bnDigits(today.year)}'}),
      style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.muted),
    );
  }
}
