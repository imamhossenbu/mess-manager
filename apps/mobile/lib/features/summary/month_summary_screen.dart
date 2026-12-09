import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../bazar/add_bazar_screen.dart' show BnDigitsFormatter;
import '../bazar/bazar_data.dart' show parseAmount;
import '../deposit/deposit_data.dart' show Ledger;
import '../deposit/deposit_screen.dart' show ledgerColor, ledgerName, ledgerSoft;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'summary_data.dart';
import 'summary_export.dart';

Color get okGreen => AppColors.ok;
Color get rowLine => AppColors.lineSoft;

String monthName(DateTime m) => bnMonthYear(m).split(' ').first;

Color moneyColor(num v) => v > 0 ? okGreen : (v < 0 ? AppColors.due : AppColors.ink);

/// Whole-taka figure for tight table cells: 2694.68 -> "২,৬৯৫"
String tableMoney(num v, {bool sign = false}) {
  final s = bnNumber(v.abs().round(), maxDecimals: 0);
  if (v.round() < 0) return '−$s';
  return sign && v.round() > 0 ? '+$s' : s;
}

/// The mess's month: leftover stock and meal cost, the cash, and every member's line.
/// Managers also set the leftover stock, close the month and reopen it.
class MonthSummaryScreen extends ConsumerStatefulWidget {
  const MonthSummaryScreen({super.key, this.initial = Ledger.meal, this.month});
  final Ledger initial;
  final DateTime? month;

  @override
  ConsumerState<MonthSummaryScreen> createState() => _MonthSummaryScreenState();
}

class _MonthSummaryScreenState extends ConsumerState<MonthSummaryScreen> {
  late Ledger _ledger = widget.initial;
  late DateTime _month = widget.month ?? DateTime(todayBd().year, todayBd().month);
  MonthSummary? _data;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final d = await loadMonthSummary(s.client, s.membership!.messId, _month);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _shiftMonth(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _data = null;
    });
    _load();
  }

  Future<void> _editStock(MonthSummary d, {required bool opening}) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StockSheet(summary: d, opening: opening),
    );
    if (changed != true || !mounted) return;
    showSnack(context, 'summary.stockFixed'.tr());
    ref.invalidate(homeDataProvider);
    await _load();
  }

  Future<void> _setClosed(MonthSummary d, bool close) async {
    final next = DateTime(d.month.year, d.month.month + 1);
    final ok = await showConfirmDialog(
      context,
      title: (close ? 'summary.closeTitle' : 'summary.reopenTitle').tr(namedArgs: {'month': monthName(d.month)}),
      message: close ? 'summary.closeMsg'.tr(namedArgs: {'next': monthName(next)}) : 'summary.reopenMsg'.tr(),
      confirmLabel: (close ? 'summary.closeConfirm' : 'summary.reopenConfirm').tr(),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await closeMonth(ref.read(sessionProvider).client, d.monthId!, close: close);
      if (!mounted) return;
      showSnack(
        context,
        close
            ? 'summary.closedSnack'.tr(namedArgs: {'month': monthName(d.month), 'next': monthName(next)})
            : 'summary.reopenedSnack'.tr(),
      );
      ref.invalidate(homeDataProvider);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export(MonthSummary d, {required bool pdf}) async {
    setState(() => _busy = true);
    try {
      final s = ref.read(sessionProvider);
      final report = await loadReportData(s.client, s.membership!.messId, s.membership!.messName, d);
      if (!mounted) return;
      final file = 'mess-summary-${d.month.year}-${d.month.month.toString().padLeft(2, '0')}';
      if (pdf) {
        await saveReportPdf(context, report, file);
      } else {
        await shareReportImage(context, report, file);
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homeDataProvider, (prev, next) {
      if (prev?.isLoading == false && next.isLoading) _load();
    });
    final isManager = ref.watch(sessionProvider).membership!.isManager;
    final exportOn = ref.watch(sessionProvider).config?.feature('pdf') ?? true;
    final today = todayBd();
    final isCurrent = _month == DateTime(today.year, today.month);
    final d = _data;

    return Scaffold(
      appBar: AppBar(title: Text('summary.title'.tr())),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(bnMonthYear(_month), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                if (d != null && d.exists) _StatusChip(closed: d.closed),
                IconButton(
                  tooltip: 'common.prevMonth'.tr(),
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  tooltip: 'common.nextMonth'.tr(),
                  onPressed: isCurrent ? null : () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: PillTabs(
              labels: [
                'summary.ledgerBook'.tr(namedArgs: {'ledger': ledgerName(Ledger.meal)}),
                'summary.ledgerBook'.tr(namedArgs: {'ledger': ledgerName(Ledger.shared)}),
              ],
              index: _ledger.index,
              color: ledgerColor(_ledger),
              onChanged: (i) => setState(() => _ledger = Ledger.values[i]),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                children: [
                  if (_error != null) ...[
                    MessageBox(_error!),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: Text('summary.retry'.tr())),
                  ] else if (d == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (!d.exists)
                    _NoMonth(month: _month)
                  else
                    ..._body(d, isManager: isManager),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: d == null || !d.exists || (!exportOn && !isManager)
          ? null
          : _BottomBar(
              busy: _busy,
              export: exportOn,
              onPdf: () => _export(d, pdf: true),
              onShare: () => _export(d, pdf: false),
              closeLabel: !isManager
                  ? null
                  : d.closed
                  ? 'summary.reopenBtn'.tr(namedArgs: {'month': monthName(d.month)})
                  : 'summary.closeBtn'.tr(namedArgs: {'next': monthName(DateTime(d.month.year, d.month.month + 1))}),
              closed: d.closed,
              onClose: () => _setClosed(d, !d.closed),
            ),
    );
  }

  List<Widget> _body(MonthSummary d, {required bool isManager}) {
    final l = _ledger;
    final prev = DateTime(d.month.year, d.month.month - 1);
    final next = DateTime(d.month.year, d.month.month + 1);
    final canEdit = isManager && !d.closed;
    final cash = d.cash(l);

    return [
      if (l == Ledger.meal) ...[
        _Box(
          children: [
            _StockRow(
              label: 'summary.stockIn'.tr(),
              note: d.stockInManual
                  ? 'summary.stockInManual'.tr()
                  : d.hasPrevMonth
                  ? 'summary.stockInAuto'.tr(namedArgs: {'month': monthName(prev)})
                  : 'summary.stockInFirst'.tr(),
              value: '+ ${bnMoney(d.stockIn)}',
              color: AppColors.creamInk,
              onTap: canEdit ? () => _editStock(d, opening: true) : null,
            ),
            _SumRow('summary.monthBazar'.tr(), '+ ${bnMoney(d.bazarTotal)}', AppColors.ink),
            _StockRow(
              label: 'summary.stockOut'.tr(),
              note: 'summary.stockOutNote'.tr(namedArgs: {'month': monthName(next)}),
              value: '− ${bnMoney(d.stockOut)}',
              color: AppColors.due,
              onTap: canEdit ? () => _editStock(d, opening: false) : null,
            ),
            Container(
              color: ledgerSoft(l),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'summary.mealCost'.tr(),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ledgerColor(l)),
                    ),
                  ),
                  Text(bnMoney(d.mealCost), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _Stat('summary.totalMeals'.tr(), bnNumber(d.totalMeals, maxDecimals: 1))),
            const SizedBox(width: 8),
            Expanded(child: _Stat('summary.mealRate'.tr(), '$takaSign${bnNumber(d.mealRate)}')),
          ],
        ),
        const SizedBox(height: 16),
      ],
      Text('summary.cashTitle'.tr(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      _Box(
        children: [
          _SumRow('summary.depositsRow'.tr(), bnMoney(d.cashDeposits(l)), okGreen),
          _SumRow(
            (l == Ledger.meal ? 'summary.fundBazarRow' : 'summary.sharedRow').tr(),
            bnMoney(d.cashSpent(l)),
            AppColors.due,
          ),
          Container(
            color: ledgerSoft(l),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'summary.cashLeft'.tr(),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ledgerColor(l)),
                      ),
                      Text('summary.cashLeftNote'.tr(), style: TextStyle(fontSize: 12, color: AppColors.body)),
                    ],
                  ),
                ),
                Text(
                  bnMoney(cash),
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: moneyColor(cash)),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Text('summary.byMember'.tr(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      MemberTable(members: d.members, ledger: l),
      const SizedBox(height: 14),
      Text(
        (isManager ? 'summary.footManager' : 'summary.footMember').tr(),
        style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted),
      ),
    ];
  }
}

/// A leftover-stock line: tap to edit (managers, open month).
class _StockRow extends StatelessWidget {
  const _StockRow({required this.label, required this.note, required this.value, required this.color, this.onTap});
  final String label, note, value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cream,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.creamInk),
                    ),
                    Text(note, style: TextStyle(fontSize: 12, color: AppColors.creamInk)),
                  ],
                ),
              ),
              Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                Icon(Icons.edit_outlined, size: 16, color: AppColors.creamInk, semanticLabel: 'summary.edit'.tr()),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.closed});
  final bool closed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: closed ? AppColors.primarySoft : AppColors.cream,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (closed) ...[Icon(Icons.lock_outline, size: 13, color: AppColors.primary), const SizedBox(width: 4)],
          Text(
            (closed ? 'summary.statusClosed' : 'summary.statusOpen').tr(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: closed ? AppColors.primary : AppColors.amber,
            ),
          ),
        ],
      ),
    );
  }
}

class _NoMonth extends StatelessWidget {
  const _NoMonth({required this.month});
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 50),
      child: Column(
        children: [
          Icon(Icons.event_note_outlined, size: 40, color: AppColors.muted),
          const SizedBox(height: 10),
          Text(
            'summary.noMonth'.tr(namedArgs: {'month': bnMonthYear(month)}),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: rowLine),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SumRow extends StatelessWidget {
  const _SumRow(this.label, this.value, this.color);
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Member | জমা | খরচ | পাবে/দেবে — used on screen and in the shared image/PDF.
class MemberTable extends StatelessWidget {
  const MemberTable({super.key, required this.members, required this.ledger});
  final List<MemberLine> members;
  final Ledger ledger;

  @override
  Widget build(BuildContext context) {
    const widths = [68.0, 68.0, 78.0];
    Widget row(List<Widget> cells, {Color? bg, bool top = true}) => Container(
      decoration: BoxDecoration(
        color: bg,
        border: top ? Border(top: BorderSide(color: rowLine)) : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(child: cells[0]),
          for (var i = 1; i < cells.length; i++)
            SizedBox(
              width: widths[i - 1],
              child: Align(alignment: Alignment.centerRight, child: cells[i]),
            ),
        ],
      ),
    );
    final head = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          row(
            [
              Text('Member', style: head),
              Text('summary.colDeposit'.tr(), style: head),
              Text('summary.colCost'.tr(), style: head),
              Text('summary.colBalanceShort'.tr(), style: head),
            ],
            bg: AppColors.surfaceAlt,
            top: false,
          ),
          if (members.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('summary.tableEmpty'.tr(), style: TextStyle(fontSize: 14, color: AppColors.muted)),
            ),
          for (final m in members)
            row([
              Text(
                m.active ? m.displayName : 'summary.memberLeft'.tr(namedArgs: {'name': m.displayName}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: m.active ? AppColors.ink : AppColors.muted,
                ),
              ),
              Text(tableMoney(m.deposit(ledger)), style: const TextStyle(fontSize: 14)),
              Text(tableMoney(m.cost(ledger)), style: const TextStyle(fontSize: 14)),
              Text(
                tableMoney(m.balance(ledger), sign: true),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: moneyColor(m.balance(ledger).round()),
                ),
              ),
            ]),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.busy,
    this.export = true,
    required this.onPdf,
    required this.onShare,
    required this.closeLabel,
    required this.closed,
    required this.onClose,
  });
  final bool busy, closed, export;
  final VoidCallback onPdf, onShare, onClose;
  final String? closeLabel; // null for members

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.ground,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (export)
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: busy ? null : onPdf,
                      icon: const Icon(Icons.download_rounded, size: 20),
                      label: const Text('PDF Download'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : onShare,
                      icon: const Icon(Icons.share_outlined, size: 20),
                      label: const Text('Share'),
                    ),
                  ),
                ],
              ),
              if (closeLabel != null) ...[
                if (export) const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: closed ? AppColors.surface : AppColors.ink,
                    foregroundColor: closed ? AppColors.ink : AppColors.surface,
                    side: closed ? BorderSide(color: AppColors.field) : null,
                  ),
                  onPressed: busy ? null : onClose,
                  icon: Icon(closed ? Icons.lock_open_rounded : Icons.lock_outline_rounded, size: 20),
                  label: Text(closeLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Manager types the leftover stock: what came from last month ([opening]) or what goes to the next.
class _StockSheet extends ConsumerStatefulWidget {
  const _StockSheet({required this.summary, required this.opening});
  final MonthSummary summary;
  final bool opening;

  @override
  ConsumerState<_StockSheet> createState() => _StockSheetState();
}

class _StockSheetState extends ConsumerState<_StockSheet> {
  late final num _start = widget.opening ? widget.summary.stockIn : widget.summary.stockOut;
  late final _amount = TextEditingController(text: _start == 0 ? '' : bnDigits(_plain(_start)));
  bool _saving = false;
  String? _error;

  static String _plain(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save({bool auto = false}) async {
    final s = widget.summary;
    num value = 0;
    if (!auto) {
      final raw = _amount.text.trim();
      final a = raw.isEmpty ? 0 : parseAmount(raw);
      if (a == null) {
        setState(() => _error = 'summary.amountError'.tr());
        return;
      }
      value = a;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await setStock(
        ref.read(sessionProvider).client,
        s,
        // editing the stock out keeps the stock in as it is (typed by hand or automatic)
        stockIn: widget.opening ? (auto ? null : value) : (s.stockInManual ? s.stockIn : null),
        stockOut: widget.opening ? s.stockOut : value,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final prev = DateTime(s.month.year, s.month.month - 1);
    final next = DateTime(s.month.year, s.month.month + 1);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                (widget.opening ? 'summary.stockIn' : 'summary.stockOut').tr(),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                widget.opening
                    ? 'summary.stockSheetInNote'.tr(namedArgs: {'month': monthName(prev)})
                    : 'summary.stockSheetOutNote'.tr(namedArgs: {'month': monthName(next)}),
                style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(amountChars), const BnDigitsFormatter()],
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: bnDigits(0),
                  prefixText: '$takaSign ',
                  prefixStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.muted),
                ),
              ),
              if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text((_saving ? 'summary.saving' : 'summary.save').tr()),
              ),
              if (widget.opening && s.stockInManual) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _saving ? null : () => _save(auto: true),
                  child: Text('summary.autoStock'.tr(namedArgs: {'month': monthName(prev)})),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
