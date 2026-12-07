import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../meals/meal_data.dart';
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'bazar_data.dart';

const bnWeekFull = ['শনিবার', 'রবিবার', 'সোমবার', 'মঙ্গলবার', 'বুধবার', 'বৃহস্পতিবার', 'শুক্রবার'];

/// "৭ ডিসেম্বর ২০২৬, সোমবার"
String bnFullDate(DateTime d) => '${bnDayMonth(d)} ${bnDigits(d.year)}, ${bnWeekFull[menuDay(d)]}';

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
  late bool _paidBySelf = widget.existing?.paidBySelf ?? false;
  XFile? _newReceipt;
  Uint8List? _newReceiptBytes;
  ({num meals, num bazar})? _month;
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
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(today.year - 1),
      lastDate: today,
      helpText: 'বাজারের তারিখ',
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
        if (mounted) showSnack(context, 'ছবিটা ৫ MB-এর বেশি বড়। ছোট ছবি দিন।');
        return;
      }
      setState(() {
        _newReceipt = f;
        _newReceiptBytes = bytes;
      });
    } catch (e) {
      if (mounted) showSnack(context, 'ছবি নেওয়া যায়নি');
    }
  }

  void _chooseReceipt() => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('ছবি তুলুন'),
            onTap: () {
              Navigator.pop(c);
              _pickReceipt(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Gallery থেকে নিন'),
            onTap: () {
              Navigator.pop(c);
              _pickReceipt(ImageSource.gallery);
            },
          ),
          if (_newReceipt != null || _receiptPath != null)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppColors.danger),
              title: const Text('ছবি সরান', style: TextStyle(color: AppColors.danger)),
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
    if (amount == null) return setState(() => _error = 'সঠিক টাকার পরিমাণ লিখুন');
    if (_shopper == null) return setState(() => _error = 'কে বাজার করেছে বেছে নিন');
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
        'paid_by_self': _paidBySelf,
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('বাজার মুছবেন?'),
        content: Text('${bnMoney(widget.existing!.amount)}-এর এই বাজার মুছে গেলে meal rate আবার হিসাব হবে।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('মুছুন', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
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
        title: Text(_editing ? 'বাজার এডিট করুন' : 'বাজার যোগ করুন'),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'বাজার মুছুন',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          const Center(
            child: Text('মোট টাকা', style: TextStyle(fontSize: 14, color: AppColors.muted)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text(
                '৳',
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
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9০-৯.]')),
                      const BnDigitsFormatter(),
                    ],
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w700),
                    decoration: const InputDecoration(
                      hintText: '০',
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
          const Text('কে বাজার করেছে', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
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
                  backgroundColor: Colors.white,
                  side: BorderSide(color: _shopper == m.userId ? AppColors.primary : AppColors.field),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
            ],
          ),
          if (!_editing && turnName != null) ...[
            const SizedBox(height: 6),
            Text(
              'আজকের পালা অনুযায়ী ${firstName(turnName)} নিজে থেকেই বাছাই হয়ে আছে',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 12),
          _SelfPaidCard(
            value: _paidBySelf,
            shopperName: chips.where((m) => m.userId == _shopper).firstOrNull?.name,
            amount: amount,
            onChanged: (v) => setState(() => _paidBySelf = v),
          ),
          const SizedBox(height: 18),
          const FieldLabel('তারিখ'),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration: const InputDecoration(suffixIcon: Icon(Icons.calendar_today_outlined, size: 20)),
              child: Text(bnFullDate(_date), style: const TextStyle(fontSize: 16)),
            ),
          ),
          const SizedBox(height: 18),
          const FieldLabel('কী কী কেনা হয়েছে'),
          TextField(
            controller: _items,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'যেমন: চাল ৫ কেজি, ডিম ২ ডজন, পেঁয়াজ', counterText: ''),
          ),
          const SizedBox(height: 18),
          const Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'রশিদের ছবি ',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(
                  text: '(ঐচ্ছিক)',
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
          const Text('চাইলে দিন, না দিলেও বাজার সেভ হবে', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 18),
          if (preview != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(14)),
              child: preview.meals <= 0
                  ? const Text(
                      'এই মাসে মিল যোগ হলে meal rate হিসাব হবে',
                      style: TextStyle(fontSize: 14, color: AppColors.primaryDark),
                    )
                  : Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'সেভ করলে নতুন meal rate',
                            style: TextStyle(fontSize: 14, color: AppColors.primaryDark),
                          ),
                        ),
                        Text(
                          '৳${bnNumber(preview.before)} → ৳${bnNumber(preview.after)}',
                          style: const TextStyle(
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
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: PrimaryButton(label: 'সেভ করুন', loading: _saving, onPressed: _save),
        ),
      ),
    );
  }
}

/// "Paid from own pocket" switch: the amount then counts as the shopper's meal deposit.
class _SelfPaidCard extends StatelessWidget {
  const _SelfPaidCard({required this.value, required this.shopperName, required this.amount, required this.onChanged});
  final bool value;
  final String? shopperName;
  final num amount;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final who = shopperName == null ? 'যে বাজার করেছে তার' : '${firstName(shopperName!)}-এর';
    final money = amount > 0 ? bnMoney(amount) : 'এই টাকা';
    return Material(
      color: value ? AppColors.primarySoft : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: value ? AppColors.primary : AppColors.line),
      ),
      child: SwitchListTile(
        value: value,
        onChanged: onChanged,
        activeThumbColor: AppColors.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('নিজের টাকায় বাজার করেছে', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        subtitle: Text(
          value ? '$money $who Meal deposit-এ জমা হবে' : 'Mess-এর টাকায় বাজার হলে বন্ধ রাখুন',
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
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
      child = const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_a_photo_outlined, color: AppColors.muted),
          SizedBox(height: 4),
          Text('ছবি দিন', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      );
    }
    return Semantics(
      button: true,
      label: bytes != null || path != null ? 'রশিদের ছবি বদলান' : 'রশিদের ছবি দিন',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 84,
          height: 84,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFA9B4AD), width: 1.5),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Loads a private receipt through a short-lived signed URL (fetched once per path).
class ReceiptImage extends ConsumerStatefulWidget {
  const ReceiptImage({super.key, required this.path, this.fit = BoxFit.cover});
  final String path;
  final BoxFit fit;

  @override
  ConsumerState<ReceiptImage> createState() => _ReceiptImageState();
}

class _ReceiptImageState extends ConsumerState<ReceiptImage> {
  late Future<String> _url = _sign();

  Future<String> _sign() =>
      ref.read(sessionProvider).client.storage.from('receipts').createSignedUrl(widget.path, 3600);

  @override
  void didUpdateWidget(ReceiptImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _url = _sign();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _url,
    builder: (context, snap) {
      if (snap.hasError) return const Center(child: Icon(Icons.broken_image_outlined, color: AppColors.muted));
      if (!snap.hasData) {
        return const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
      }
      return Image.network(
        snap.data!,
        fit: widget.fit,
        errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined, color: AppColors.muted)),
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
