import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../deposit/deposit_data.dart';
import '../deposit/deposit_screen.dart' show depositMeta, depositNoteText, ledgerColor, ledgerName;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import '../shared/shared_data.dart';
import '../summary/month_summary_screen.dart';
import 'balance_data.dart';

Color get _okGreen => AppColors.ok;
Color get _dueText => AppColors.dueInk;
Color get _rowLine => AppColors.lineSoft;

/// Hero card colours and words for a balance: pay (orange), get back (green) or settled.
({Color bg, Color border, Color fg, Color ink, String caption}) balanceTone(num v) {
  if (v < 0) {
    return (
      bg: AppColors.dueSoft,
      border: AppColors.dueLine,
      fg: AppColors.due,
      ink: _dueText,
      caption: 'balance.caption.owe'.tr(),
    );
  }
  if (v > 0) {
    return (
      bg: AppColors.primarySoft,
      border: AppColors.okLine,
      fg: _okGreen,
      ink: _okGreen,
      caption: 'balance.caption.get'.tr(),
    );
  }
  return (bg: AppColors.surface, border: AppColors.line, fg: AppColors.ink, ink: AppColors.muted, caption: 'balance.caption.even'.tr());
}

/// "৳১৫,০০০ ÷ ৫ জন" for an equal split, "৳২,০০০-এর Custom ভাগ" otherwise.
String shareBasis(SharedExpense e) =>
    e.custom
        ? 'balance.shareCustom'.tr(namedArgs: {'amount': bnMoney(e.amount)})
        : 'balance.shareEqual'.tr(namedArgs: {'amount': bnMoney(e.amount), 'count': bnDigits(e.shares.length)});

/// The signed-in person's own account: what they owe or get back in each khata, and why.
class MyBalanceScreen extends ConsumerStatefulWidget {
  const MyBalanceScreen({super.key, this.initial = Ledger.meal});
  final Ledger initial;

  @override
  ConsumerState<MyBalanceScreen> createState() => _MyBalanceScreenState();
}

class _MyBalanceScreenState extends ConsumerState<MyBalanceScreen> {
  late Ledger _ledger = widget.initial;
  DateTime _month = DateTime(todayBd().year, todayBd().month);
  MyBalance? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final b = await loadMyBalance(s.client, s.membership!.messId, s.user!.id, _month);
      if (mounted) setState(() => _data = b);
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

  @override
  Widget build(BuildContext context) {
    // refresh when something changes elsewhere (a new deposit, bazar or meal)
    ref.listen(homeDataProvider, (prev, next) {
      if (prev?.isLoading == false && next.isLoading) _load();
    });
    final isManager = ref.watch(sessionProvider).membership!.isManager;
    final today = todayBd();
    final isCurrent = _month == DateTime(today.year, today.month);
    final monthName = bnMonthYear(_month).split(' ').first;

    return Scaffold(
      appBar: AppBar(title: Text('balance.title'.tr(namedArgs: {'month': monthName}))),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: PillTabs(
              labels: ['balance.tabMeal'.tr(), 'balance.tabShared'.tr()],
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
                    OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
                  ] else if (_data == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    ..._body(_data!, isCurrent: isCurrent, isManager: isManager),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _body(MyBalance b, {required bool isCurrent, required bool isManager}) {
    final meal = _ledger == Ledger.meal;
    final balance = meal ? b.mealBalance : b.sharedBalance;
    final t = balanceTone(balance);
    final when = isCurrent ? 'balance.whenNow'.tr() : 'balance.whenMonth'.tr(namedArgs: {'month': bnMonthYear(_month)});

    final lines = meal
        ? [
            _Line('balance.line.totalMeals'.tr(), bnNumber(b.meals, maxDecimals: 1)),
            _Line('balance.line.mealRate'.tr(), bnMoney(b.mealRate)),
            _Line(
              'balance.line.mealCost'.tr(namedArgs: {'meals': bnNumber(b.meals, maxDecimals: 1), 'rate': bnNumber(b.mealRate)}),
              bnMoney(-b.mealCost),
              tone: b.mealCost > 0 ? _Tone.neg : _Tone.plain,
            ),
            _Line(
              'balance.line.deposit'.tr(),
              bnMoney(b.mealDeposit, withPlus: true),
              tone: b.mealDeposit > 0 ? _Tone.pos : _Tone.plain,
            ),
            _Line('balance.line.net'.tr(), bnMoney(balance, withPlus: true), tone: _Tone.total, value: balance),
          ]
        : [
            _Line('balance.line.sharedCost'.tr(), bnMoney(-b.sharedCost), tone: b.sharedCost > 0 ? _Tone.neg : _Tone.plain),
            _Line(
              'balance.line.deposit'.tr(),
              bnMoney(b.sharedDeposit, withPlus: true),
              tone: b.sharedDeposit > 0 ? _Tone.pos : _Tone.plain,
            ),
            _Line('balance.line.net'.tr(), bnMoney(balance, withPlus: true), tone: _Tone.total, value: balance),
          ];

    final deposits = b.deposits.where((d) => d.ledger == _ledger).toList();

    return [
      // hero: how much to pay / get back
      Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 16),
        decoration: BoxDecoration(
          color: t.bg,
          border: Border.all(color: t.border),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('balance.hero'.tr(namedArgs: {'when': when, 'caption': t.caption}), style: TextStyle(fontSize: 14, color: t.ink)),
                ),
                IconButton(
                  tooltip: 'balance.prevMonth'.tr(),
                  color: t.ink,
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  tooltip: 'balance.nextMonth'.tr(),
                  color: t.ink,
                  disabledColor: t.ink.withValues(alpha: .3),
                  onPressed: isCurrent ? null : () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            Text(
              bnMoney(balance.abs()),
              style: TextStyle(fontSize: 34, height: 1.1, fontWeight: FontWeight.w700, color: t.fg),
            ),
            const SizedBox(height: 6),
            Text(
              (meal ? 'balance.sub.meal' : 'balance.sub.shared').tr(),
              style: TextStyle(fontSize: 13, color: t.ink),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _Box(children: [for (final l in lines) _LineRow(l)]),
      if (!meal) ...[
        const SizedBox(height: 16),
        _Title('balance.whereShare'.tr()),
        const SizedBox(height: 8),
        if (b.shared.isEmpty)
          _Empty('balance.noShared'.tr(namedArgs: {'when': when}))
        else
          _Box(
            children: [
              for (final e in b.shared)
                _Item(
                  icon: categoryIcon(e.category),
                  color: AppColors.shared,
                  title: sharedTitleText(e),
                  sub: '${bnDayMonth(e.date)} · ${shareBasis(e)}',
                  amount: bnMoney(e.shares[_me] ?? 0),
                ),
            ],
          ),
      ],
      const SizedBox(height: 16),
      _Title((meal ? 'balance.myDeposit' : 'balance.mySharedDeposit').tr()),
      const SizedBox(height: 8),
      if (deposits.isEmpty)
        _Empty('balance.noDeposit'.tr(namedArgs: {'when': when, 'ledger': ledgerName(_ledger)}))
      else
        _Box(
          children: [
            for (final d in deposits)
              _Item(
                icon: d.fromBazar ? Icons.shopping_bag_outlined : Icons.account_balance_wallet_outlined,
                color: ledgerColor(_ledger),
                title: d.fromBazar ? depositNoteText(d) : 'balance.ledgerDeposit'.tr(namedArgs: {'ledger': ledgerName(_ledger)}),
                sub: depositMeta(d),
                amount: bnMoney(d.amount),
              ),
          ],
        ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MonthSummaryScreen(initial: _ledger, month: _month),
          ),
        ),
        icon: const Icon(Icons.summarize_outlined, size: 20),
        label: Text('balance.viewSummary'.tr()),
      ),
      const SizedBox(height: 14),
      Text(
        (isManager ? 'balance.noteManager' : 'balance.noteMember').tr(),
        style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted),
      ),
    ];
  }

  String get _me => ref.read(sessionProvider).user!.id;
}

enum _Tone { plain, neg, pos, total }

class _Line {
  const _Line(this.label, this.text, {this.tone = _Tone.plain, this.value = 0});
  final String label;
  final String text;
  final _Tone tone;
  final num value; // only for the total row's colour
}

class _LineRow extends StatelessWidget {
  const _LineRow(this.l);
  final _Line l;

  @override
  Widget build(BuildContext context) {
    final total = l.tone == _Tone.total;
    final fg = switch (l.tone) {
      _Tone.neg => AppColors.due,
      _Tone.pos => _okGreen,
      _Tone.total => l.value < 0 ? AppColors.due : (l.value > 0 ? _okGreen : AppColors.ink),
      _Tone.plain => AppColors.ink,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l.label,
              style: TextStyle(
                fontSize: 15,
                color: total ? AppColors.ink : AppColors.muted,
                fontWeight: total ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            l.text,
            style: TextStyle(fontSize: 15, fontWeight: total ? FontWeight.w700 : FontWeight.w600, color: fg),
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
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: _rowLine),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.icon, required this.color, required this.title, required this.sub, required this.amount});
  final IconData icon;
  final Color color;
  final String title, sub, amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(amount, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600));
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(text, style: TextStyle(fontSize: 14, color: AppColors.muted)),
    );
  }
}
