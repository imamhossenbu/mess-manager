import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../bazar/add_bazar_screen.dart' show BnDigitsFormatter, bnFullDate;
import '../bazar/bazar_data.dart' show parseAmount;
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'shared_data.dart';

/// Manager: add a shared cost (rent, bills, buya…) and split it, or edit/delete one.
class AddSharedScreen extends ConsumerStatefulWidget {
  const AddSharedScreen({super.key, this.existing});
  final SharedExpense? existing;

  @override
  ConsumerState<AddSharedScreen> createState() => _AddSharedScreenState();
}

class _AddSharedScreenState extends ConsumerState<AddSharedScreen> {
  late String? _category = widget.existing?.category ?? sharedCategories.first.$1;
  late final _title = TextEditingController(
    text: widget.existing == null ? '' : sharedTitleForEdit(widget.existing!.title, widget.existing!.category),
  );
  late final _amount = TextEditingController(
    text: widget.existing == null ? '' : bnDigits(_plain(widget.existing!.amount)),
  );
  late DateTime _date = widget.existing?.date ?? todayBd();
  late bool _custom = widget.existing?.custom ?? false;
  Set<String>? _checked; // equal split: who shares; null until members load
  final _customCtl = <String, TextEditingController>{};
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;
  static String _plain(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
    if (!_editing) _loadDefaultSplit();
  }

  /// New costs start with the mess's default split (set in Settings).
  Future<void> _loadDefaultSplit() async {
    final s = ref.read(sessionProvider);
    try {
      final row = await s.client.from('messes').select('default_split').eq('id', s.membership!.messId).single();
      if (mounted && row['default_split'] == 'custom') setState(() => _custom = true);
    } catch (_) {} // stays on equal split
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    for (final c in _customCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(String user) => _customCtl.putIfAbsent(user, () {
    final v = widget.existing?.custom == true ? widget.existing!.shares[user] : null;
    final c = TextEditingController(text: v == null ? '' : bnDigits(_plain(v)));
    c.addListener(() => setState(() {}));
    return c;
  });

  Future<void> _pickDate() async {
    final today = todayBd();
    final d = await showBnDatePicker(
      context,
      initial: _date,
      first: DateTime(today.year - 1),
      last: today,
      title: 'shared.add.dateTitle'.tr(),
      color: AppColors.shared,
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save(List<MemberLite> people, num amount) async {
    final me = ref.read(sessionProvider);
    final equalUsers = [
      for (final m in people)
        if (_checked!.contains(m.userId)) m.userId,
    ];
    final custom = {for (final m in people) m.userId: parseAmount(_ctl(m.userId).text) ?? 0};
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final title = sharedTitleToSave(_title.text, _category);
      await saveSharedExpense(
        me.client,
        mess: me.membership!.messId,
        id: widget.existing?.id,
        date: _date,
        title: title,
        category: _category,
        amount: amount,
        custom: _custom,
        equalUsers: equalUsers,
        customShares: custom,
      );
      ref.invalidate(homeDataProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showConfirmDialog(
      context,
      title: 'shared.add.deleteTitle'.tr(),
      message: 'shared.add.deleteMessage'.tr(
        namedArgs: {'amount': bnMoney(widget.existing!.amount), 'title': sharedTitleText(widget.existing!)},
      ),
      cancelLabel: 'shared.add.no'.tr(),
      confirmLabel: 'shared.add.delete'.tr(),
      danger: true,
    );
    if (ok != true) return;
    setState(() => _saving = true);
    try {
      await ref.read(sessionProvider).client.from('shared_expenses').delete().eq('id', widget.existing!.id);
      ref.invalidate(homeDataProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.shared;
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final old = widget.existing?.shares ?? const <String, num>{};
    final people = members.where((m) => m.active || old.containsKey(m.userId)).toList();
    _checked ??= members.isEmpty
        ? null
        : (_editing && !widget.existing!.custom
              ? old.keys.toSet()
              : {
                  for (final m in people)
                    if (m.active) m.userId,
                });
    final checked = _checked ?? const <String>{};
    final amount = parseAmount(_amount.text);
    final equalUsers = [
      for (final m in people)
        if (checked.contains(m.userId)) m.userId,
    ];
    final eq = equalShares(amount ?? 0, equalUsers);
    final customSum = sharesSum([for (final m in people) parseAmount(_ctl(m.userId).text) ?? 0]);
    final total = amount ?? 0;
    final shownSum = _custom ? customSum : (equalUsers.isEmpty ? 0 : total);
    final diff = total - shownSum;
    final canSave =
        amount != null && (_custom ? (diff.abs() < 0.005 && customSum > 0) : equalUsers.isNotEmpty) && !_saving;

    Widget chip(String label, bool selected, VoidCallback onTap) => ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: selected ? c : AppColors.ink),
      selectedColor: AppColors.sharedSoft,
      backgroundColor: AppColors.surface,
      side: BorderSide(color: selected ? c : AppColors.field, width: selected ? 1.5 : 1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'shared.add.close'.tr(),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(_editing ? 'shared.add.titleEdit'.tr() : 'shared.add.titleAdd'.tr()),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'shared.add.deleteTooltip'.tr(),
              onPressed: _saving ? null : _delete,
              icon: Icon(Icons.delete_outline, color: AppColors.danger),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (id, labelKey, _) in sharedCategories)
                chip(labelKey.tr(), _category == id, () => setState(() => _category = id)),
            ],
          ),
          const SizedBox(height: 16),
          FieldLabel('shared.add.description'.tr()),
          TextField(
            controller: _title,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: 'shared.add.descriptionHint'.tr(), counterText: ''),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FieldLabel('shared.add.total'.tr()),
                    TextField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(amountChars),
                        const BnDigitsFormatter(),
                      ],
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        hintText: bnDigits(0),
                        prefixText: '$takaSign ',
                        prefixStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FieldLabel('shared.add.date'.tr()),
                    InkWell(
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(12),
                      child: InputDecorator(
                        decoration: const InputDecoration(suffixIcon: Icon(Icons.calendar_today_outlined, size: 18)),
                        child: Text(bnDayMonth(_date), style: const TextStyle(fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text('shared.add.howSplit'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          PillTabs(
            labels: ['shared.split.equal'.tr(), 'settings.split.custom'.tr()],
            index: _custom ? 1 : 0,
            color: AppColors.shared,
            onChanged: (i) => setState(() => _custom = i == 1),
          ),
          const SizedBox(height: 8),
          Text(
            _custom
                ? 'shared.add.customHint'.tr()
                : equalUsers.isEmpty
                ? 'shared.add.tickOne'.tr()
                : amount == null
                ? 'shared.add.equalNoAmount'.tr()
                : 'shared.add.equalWithAmount'.tr(
                    namedArgs: {
                      'total': bnMoney(total),
                      'n': bnDigits(equalUsers.length),
                      'each': bnMoney(eq[equalUsers.last]!),
                    },
                  ),
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              children: [
                for (final m in people)
                  Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
                    ),
                    child: Row(
                      children: [
                        if (!_custom)
                          Checkbox(
                            value: checked.contains(m.userId),
                            activeColor: c,
                            onChanged: (v) =>
                                setState(() => v == true ? _checked!.add(m.userId) : _checked!.remove(m.userId)),
                          )
                        else
                          const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            m.active ? m.name : 'shared.add.left'.tr(namedArgs: {'name': m.name}),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: _custom || checked.contains(m.userId) ? AppColors.ink : AppColors.muted,
                            ),
                          ),
                        ),
                        if (!_custom)
                          Text(
                            eq[m.userId] == null ? '—' : bnMoney(eq[m.userId]!),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          )
                        else
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _ctl(m.userId),
                              textAlign: TextAlign.end,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(amountChars),
                                const BnDigitsFormatter(),
                              ],
                              decoration: InputDecoration(
                                hintText: bnDigits(0),
                                prefixText: '$takaSign ',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                semanticCounterText: 'shared.add.shareOf'.tr(namedArgs: {'name': m.name}),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('shared.add.sum'.tr(), style: TextStyle(fontSize: 14, color: AppColors.muted)),
                      ),
                      Text(
                        '${bnMoney(shownSum)} / ${bnMoney(total)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: diff.abs() < 0.005 && total > 0 ? AppColors.ok : AppColors.due,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_custom && amount != null && diff.abs() >= 0.005) ...[
            const SizedBox(height: 12),
            MessageBox(
              diff > 0
                  ? 'shared.add.short'.tr(namedArgs: {'amount': bnMoney(diff)})
                  : 'shared.add.over'.tr(namedArgs: {'amount': bnMoney(-diff)}),
            ),
          ],
          if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
          const SizedBox(height: 6),
          Text(bnFullDate(_date), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c,
              disabledBackgroundColor: const Color(0xFF9AA5C4),
              disabledForegroundColor: Colors.white,
            ),
            onPressed: canSave ? () => _save(people, amount) : null,
            child: _saving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                  )
                : Text('shared.add.save'.tr()),
          ),
        ),
      ),
    );
  }
}
