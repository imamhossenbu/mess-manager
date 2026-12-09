import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import '../summary/month_summary_screen.dart' show moneyColor;
import 'bazar_data.dart';

/// "৭ ডিসেম্বর ২০২৬, সোমবার"
String bnFullDate(DateTime d) => '${bnDayMonth(d)} ${bnDigits(d.year)}, ${weekdayFull(menuDay(d))}';

/// Manager: add a bazar, or edit/delete one ([existing]).
class AddBazarScreen extends ConsumerStatefulWidget {
  const AddBazarScreen({super.key, this.existing, this.turnUserId});
  final BazarEntry? existing;
  final String? turnUserId; // today's bazar turn, preselected for a new entry

  @override
  ConsumerState<AddBazarScreen> createState() => _AddBazarScreenState();
}

class _AddBazarScreenState extends ConsumerState<AddBazarScreen> {
  late final _amount = TextEditingController(text: widget.existing == null ? '' : _plain(widget.existing!.amount));

  static String _plain(num v) => bnDigits(v == v.roundToDouble() ? v.toInt().toString() : v.toString());
  late final _items = TextEditingController(text: widget.existing?.items ?? '');
  late DateTime _date = widget.existing?.date ?? todayBd();
  late String? _shopper = widget.existing?.shopperId ?? widget.turnUserId ?? ref.read(sessionProvider).user!.id;
  late String? _receiptPath = widget.existing?.receiptPath;
  late String? _payer = widget.existing?.paidBy; // null = the mess fund
  XFile? _newReceipt;
  Uint8List? _newReceiptBytes;
  ({num meals, num bazar, num cash})? _month;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
    _loadMonth();
  }

  @override
  void dispose() {
    _amount.dispose();
    _items.dispose();
    super.dispose();
  }

  Future<void> _loadMonth() async {
    final s = ref.read(sessionProvider);
    try {
      final t = await monthTotalsFor(s.client, s.membership!.messId, _date);
      if (mounted) setState(() => _month = t);
    } catch (_) {
      // preview is optional
    }
  }

  Future<void> _pickDate() async {
    final today = todayBd();
    final d = await showBnDatePicker(
      context,
      initial: _date,
      first: DateTime(today.year - 1),
      last: today,
      title: 'bazar.add.dateTitle'.tr(),
    );
    if (d == null || d == _date) return;
    final monthChanged = d.month != _date.month || d.year != _date.year;
    setState(() => _date = d);
    if (monthChanged) {
      setState(() => _month = null);
      await _loadMonth();
    }
  }

  Future<void> _pickReceipt(ImageSource source) async {
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 75);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        if (mounted) showSnack(context, 'bazar.add.photoTooBig'.tr(), kind: ToastKind.error);
        return;
      }
      setState(() {
        _newReceipt = f;
        _newReceiptBytes = bytes;
      });
    } catch (e) {
      if (mounted) showSnack(context, 'bazar.add.photoFailed'.tr(), kind: ToastKind.error);
    }
  }

  void _chooseReceipt() => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text('bazar.add.takePhoto'.tr()),
            onTap: () {
              Navigator.pop(c);
              _pickReceipt(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text('bazar.add.fromGallery'.tr()),
            onTap: () {
              Navigator.pop(c);
              _pickReceipt(ImageSource.gallery);
            },
          ),
          if (_newReceipt != null || _receiptPath != null)
            ListTile(
              leading: Icon(Icons.delete_outline, color: AppColors.danger),
              title: Text('bazar.add.removePhoto'.tr(), style: TextStyle(color: AppColors.danger)),
              onTap: () {
                Navigator.pop(c);
                setState(() {
                  _newReceipt = null;
                  _newReceiptBytes = null;
                  _receiptPath = null;
                });
              },
            ),
        ],
      ),
    ),
  );

  Future<void> _save() async {
    final amount = parseAmount(_amount.text);
    if (amount == null) return setState(() => _error = 'bazar.add.needAmount'.tr());
    if (_shopper == null) return setState(() => _error = 'bazar.add.needShopper'.tr());
    setState(() {
      _saving = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    final db = s.client, mess = s.membership!.messId;
    String? uploaded;
    try {
      var receipt = _receiptPath;
      if (_newReceipt != null) {
        final ext = _newReceipt!.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
        uploaded = '$mess/${DateTime.now().microsecondsSinceEpoch}.$ext';
        await db.storage
            .from('receipts')
            .uploadBinary(
              uploaded,
              _newReceiptBytes!,
              fileOptions: FileOptions(contentType: ext == 'png' ? 'image/png' : 'image/jpeg'),
            );
        receipt = uploaded;
      }
      final row = {
        'date': isoDate(_date),
        'shopper_id': _shopper,
        'amount': amount,
        'items': _items.text.trim().isEmpty ? null : _items.text.trim(),
        'receipt_url': receipt,
        'paid_by': _payer,
      };
      if (_editing) {
        await db.from('bazar_entries').update(row).eq('id', widget.existing!.id);
      } else {
        await db.from('bazar_entries').insert({...row, 'mess_id': mess});
      }
      // old receipt replaced or removed: clean it up (best effort)
      final old = widget.existing?.receiptPath;
      if (old != null && old != receipt) {
        await db.storage.from('receipts').remove([old]).then((_) {}, onError: (_) {});
      }
      ref.invalidate(homeDataProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (uploaded != null) await db.storage.from('receipts').remove([uploaded]).then((_) {}, onError: (_) {});
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showConfirmDialog(
      context,
      title: 'bazar.add.deleteTitle'.tr(),
      message: 'bazar.add.deleteMessage'.tr(namedArgs: {'amount': bnMoney(widget.existing!.amount)}),
      cancelLabel: 'bazar.add.no'.tr(),
      confirmLabel: 'bazar.add.delete'.tr(),
      danger: true,
    );
    if (ok != true) return;
    setState(() => _saving = true);
    final db = ref.read(sessionProvider).client;
    try {
      await db.from('bazar_entries').delete().eq('id', widget.existing!.id);
      final old = widget.existing!.receiptPath;
      if (old != null) await db.storage.from('receipts').remove([old]).then((_) {}, onError: (_) {});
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
    final members = ref.watch(messMembersProvider).value ?? const <MemberLite>[];
    final chips = members.where((m) => m.active || m.userId == _shopper).toList();
    final amount = parseAmount(_amount.text) ?? 0;
    final sameMonth =
        _editing && widget.existing!.date.month == _date.month && widget.existing!.date.year == _date.year;
    final preview = _month == null
        ? null
        : ratePreview(
            monthBazar: _month!.bazar,
            monthMeals: _month!.meals,
            amount: amount,
            oldAmount: sameMonth ? widget.existing!.amount : 0,
          );
    final turnName = members.where((m) => m.userId == widget.turnUserId).firstOrNull?.name;

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'bazar.add.titleEdit'.tr() : 'bazar.add.titleAdd'.tr()),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'bazar.add.deleteTooltip'.tr(),
              onPressed: _saving ? null : _delete,
              icon: Icon(Icons.delete_outline, color: AppColors.danger),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          Center(
            child: Text('bazar.add.total'.tr(), style: TextStyle(fontSize: 14, color: AppColors.muted)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                takaSign,
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w600, color: AppColors.muted),
              ),
              const SizedBox(width: 4),
              IntrinsicWidth(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 120, maxWidth: 260),
                  child: TextField(
                    controller: _amount,
                    autofocus: !_editing,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(amountChars),
                      const BnDigitsFormatter(),
                    ],
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      hintText: bnDigits(0),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text('bazar.add.who'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in chips)
                ChoiceChip(
                  label: Text(firstName(m.name)),
                  selected: _shopper == m.userId,
                  onSelected: (_) => setState(() => _shopper = m.userId),
                  showCheckmark: false,
                  labelStyle: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _shopper == m.userId ? Colors.white : AppColors.ink,
                  ),
                  selectedColor: AppColors.primary,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(color: _shopper == m.userId ? AppColors.primary : AppColors.field),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
            ],
          ),
          if (!_editing && turnName != null) ...[
            const SizedBox(height: 6),
            Text(
              'bazar.add.turnPicked'.tr(namedArgs: {'name': firstName(turnName)}),
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 18),
          Text('bazar.add.payer'.tr(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PayerChip(
                label: 'bazar.add.messFund'.tr(),
                icon: Icons.account_balance_wallet_outlined,
                selected: _payer == null,
                onTap: () => setState(() => _payer = null),
              ),
              for (final m in members.where((m) => m.active || m.userId == _payer))
                _PayerChip(
                  label: firstName(m.name),
                  selected: _payer == m.userId,
                  onTap: () => setState(() => _payer = m.userId),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _PayerInfo(
            payerName: members.where((m) => m.userId == _payer).firstOrNull?.name,
            amount: amount,
            cashBefore: _month?.cash,
            // editing a mess-fund bazar of this month: its old amount is already out of the cash
            cashAfter: _month == null
                ? null
                : _month!.cash + (sameMonth && widget.existing!.paidBy == null ? widget.existing!.amount : 0) - amount,
          ),
          const SizedBox(height: 18),
          FieldLabel('bazar.add.date'.tr()),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration: const InputDecoration(suffixIcon: Icon(Icons.calendar_today_outlined, size: 20)),
              child: Text(bnFullDate(_date), style: const TextStyle(fontSize: 16)),
            ),
          ),
          const SizedBox(height: 18),
          FieldLabel('bazar.add.items'.tr()),
          TextField(
            controller: _items,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: 'bazar.add.itemsHint'.tr(), counterText: ''),
          ),
          const SizedBox(height: 18),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'bazar.add.receipt'.tr(),
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(
                  text: 'bazar.add.optional'.tr(),
                  style: TextStyle(color: AppColors.muted),
                ),
              ],
            ),
            style: TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _ReceiptBox(
                bytes: _newReceiptBytes,
                path: _newReceipt == null ? _receiptPath : null,
                onTap: _chooseReceipt,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('bazar.add.receiptHint'.tr(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 18),
          if (preview != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(14)),
              child: preview.meals <= 0
                  ? Text(
                      'bazar.add.noMealsYet'.tr(),
                      style: TextStyle(fontSize: 14, color: AppColors.primaryDark),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Text(
                            'bazar.add.newRate'.tr(),
                            style: TextStyle(fontSize: 14, color: AppColors.primaryDark),
                          ),
                        ),
                        Text(
                          '$takaSign${bnNumber(preview.before)} → $takaSign${bnNumber(preview.after)}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
            ),
          if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: PrimaryButton(label: 'bazar.add.save'.tr(), loading: _saving, onPressed: _save),
        ),
      ),
    );
  }
}

class _PayerChip extends StatelessWidget {
  const _PayerChip({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    avatar: icon == null ? null : Icon(icon, size: 17, color: selected ? Colors.white : AppColors.primary),
    label: Text(label),
    selected: selected,
    onSelected: (_) => onTap(),
    showCheckmark: false,
    labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: selected ? Colors.white : AppColors.ink),
    selectedColor: AppColors.primary,
    backgroundColor: AppColors.surface,
    side: BorderSide(color: selected ? AppColors.primary : AppColors.field),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
  );
}

/// What saving does to the money: the mess cash goes down, or the payer gets a meal deposit.
class _PayerInfo extends StatelessWidget {
  const _PayerInfo({required this.payerName, required this.amount, this.cashBefore, this.cashAfter});
  final String? payerName; // null = the mess fund
  final num amount;
  final num? cashBefore, cashAfter;

  @override
  Widget build(BuildContext context) {
    final money = amount > 0 ? bnMoney(amount) : 'bazar.add.thisMoney'.tr();
    final fund = payerName == null;
    final ink = fund ? AppColors.body : AppColors.primaryDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: fund ? AppColors.surface : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fund ? AppColors.line : AppColors.okLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            fund
                ? 'bazar.add.fundInfo'.tr(namedArgs: {'money': money})
                : 'bazar.add.memberInfo'.tr(namedArgs: {'name': firstName(payerName!), 'money': money}),
            style: TextStyle(fontSize: 14, color: ink),
          ),
          if (fund && cashBefore != null && cashAfter != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: Text('bazar.add.messCash'.tr(), style: TextStyle(fontSize: 13, color: AppColors.muted))),
                Text(
                  '${bnMoney(cashBefore!)} → ${bnMoney(cashAfter!)}',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: moneyColor(cashAfter!)),
                ),
              ],
            ),
          ],
          if (!fund) ...[
            const SizedBox(height: 4),
            Text('bazar.add.cashUnchanged'.tr(), style: TextStyle(fontSize: 12.5, color: ink)),
          ],
        ],
      ),
    );
  }
}

/// Square thumbnail: picked bytes, an existing stored receipt, or an "add" placeholder.
class _ReceiptBox extends ConsumerWidget {
  const _ReceiptBox({required this.onTap, this.bytes, this.path});
  final Uint8List? bytes;
  final String? path;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget child;
    if (bytes != null) {
      child = Image.memory(bytes!, fit: BoxFit.cover);
    } else if (path != null) {
      child = ReceiptImage(path: path!);
    } else {
      child = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_a_photo_outlined, color: AppColors.muted),
          const SizedBox(height: 4),
          Text('bazar.add.addPhoto'.tr(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      );
    }
    return Semantics(
      button: true,
      label: bytes != null || path != null ? 'bazar.add.receiptChange'.tr() : 'bazar.add.receiptAdd'.tr(),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 84,
          height: 84,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.outline, width: 1.5),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Loads a private receipt through a short-lived signed URL (fetched once per path).
class ReceiptImage extends ConsumerStatefulWidget {
  const ReceiptImage({super.key, required this.path, this.fit = BoxFit.cover, this.bucket = 'receipts'});
  final String path;
  final String bucket;
  final BoxFit fit;

  @override
  ConsumerState<ReceiptImage> createState() => _ReceiptImageState();
}

class _ReceiptImageState extends ConsumerState<ReceiptImage> {
  late Future<String> _url = _sign();

  Future<String> _sign() =>
      ref.read(sessionProvider).client.storage.from(widget.bucket).createSignedUrl(widget.path, 3600);

  @override
  void didUpdateWidget(ReceiptImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _url = _sign();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _url,
    builder: (context, snap) {
      if (snap.hasError) return Center(child: Icon(Icons.broken_image_outlined, color: AppColors.muted));
      if (!snap.hasData) {
        return const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
      }
      return Image.network(
        snap.data!,
        fit: widget.fit,
        errorBuilder: (_, _, _) => Center(child: Icon(Icons.broken_image_outlined, color: AppColors.muted)),
      );
    },
  );
}

/// Shows typed ASCII digits as Bangla digits (same length, so the cursor stays put).
class BnDigitsFormatter extends TextInputFormatter {
  const BnDigitsFormatter();
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: bnDigits(newValue.text));
}
