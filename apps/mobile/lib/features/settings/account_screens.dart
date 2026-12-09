import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../../core/language.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/avatar.dart';
import '../../widgets/common.dart';
import '../members/members_screen.dart';
import '../mess/home_data.dart' show homeDataProvider;
import '../session/session_controller.dart';
import 'settings_data.dart';

/// The word the person types to confirm deleting the account: only the current language's word.
String get deleteConfirmWord => 'settings.delete.word'.tr();

bool deleteWordMatches(String typed) {
  final word = deleteConfirmWord;
  return appLanguage.value == AppLanguage.en ? typed.trim().toLowerCase() == word.toLowerCase() : typed.trim() == word;
}

/// Photo, name, room and mobile number.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key, required this.initial});
  final SettingsData initial;

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial.name);
  late final _room = TextEditingController(text: widget.initial.room ?? '');
  late final _phone = TextEditingController(text: widget.initial.phone ?? '');
  late String? _photo = widget.initial.avatarUrl;
  bool _saving = false;
  bool _photoBusy = false;

  /// Photo changes are saved right away, apart from the Save button.
  Future<void> _pickPhoto(ImageSource source) async {
    final s = ref.read(sessionProvider);
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 512, maxHeight: 512, imageQuality: 80);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) {
        if (mounted) showSnack(context, 'settings.profile.photoTooBig'.tr(), kind: ToastKind.error);
        return;
      }
      setState(() => _photoBusy = true);
      final url = await saveAvatar(s.client, bytes, png: f.path.toLowerCase().endsWith('.png'), oldUrl: _photo);
      if (!mounted) return;
      setState(() => _photo = url);
      ref.invalidate(settingsProvider);
      ref.invalidate(homeDataProvider);
      showSnack(context, 'settings.profile.photoSaved'.tr());
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _removePhoto() async {
    final s = ref.read(sessionProvider);
    setState(() => _photoBusy = true);
    try {
      await removeAvatar(s.client, _photo);
      if (!mounted) return;
      setState(() => _photo = null);
      ref.invalidate(settingsProvider);
      ref.invalidate(homeDataProvider);
      showSnack(context, 'settings.profile.photoRemoved'.tr());
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  void _photoMenu() => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text('bazar.add.fromGallery'.tr()),
            onTap: () {
              Navigator.pop(c);
              _pickPhoto(ImageSource.gallery);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text('bazar.add.takePhoto'.tr()),
            onTap: () {
              Navigator.pop(c);
              _pickPhoto(ImageSource.camera);
            },
          ),
          if (_photo != null)
            ListTile(
              leading: Icon(Icons.delete_outline, color: AppColors.danger),
              title: Text('settings.profile.photoRemove'.tr(), style: TextStyle(color: AppColors.danger)),
              onTap: () {
                Navigator.pop(c);
                _removePhoto();
              },
            ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    _name.dispose();
    _room.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = ref.read(sessionProvider);
    setState(() => _saving = true);
    try {
      final phone = _phone.text.trim();
      final room = _room.text.trim();
      await saveProfile(
        s.client,
        s.membership!.messId,
        name: _name.text.trim(),
        phone: phone.isEmpty ? null : normalizePhone(phone),
        room: room.isEmpty ? null : room,
      );
      await s.refreshMembership();
      if (!mounted) return;
      showSnack(context, 'settings.profile.saved'.tr());
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, friendlyError(e), kind: ToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('settings.profile.title'.tr())),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Center(
            child: Semantics(
              button: true,
              label: _photo == null ? 'settings.profile.photoAdd'.tr() : 'settings.profile.photoChange'.tr(),
              excludeSemantics: true,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _photoBusy ? null : _photoMenu,
                child: Stack(
                  children: [
                    PersonAvatar(
                      name: _name.text,
                      url: _photo,
                      radius: 48,
                      color: ref.read(sessionProvider).membership!.isManager ? AppColors.primary : AppColors.shared,
                    ),
                    if (_photoBusy)
                      Positioned.fill(
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.black38, shape: BoxShape.circle),
                          alignment: Alignment.center,
                          child: const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                          ),
                        ),
                      ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.ground, width: 3),
                        ),
                        child: const Icon(Icons.photo_camera_rounded, size: 18, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: _photoBusy ? null : _photoMenu,
              child: Text(_photo == null ? 'settings.profile.photoAdd'.tr() : 'settings.profile.photoChange'.tr()),
            ),
          ),
          const SizedBox(height: 8),
          FieldLabel('settings.profile.name'.tr()),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            maxLength: 80,
            decoration: InputDecoration(hintText: 'auth.signup.nameLabel'.tr(), counterText: ''),
            validator: (v) => (v ?? '').trim().length < 2 ? 'auth.signup.nameRequired'.tr() : null,
          ),
          const SizedBox(height: 16),
          FieldLabel('settings.profile.room'.tr()),
          TextFormField(
            controller: _room,
            textInputAction: TextInputAction.next,
            maxLength: 20,
            decoration: InputDecoration(hintText: 'settings.profile.roomHint'.tr(), counterText: ''),
          ),
          const SizedBox(height: 16),
          FieldLabel('settings.profile.phone'.tr()),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: '01XXXXXXXXX'),
            validator: (v) {
              final t = (v ?? '').trim();
              return t.isEmpty || normalizePhone(t) != null ? null : 'settings.profile.phoneBad'.tr();
            },
            onFieldSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 6),
          Text(
            'settings.profile.phoneNote'.tr(),
            style: TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Email'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(color: AppColors.ground, borderRadius: BorderRadius.circular(12)),
            child: Text(widget.initial.email, style: TextStyle(color: AppColors.muted)),
          ),
          const SizedBox(height: 28),
          PrimaryButton(label: 'chat.composer.save'.tr(), loading: _saving, onPressed: _save),
        ],
      ),
    ),
  );
}

/// Current password, then a new one twice.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = ref.read(sessionProvider);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      try {
        await s.verifyPassword(_old.text);
      } on AuthException {
        throw const _WrongPassword();
      }
      await s.client.auth.updateUser(UserAttributes(password: _new.text));
      if (!mounted) return;
      showSnack(context, 'auth.reset.changed'.tr());
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is _WrongPassword ? 'settings.password.wrongOld'.tr() : friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('auth.reset.button'.tr())),
    body: Form(
      key: _form,
      child: AutofillGroup(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            FieldLabel('settings.password.current'.tr()),
            PasswordField(
              controller: _old,
              hint: 'settings.password.currentHint'.tr(),
              textInputAction: TextInputAction.next,
              validator: (v) => (v ?? '').isEmpty ? 'auth.login.passwordRequired'.tr() : null,
            ),
            const SizedBox(height: 16),
            FieldLabel('settings.password.new'.tr()),
            PasswordField(
              controller: _new,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.newPassword],
              validator: (v) {
                if ((v ?? '').length < 8) return 'settings.password.min'.tr();
                if (v == _old.text) return 'settings.password.differ'.tr();
                return null;
              },
            ),
            const SizedBox(height: 16),
            FieldLabel('settings.password.again'.tr()),
            PasswordField(
              controller: _again,
              hint: 'settings.password.againHint'.tr(),
              autofillHints: const [AutofillHints.newPassword],
              validator: (v) => v != _new.text ? 'settings.password.mismatch'.tr() : null,
              onSubmitted: (_) => _save(),
            ),
            if (_error != null) ...[const SizedBox(height: 14), MessageBox(_error!)],
            const SizedBox(height: 28),
            PrimaryButton(label: 'auth.reset.button'.tr(), loading: _saving, onPressed: _save),
          ],
        ),
      ),
    ),
  );
}

class _WrongPassword implements Exception {
  const _WrongPassword();
}

/// Asks for a 30-day deletion. Logging in again within 30 days cancels it.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key, required this.soleManager});
  final bool soleManager;

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _word = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _word.addListener(() => setState(() {}));
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _word.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _ready => deleteWordMatches(_word.text) && _password.text.isNotEmpty && !_busy;

  Future<void> _delete() async {
    final s = ref.read(sessionProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      try {
        await s.verifyPassword(_password.text);
      } on AuthException {
        throw const _WrongPassword();
      }
      final when = await s.client.rpc('request_account_deletion');
      final purge = DateTime.tryParse('$when')?.toLocal();
      if (!mounted) return;
      showSnack(
        context,
        purge == null
            ? 'settings.delete.requested'.tr()
            : 'settings.delete.scheduled'.tr(namedArgs: {'date': bnDayMonth(purge)}),
      );
      await s.signOut();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is _WrongPassword ? 'settings.delete.wrongPassword'.tr() : friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('settings.deleteAccount'.tr())),
    body: widget.soleManager ? _blocked(context) : _form(),
  );

  Widget _blocked(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
    children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.amberSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.amberLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, color: AppColors.amber),
                SizedBox(width: 8),
                Text(
                  'settings.delete.soleTitle'.tr(),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.amber),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'settings.delete.soleBody'.tr(),
              style: TextStyle(height: 1.5, color: AppColors.ink),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const MembersScreen())),
              child: Text('settings.delete.makeManager'.tr()),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _form() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
    children: [
      _Facts(
        title: 'settings.delete.losesTitle'.tr(),
        color: AppColors.danger,
        icon: Icons.close_rounded,
        lines: ['settings.delete.loses1'.tr(), 'settings.delete.loses2'.tr(), 'settings.delete.loses3'.tr()],
      ),
      const SizedBox(height: 12),
      _Facts(
        title: 'settings.delete.keepsTitle'.tr(),
        color: AppColors.primary,
        icon: Icons.check_rounded,
        lines: [
          'settings.delete.keeps1'.tr(),
          'settings.delete.keeps2'.tr(),
        ],
      ),
      const SizedBox(height: 12),
      MessageBox('settings.delete.notice'.tr(), error: false),
      const SizedBox(height: 20),
      FieldLabel('settings.delete.confirmLabel'.tr(namedArgs: {'word': deleteConfirmWord})),
      TextField(
        controller: _word,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(hintText: deleteConfirmWord),
      ),
      const SizedBox(height: 16),
      const FieldLabel('Password'),
      PasswordField(controller: _password, hint: 'settings.delete.passwordHint'.tr()),
      if (_error != null) ...[const SizedBox(height: 14), MessageBox(_error!)],
      const SizedBox(height: 24),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
        onPressed: _ready ? _delete : null,
        child: _busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
              )
            : Text('settings.delete.button'.tr()),
      ),
      const SizedBox(height: 8),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('common.cancel'.tr())),
    ],
  );
}

class _Facts extends StatelessWidget {
  const _Facts({required this.title, required this.color, required this.icon, required this.lines});
  final String title;
  final Color color;
  final IconData icon;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(fontWeight: FontWeight.w700, color: color),
        ),
        const SizedBox(height: 8),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(l, style: const TextStyle(height: 1.4))),
              ],
            ),
          ),
      ],
    ),
  );
}
