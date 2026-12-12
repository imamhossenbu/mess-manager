import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/list_filter.dart';
import '../entry/entry_data.dart' show EntryType;
import '../entry/entry_detail_screen.dart' show openEntryDetail;
import '../bazar/add_bazar_screen.dart' show BnDigitsFormatter, bnFullDate;
import '../bazar/bazar_data.dart' show parseAmount;
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'deposit_data.dart';

Color ledgerColor(Ledger l) => l == Ledger.meal ? AppColors.primary : AppColors.shared;
/// Background of a ledger's big header card (white text on it).
Color ledgerHero(Ledger l) => l == Ledger.meal ? AppColors.hero : AppColors.heroShared;
Color ledgerSoft(Ledger l) => l == Ledger.meal ? AppColors.primarySoft : AppColors.sharedSoft;
String ledgerName(Ledger l) => l == Ledger.meal ? 'Meal' : 'Shared';

/// What a deposit's note column shows: the fixed line for one that came from a bazar, else what was typed.
String depositNoteText(Deposit d) => d.fromBazar ? 'deposit.selfPaidNote'.tr() : (d.note ?? '');

/// "৬ ডিসেম্বর · bKash"
String depositMeta(Deposit d) {
  if (d.fromBazar) return '${bnDayMonth(d.date)} · ${depositNoteText(d)}';
  final m = methodLabel(d.method);
  final base = m.isEmpty ? bnDayMonth(d.date) : '${bnDayMonth(d.date)} · $m';
  final note = (d.note ?? '').trim();
  return note.isEmpty ? base : '$base · $note';
}

/// Meal and shared deposits for a month. Managers add/edit/delete; members only view.
class DepositScreen extends ConsumerStatefulWidget {
  const DepositScreen({super.key, this.initial = Ledger.meal});
  final Ledger initial;

  @override
  ConsumerState<DepositScreen> createState() => _DepositScreenState();
}

class _DepositScreenState extends ConsumerState<DepositScreen> {
  late Ledger _ledger = widget.initial;
  DateTime _month = DateTime(todayBd().year, todayBd().month);
  List<Deposit>? _all;
  String? _error;
  String? _person;
  DateTime? _day;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final s = ref.read(sessionProvider);
    try {
      final list = await loadDeposits(s.client, s.membership!.messId, _month);
      if (mounted) setState(() => _all = list);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _shiftMonth(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _all = null;
      _day = null;
    });
    _load();
  }

  Future<void> _openForm([Deposit? existing]) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (_) => DepositForm(ledger: existing?.ledger ?? _ledger, existing: existing),
    );
    if (result == null) return;
    if (mounted) showSnack(context, result);
    ref.invalidate(homeDataProvider);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final isManager = ref.watch(sessionProvider).membership!.isManager;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final names = {for (final m in members) m.userId: m.name};
    final c = ledgerColor(_ledger);
    final ledgerList = _all?.where((d) => d.ledger == _ledger).toList();
    final filtered = _person != null || _day != null;
    final list = ledgerList
        ?.where((d) => (_person == null || d.userId == _person) && (_day == null || d.date == _day))
        .toList();
    final today = todayBd();
    final isCurrent = _month == DateTime(today.year, today.month);

    return Scaffold(
      appBar: AppBar(title: const Text('Deposit')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: PillTabs(
              labels: const ['Meal deposit', 'Shared deposit'],
              index: _ledger.index,
              color: ledgerColor(_ledger),
              onChanged: (i) => setState(() => _ledger = Ledger.values[i]),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(messMembersProvider);
                await _load();
              },
              child: ListView(
                padding: EdgeInsets.fromLTRB(18, 0, 18, isManager ? 100 : 24),
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 6, 14),
                    decoration: BoxDecoration(color: ledgerHero(_ledger), borderRadius: BorderRadius.circular(18)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'deposit.heroTotal'.tr(
                                  namedArgs: {'ledger': ledgerName(_ledger), 'month': 'common.month.${_month.month}'.tr()},
                                ),
                                style: const TextStyle(fontSize: 14, color: Colors.white),
                              ),
                            ),
                            IconButton(
                              tooltip: 'common.prevMonth'.tr(),
                              color: Colors.white,
                              onPressed: () => _shiftMonth(-1),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            IconButton(
                              tooltip: 'common.nextMonth'.tr(),
                              color: Colors.white,
                              disabledColor: Colors.white38,
                              onPressed: isCurrent ? null : () => _shiftMonth(1),
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                        Text(
                          ledgerList == null ? '…' : bnMoney(depositTotal(ledgerList)),
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _ledger == Ledger.meal
                              ? 'deposit.heroMeal'.tr()
                              : 'deposit.heroShared'.tr(),
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isCurrent ? 'deposit.thisMonth'.tr() : 'deposit.ofMonth'.tr(namedArgs: {'month': bnMonthYear(_month)}),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  ListFilterBar(
                    members: members,
                    month: _month,
                    personId: _person,
                    date: _day,
                    color: c,
                    onPerson: (v) => setState(() => _person = v),
                    onDate: (v) => setState(() => _day = v),
                  ),
                  if (filtered && list != null) FilterSummary(count: list.length, total: depositTotal(list)),
                  const SizedBox(height: 10),
                  if (_error != null) ...[
                    MessageBox(_error!),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: Text('gate.retry'.tr())),
                  ] else if (list == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 50),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 30),
                      child: Column(
                        children: [
                          Icon(Icons.account_balance_wallet_outlined, size: 40, color: AppColors.muted),
                          const SizedBox(height: 10),
                          Text(
                            filtered
                                ? 'filter.empty'.tr()
                                : isManager
                                ? 'deposit.emptyManager'.tr(namedArgs: {'ledger': ledgerName(_ledger)})
                                : 'deposit.empty'.tr(namedArgs: {'ledger': ledgerName(_ledger)}),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15, color: AppColors.muted),
                          ),
                        ],
                      ),
                    )
                  else
                    Material(
                      color: AppColors.surface,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: AppColors.line),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < list.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: AppColors.lineSoft),
                            _DepositRow(
                              deposit: list[i],
                              name: names[list[i].userId] ?? 'deposit.someone'.tr(),
                              // a deposit from a self-paid bazar is discussed (and fixed) on that bazar
                              onTap: () async {
                                final d = list[i];
                                final changed = d.fromBazar
                                    ? await openEntryDetail(context, EntryType.bazar, d.bazarId!)
                                    : await openEntryDetail(context, EntryType.deposit, d.id);
                                if (changed) await _load();
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: isManager
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: c),
                  onPressed: () => _openForm(),
                  icon: const Icon(Icons.add_rounded),
                  label: Text('deposit.addButton'.tr(namedArgs: {'ledger': ledgerName(_ledger)})),
                ),
              ),
            )
          : null,
    );
  }
}

class _DepositRow extends StatelessWidget {
  const _DepositRow({required this.deposit, required this.name, this.onTap});
  final Deposit deposit;
  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = ledgerColor(deposit.ledger);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: ledgerSoft(deposit.ledger),
              child: Text(
                initialOf(name),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(
                    depositMeta(deposit),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(bnMoney(deposit.amount), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

/// Bottom-sheet form to add or edit a deposit. Pops a snack message on success.
class DepositForm extends ConsumerStatefulWidget {
  const DepositForm({super.key, required this.ledger, this.existing});
  final Ledger ledger;
  final Deposit? existing;

  @override
  ConsumerState<DepositForm> createState() => _DepositFormState();
}

class _DepositFormState extends ConsumerState<DepositForm> {
  late final _amount = TextEditingController(
    text: widget.existing == null ? '' : bnDigits(_plain(widget.existing!.amount)),
  );
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late String? _user = widget.existing?.userId;
  late String? _method = widget.existing == null ? 'cash' : widget.existing!.method;
  late DateTime _date = widget.existing?.date ?? todayBd();
  bool _saving = false;
  String? _error;

  static String _plain(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  bool get _editing => widget.existing != null;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = todayBd();
    final d = await showBnDatePicker(
      context,
      initial: _date,
      first: DateTime(today.year - 1),
      last: today,
      title: 'deposit.dateTitle'.tr(),
      color: ledgerColor(widget.ledger),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    final amount = parseAmount(_amount.text);
    if (_user == null) {
      return setState(() => _error = 'deposit.needUser'.tr());
    }
    if (amount == null) {
      return setState(() => _error = 'deposit.needAmount'.tr());
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      await saveDeposit(
        s.client,
        mess: s.membership!.messId,
        id: widget.existing?.id,
        userId: _user!,
        ledger: widget.ledger,
        amount: amount,
        date: _date,
        method: _method,
        note: _note.text,
      );
      if (mounted) {
        Navigator.of(context).pop(_editing ? 'deposit.updated'.tr() : 'deposit.added'.tr());
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showConfirmDialog(
      context,
      title: 'deposit.deleteTitle'.tr(),
      message: 'deposit.deleteMessage'.tr(namedArgs: {'amount': bnMoney(widget.existing!.amount)}),
      cancelLabel: 'deposit.no'.tr(),
      confirmLabel: 'deposit.delete'.tr(),
      danger: true,
    );
    if (ok != true) return;
    setState(() => _saving = true);
    try {
      await ref.read(sessionProvider).client.from('deposits').delete().eq('id', widget.existing!.id);
      if (mounted) Navigator.of(context).pop('deposit.deleted'.tr());
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ledgerColor(widget.ledger), soft = ledgerSoft(widget.ledger);
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final chips = members.where((m) => m.active || m.userId == _user).toList();

    Widget choice(String label, bool selected, VoidCallback onTap) => ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: selected ? c : AppColors.ink),
      selectedColor: soft,
      backgroundColor: AppColors.surface,
      side: BorderSide(color: selected ? c : AppColors.field, width: selected ? 1.5 : 1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _editing
                          ? 'deposit.formEdit'.tr(namedArgs: {'ledger': ledgerName(widget.ledger)})
                          : 'deposit.formAdd'.tr(namedArgs: {'ledger': ledgerName(widget.ledger)}),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (_editing)
                    IconButton(
                      tooltip: 'deposit.deleteTooltip'.tr(),
                      onPressed: _saving ? null : _delete,
                      icon: Icon(Icons.delete_outline, color: AppColors.danger),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              FieldLabel('deposit.who'.tr()),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in chips)
                    choice(firstName(m.name), _user == m.userId, () => setState(() => _user = m.userId)),
                ],
              ),
              const SizedBox(height: 14),
              FieldLabel('deposit.amount'.tr()),
              TextField(
                controller: _amount,
                autofocus: false,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(amountChars), const BnDigitsFormatter()],
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: bnDigits(0),
                  prefixText: '$takaSign ',
                  prefixStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.muted),
                ),
              ),
              const SizedBox(height: 14),
              FieldLabel('deposit.how'.tr()),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in depositMethods)
                    choice(methodLabel(m), _method == m, () => setState(() => _method = m)),
                ],
              ),
              const SizedBox(height: 14),
              FieldLabel('deposit.date'.tr()),
              InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: const InputDecoration(suffixIcon: Icon(Icons.calendar_today_outlined, size: 20)),
                  child: Text(bnFullDate(_date), style: const TextStyle(fontSize: 16)),
                ),
              ),
              const SizedBox(height: 14),
              FieldLabel((_method ?? 'cash') == 'cash' ? 'deposit.noteCash'.tr() : 'deposit.noteTx'.tr()),
              TextField(
                controller: _note,
                maxLength: 60,
                decoration: InputDecoration(
                  hintText: (_method ?? 'cash') == 'cash' ? 'deposit.noteHintCash'.tr() : 'deposit.noteHintTx'.tr(),
                  counterText: '',
                ),
              ),
              if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : Text('deposit.save'.tr()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
