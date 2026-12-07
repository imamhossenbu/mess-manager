import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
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
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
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
      title: 'খরচের তারিখ',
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
      final title = _title.text.trim().isNotEmpty ? _title.text.trim() : (_category ?? 'Shared খরচ');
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
      title: 'খরচ মুছবেন?',
      message: '${bnMoney(widget.existing!.amount)}-এর "${widget.existing!.title}" মুছে গেলে সবার ভাগ আবার হিসাব হবে।',
      cancelLabel: 'না',
      confirmLabel: 'মুছুন',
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
    const c = AppColors.shared;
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
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? c : AppColors.field, width: selected ? 1.5 : 1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'বন্ধ করুন',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(_editing ? 'Shared খরচ এডিট' : 'Shared খরচ যোগ'),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'খরচ মুছুন',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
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
              for (final (name, _) in sharedCategories)
                chip(name, _category == name, () => setState(() => _category = name)),
            ],
          ),
          const SizedBox(height: 16),
          const FieldLabel('বিবরণ'),
          TextField(
            controller: _title,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: 'যেমন: নভেম্বরের বিদ্যুৎ বিল', counterText: ''),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const FieldLabel('মোট টাকা'),
                    TextField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9০-৯.]')),
                        const BnDigitsFormatter(),
                      ],
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(
                        hintText: '০',
                        prefixText: '৳ ',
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
                    const FieldLabel('তারিখ'),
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
          const Text('কীভাবে ভাগ হবে', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          PillTabs(
            labels: const ['সমান ভাগ', 'Custom ভাগ'],
            index: _custom ? 1 : 0,
            color: AppColors.shared,
            onChanged: (i) => setState(() => _custom = i == 1),
          ),
          const SizedBox(height: 8),
          Text(
            _custom
                ? 'প্রত্যেকের ভাগ টাকায় লিখুন। যোগফল মোট টাকার সমান হতে হবে।'
                : equalUsers.isEmpty
                ? 'অন্তত একজনকে টিক দিন।'
                : amount == null
                ? 'টিক দেওয়া member-রা সমান ভাগ দেবে।'
                : 'টিক দেওয়া member-রা সমান ভাগ দেবে: ${bnMoney(total)} ÷ ${bnDigits(equalUsers.length)} = ${bnMoney(eq[equalUsers.last]!)}',
            style: const TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              children: [
                for (final m in people)
                  Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: Color(0xFFEEF1EE))),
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
                            m.active ? m.name : '${m.name} (চলে গেছে)',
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
                                FilteringTextInputFormatter.allow(RegExp(r'[0-9০-৯.]')),
                                const BnDigitsFormatter(),
                              ],
                              decoration: InputDecoration(
                                hintText: '০',
                                prefixText: '৳ ',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                semanticCounterText: '${m.name}-এর ভাগ',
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
                      const Expanded(
                        child: Text('ভাগের যোগফল', style: TextStyle(fontSize: 14, color: AppColors.muted)),
                      ),
                      Text(
                        '${bnMoney(shownSum)} / ${bnMoney(total)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: diff.abs() < 0.005 && total > 0 ? const Color(0xFF0F6B45) : AppColors.due,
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
                  ? 'ভাগের যোগফল মোট টাকার সাথে মিলছে না। আরও ${bnMoney(diff)} ভাগ করতে হবে, তারপর সেভ করা যাবে।'
                  : 'ভাগের যোগফল মোট টাকার চেয়ে ${bnMoney(-diff)} বেশি। কমিয়ে দিন, তারপর সেভ করা যাবে।',
            ),
          ],
          if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
          const SizedBox(height: 6),
          Text(bnFullDate(_date), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          decoration: const BoxDecoration(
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
                : const Text('সেভ করুন'),
          ),
        ),
      ),
    );
  }
}
