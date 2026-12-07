import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../members/members_screen.dart';
import '../session/session_controller.dart';
import 'settings_data.dart';

/// Word the user types to confirm deleting the account.
const deleteConfirmWord = 'মুছে ফেলুন';

/// Name, room and mobile number.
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
  bool _saving = false;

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
      showSnack(context, 'Profile সেভ হয়েছে');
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
    appBar: AppBar(title: const Text('Profile বদলান')),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          const FieldLabel('নাম'),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            maxLength: 80,
            decoration: const InputDecoration(hintText: 'আপনার নাম', counterText: ''),
            validator: (v) => (v ?? '').trim().length < 2 ? 'নাম লিখুন' : null,
          ),
          const SizedBox(height: 16),
          const FieldLabel('রুম নম্বর'),
          TextFormField(
            controller: _room,
            textInputAction: TextInputAction.next,
            maxLength: 20,
            decoration: const InputDecoration(hintText: 'যেমন ৩ বা ২-বি', counterText: ''),
          ),
          const SizedBox(height: 16),
          const FieldLabel('মোবাইল নম্বর (ঐচ্ছিক)'),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: '01XXXXXXXXX'),
            validator: (v) {
              final t = (v ?? '').trim();
              return t.isEmpty || normalizePhone(t) != null ? null : 'ঠিক ১১ সংখ্যার নম্বর দিন, যেমন 01712345678';
            },
            onFieldSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 6),
          const Text(
            'নম্বর দিলে mess-এর অন্যরা Member list থেকে call করতে পারবে।',
            style: TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Email'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(color: AppColors.ground, borderRadius: BorderRadius.circular(12)),
            child: Text(widget.initial.email, style: const TextStyle(color: AppColors.muted)),
          ),
          const SizedBox(height: 28),
          PrimaryButton(label: 'সেভ করুন', loading: _saving, onPressed: _save),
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
      showSnack(context, 'Password বদলানো হয়েছে');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is _WrongPassword ? 'এখনকার password মেলেনি।' : friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Password বদলান')),
    body: Form(
      key: _form,
      child: AutofillGroup(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            const FieldLabel('এখনকার password'),
            PasswordField(
              controller: _old,
              hint: 'এখন যেটা দিয়ে login করেন',
              textInputAction: TextInputAction.next,
              validator: (v) => (v ?? '').isEmpty ? 'Password লিখুন' : null,
            ),
            const SizedBox(height: 16),
            const FieldLabel('নতুন password'),
            PasswordField(
              controller: _new,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.newPassword],
              validator: (v) {
                if ((v ?? '').length < 8) return 'অন্তত ৮ অক্ষর দিন';
                if (v == _old.text) return 'আগেরটার চেয়ে আলাদা দিন';
                return null;
              },
            ),
            const SizedBox(height: 16),
            const FieldLabel('নতুন password আবার'),
            PasswordField(
              controller: _again,
              hint: 'একই password আবার লিখুন',
              autofillHints: const [AutofillHints.newPassword],
              validator: (v) => v != _new.text ? 'দুইটা password মেলেনি' : null,
              onSubmitted: (_) => _save(),
            ),
            if (_error != null) ...[const SizedBox(height: 14), MessageBox(_error!)],
            const SizedBox(height: 28),
            PrimaryButton(label: 'Password বদলান', loading: _saving, onPressed: _save),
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

  bool get _ready => _word.text.trim() == deleteConfirmWord && _password.text.isNotEmpty && !_busy;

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
            ? 'Account মুছে ফেলার অনুরোধ নেওয়া হয়েছে'
            : '${bnDayMonth(purge)}-এ account মুছে যাবে। তার আগে login করলে বাতিল হবে।',
      );
      await s.signOut();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is _WrongPassword ? 'Password মেলেনি।' : friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Account মুছে ফেলুন')),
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
          border: Border.all(color: const Color(0xFFF1DDB5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.shield_outlined, color: AppColors.amber),
                SizedBox(width: 8),
                Text(
                  'আগে manager দায়িত্ব দিন',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.amber),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'আপনি এই mess-এর একমাত্র manager। আপনি চলে গেলে হিসাব রাখার কেউ থাকবে না। আগে অন্য কাউকে manager বানান, তারপর account মুছতে পারবেন।',
              style: TextStyle(height: 1.5, color: AppColors.ink),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const MembersScreen())),
              child: const Text('Manager বানান →'),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _form() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
    children: [
      const _Facts(
        title: 'যা মুছে যাবে',
        color: AppColors.danger,
        icon: Icons.close_rounded,
        lines: ['আপনার নাম, email, মোবাইল নম্বর', 'Chat-এ আপনার message', 'এই app-এ আপনার login'],
      ),
      const SizedBox(height: 12),
      const _Facts(
        title: 'যা থেকে যাবে',
        color: AppColors.primary,
        icon: Icons.check_rounded,
        lines: [
          'Mess-এর মিল, বাজার, deposit-এর হিসাব — যাতে অন্যদের হিসাব না ভাঙে',
          'সেখানে আপনার নামের জায়গায় "সাবেক সদস্য" দেখাবে',
        ],
      ),
      const SizedBox(height: 12),
      const MessageBox(
        '৩০ দিন পরে account পুরোপুরি মুছে যাবে। এর মধ্যে আবার login করলে মুছে ফেলা বাতিল হবে।',
        error: false,
      ),
      const SizedBox(height: 20),
      const FieldLabel('নিশ্চিত করতে লিখুন: $deleteConfirmWord'),
      TextField(
        controller: _word,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(hintText: deleteConfirmWord),
      ),
      const SizedBox(height: 16),
      const FieldLabel('Password'),
      PasswordField(controller: _password, hint: 'আপনার password'),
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
            : const Text('মুছে ফেলুন'),
      ),
      const SizedBox(height: 8),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('বাতিল')),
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
      color: Colors.white,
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
