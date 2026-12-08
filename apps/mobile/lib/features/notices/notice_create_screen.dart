import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../bazar/add_bazar_screen.dart' show ReceiptImage, bnFullDate;
import '../mess/home_data.dart';
import '../session/session_controller.dart';
import 'notices_data.dart';

/// "সবসময়" / "আজ পর্যন্ত" / "কাল পর্যন্ত" / "শুক্রবার পর্যন্ত" / "২০ ডিসেম্বর পর্যন্ত"
String showUntil(DateTime? lastDay, DateTime today) {
  if (lastDay == null) return 'notices.until.always'.tr();
  final diff = lastDay.difference(today).inDays;
  // "Until today" / "Until Friday": the relative words are lower case mid-sentence in English
  final day = switch (diff) {
    0 => 'common.today'.tr().toLowerCase(),
    1 => 'common.tomorrow'.tr().toLowerCase(),
    > 1 && < 7 => weekdayFull(menuDay(lastDay)),
    _ => bnDayMonth(lastDay),
  };
  return 'notices.until.day'.tr(namedArgs: {'day': day});
}

/// Manager writes or edits a notice: kind, title, details, optional photo, pin, push and
/// how long it stays on the board.
class NoticeCreateScreen extends ConsumerStatefulWidget {
  const NoticeCreateScreen({super.key, this.existing});
  final Notice? existing;

  @override
  ConsumerState<NoticeCreateScreen> createState() => _NoticeCreateScreenState();
}

class _NoticeCreateScreenState extends ConsumerState<NoticeCreateScreen> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late final _body = TextEditingController(text: widget.existing?.body);
  late NoticeKind _kind = widget.existing?.kind ?? NoticeKind.general;
  late bool _pin = widget.existing?.pinned ?? false;
  late bool _push = widget.existing?.push ?? true;
  late DateTime? _lastDay = widget.existing?.lastDay;
  late String? _keepImage = widget.existing?.imagePath;
  Uint8List? _newImage;
  bool _png = false;
  bool _saving = false;
  String? _error;

  final _noFocus = FocusNode(skipTraversal: true);

  bool get _editing => widget.existing != null;

  /// Parks focus on an empty node so closing a sheet doesn't pop the keyboard back up.
  void _dropFocus() => FocusScope.of(context).requestFocus(_noFocus);

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _noFocus.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 75);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        if (mounted) showSnack(context, 'notices.photoTooBig'.tr(), kind: ToastKind.error);
        return;
      }
      setState(() {
        _newImage = bytes;
        _png = f.name.toLowerCase().endsWith('.png');
      });
    } catch (_) {
      if (mounted) showSnack(context, 'notices.photoFail'.tr(), kind: ToastKind.error);
    }
  }

  void _chooseImage() {
    _dropFocus();
    showModalBottomSheet(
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
                _pickImage(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text('bazar.add.fromGallery'.tr()),
              onTap: () {
                Navigator.pop(c);
                _pickImage(ImageSource.gallery);
              },
            ),
            if (_newImage != null || _keepImage != null)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.danger),
                title: Text('notices.removePhoto'.tr(), style: TextStyle(color: AppColors.danger)),
                onTap: () {
                  Navigator.pop(c);
                  setState(() {
                    _newImage = null;
                    _keepImage = null;
                  });
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseUntil() async {
    _dropFocus();
    final today = todayBd();
    final daysToFriday = (DateTime.friday - today.weekday + 7) % 7;
    final monthEnd = DateTime(today.year, today.month + 1, 0);
    final presets = <(String, DateTime?)>[
      (showUntil(null, today), null),
      (showUntil(today, today), today),
      (showUntil(today.add(const Duration(days: 1)), today), today.add(const Duration(days: 1))),
      if (daysToFriday > 1)
        (showUntil(today.add(Duration(days: daysToFriday)), today), today.add(Duration(days: daysToFriday))),
      (countLabel('common.days', 7), today.add(const Duration(days: 6))),
      ('notices.until.monthEnd'.tr(), monthEnd),
    ];
    final picked = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, day) in presets)
                ListTile(
                  visualDensity: VisualDensity.compact,
                  title: Text(label),
                  subtitle: day == null ? null : Text(bnFullDate(day)),
                  trailing: day == _lastDay ? Icon(Icons.check_rounded, color: AppColors.primary) : null,
                  onTap: () => Navigator.pop(c, day ?? 'forever'),
                ),
              ListTile(
                leading: const Icon(Icons.calendar_month_outlined),
                title: Text('common.pickDate'.tr()),
                onTap: () => Navigator.pop(c, 'pick'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || picked == null) return;
    if (picked == 'forever') return setState(() => _lastDay = null);
    if (picked is DateTime) return setState(() => _lastDay = picked);
    final d = await showBnDatePicker(
      context,
      initial: _lastDay ?? today,
      first: today,
      last: DateTime(today.year + 1, today.month, today.day),
      title: 'notices.until.pickTitle'.tr(),
    );
    if (d != null) setState(() => _lastDay = d);
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return setState(() => _error = 'notices.titleRequired'.tr());
    setState(() {
      _saving = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      await saveNotice(
        s.client,
        mess: s.membership!.messId,
        existing: widget.existing,
        kind: _kind,
        title: _title.text,
        body: _body.text,
        pinned: _pin,
        push: _push,
        lastDay: _lastDay,
        keepImage: _keepImage,
        newImage: _newImage,
        png: _png,
      );
      if (mounted) {
        showSnack(context, _editing ? 'notices.edited'.tr() : 'notices.posted'.tr());
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = todayBd();
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'notices.editTitle'.tr() : 'notices.newNotice'.tr())),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          FieldLabel('notices.type'.tr()),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in NoticeKind.values)
                _KindOption(kind: k, selected: k == _kind, onTap: () => setState(() => _kind = k)),
            ],
          ),
          const SizedBox(height: 16),
          FieldLabel('notices.titleLabel'.tr()),
          TextField(
            controller: _title,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: 'notices.titleHint'.tr(), counterText: ''),
          ),
          const SizedBox(height: 16),
          FieldLabel('notices.details'.tr()),
          TextField(
            controller: _body,
            minLines: 4,
            maxLines: 10,
            maxLength: 4000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: 'notices.detailsHint'.tr(), counterText: ''),
          ),
          const SizedBox(height: 16),
          FieldLabel('notices.photoLabel'.tr()),
          _ImageBox(newImage: _newImage, keepImage: _keepImage, onTap: _chooseImage),
          const SizedBox(height: 16),
          _Box(
            children: [
              SwitchListTile(
                value: _pin,
                onChanged: (v) => setState(() => _pin = v),
                title: Text('notices.pin'.tr()),
                subtitle: Text('notices.pinSub'.tr()),
              ),
              if (!_editing) ...[
                Divider(height: 1, color: AppColors.line),
                SwitchListTile(
                  value: _push,
                  onChanged: (v) => setState(() => _push = v),
                  title: Text('notices.push'.tr()),
                  subtitle: Text('notices.pushSub'.tr()),
                ),
              ],
              Divider(height: 1, color: AppColors.line),
              ListTile(
                onTap: _chooseUntil,
                title: Text('notices.howLong'.tr()),
                subtitle: Text('notices.howLongSub'.tr()),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      showUntil(_lastDay, today),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.primary),
                    ),
                    Icon(Icons.arrow_drop_down_rounded, color: AppColors.primary),
                  ],
                ),
              ),
            ],
          ),
          if (_error != null) ...[const SizedBox(height: 14), MessageBox(_error!)],
          const SizedBox(height: 20),
          PrimaryButton(
            label: _editing ? 'notices.save'.tr() : 'notices.submit'.tr(),
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _KindOption extends StatelessWidget {
  const _KindOption({required this.kind, required this.selected, required this.onTap});
  final NoticeKind kind;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final urgent = kind == NoticeKind.urgent;
    final border = selected ? (urgent ? AppColors.due : AppColors.primary) : AppColors.field;
    final bg = selected ? (urgent ? AppColors.dueSoft : AppColors.primarySoft) : AppColors.surface;
    final fg = selected ? (urgent ? AppColors.dueInk : AppColors.primaryDark) : AppColors.ink;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            kind.label,
            style: TextStyle(fontSize: 15, fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: fg),
          ),
        ),
      ),
    );
  }
}

class _ImageBox extends StatelessWidget {
  const _ImageBox({required this.newImage, required this.keepImage, required this.onTap});
  final Uint8List? newImage;
  final String? keepImage;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final has = newImage != null || keepImage != null;
    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.field),
      ),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: has ? 180 : 64,
          width: double.infinity,
          child: newImage != null
              ? Image.memory(newImage!, fit: BoxFit.cover)
              : keepImage != null
              ? ReceiptImage(path: keepImage!, bucket: 'notice-images')
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_photo_alternate_outlined, color: AppColors.primary),
                    SizedBox(width: 8),
                    Text(
                      'notices.addPhoto'.tr(),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.primary),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: AppColors.line),
    ),
    child: Column(children: children),
  );
}
