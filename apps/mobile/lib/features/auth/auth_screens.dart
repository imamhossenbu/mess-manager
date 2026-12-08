import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../../core/env.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/otp_input.dart';
import '../session/session_controller.dart';

GoTrueClient _auth(WidgetRef ref) => ref.read(sessionProvider).client.auth;

/// Shared scaffold for auth pages: scrollable, keyboard-safe, max width.
class _AuthPage extends StatelessWidget {
  const _AuthPage({required this.children, this.showBack = false});
  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: showBack ? AppBar() : null,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, showBack ? 0 : 40, 24, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
          ),
        ),
      );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.3)),
          const SizedBox(height: 6),
          Text(subtitle, style: TextStyle(fontSize: 16, color: AppColors.muted, height: 1.5)),
        ]),
      );
}

// ---------------------------------------------------------------- Login
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // debug builds only: open a screen directly for screenshots (no email is sent)
    final start = Env.takeDebugStartRoute();
    if (start != null) WidgetsBinding.instance.addPostFrameCallback((_) => context.push(start));
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final email = _email.text.trim().toLowerCase();
    try {
      await _auth(ref).signInWithPassword(email: email, password: _password.text);
      TextInput.finishAutofillContext();
      // router redirects on the auth change
    } on AuthException catch (e) {
      if (e.code == 'email_not_confirmed') {
        try {
          await _auth(ref).resend(type: OtpType.signup, email: email);
        } catch (_) {}
        if (mounted) context.push('/verify?email=${Uri.encodeComponent(email)}');
      } else {
        setState(() => _error = friendlyError(e));
      }
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(children: [
        const Align(alignment: Alignment.centerLeft, child: AppLogo()),
        const SizedBox(height: 24),
        _Heading('auth.login.title'.tr(), 'auth.login.subtitle'.tr()),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const FieldLabel('Email'),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                validator: validateEmail,
                style: const TextStyle(fontSize: 16),
                decoration: const InputDecoration(hintText: 'name@example.com'),
              ),
              const SizedBox(height: 16),
              const FieldLabel('Password'),
              PasswordField(
                controller: _password,
                hint: 'auth.login.passwordHint'.tr(),
                validator: (v) => (v == null || v.isEmpty) ? 'auth.login.passwordRequired'.tr() : null,
                onSubmitted: (_) => _submit(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => context.push('/forgot'), child: Text('auth.forgot.title'.tr())),
              ),
            ]),
          ),
        ),
        if (_error != null) ...[MessageBox(_error!), const SizedBox(height: 12)],
        PrimaryButton(label: 'Login', loading: _loading, onPressed: _submit),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('auth.login.noAccount'.tr(), style: TextStyle(color: AppColors.muted)),
          TextButton(onPressed: () => context.push('/signup'), child: Text('auth.login.signup'.tr())),
        ]),
      ]);
}

// ---------------------------------------------------------------- Signup
class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});
  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final email = _email.text.trim().toLowerCase();
    try {
      final res = await _auth(ref).signUp(
        email: email,
        password: _password.text,
        data: {'full_name': _name.text.trim()},
      );
      // Supabase hides "already registered" by returning a user without identities
      if (res.user != null && (res.user!.identities?.isEmpty ?? false)) {
        setState(() => _error = 'errors.auth.accountExists'.tr());
        return;
      }
      if (mounted) context.push('/verify?email=${Uri.encodeComponent(email)}');
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(showBack: true, children: [
        _Heading('auth.signup.title'.tr(), 'auth.signup.subtitle'.tr()),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FieldLabel('auth.signup.nameLabel'.tr()),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                textInputAction: TextInputAction.next,
                validator: (v) => (v == null || v.trim().length < 2) ? 'auth.signup.nameRequired'.tr() : null,
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(hintText: 'auth.signup.nameHint'.tr()),
              ),
              const SizedBox(height: 16),
              const FieldLabel('Email'),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                validator: validateEmail,
                style: const TextStyle(fontSize: 16),
                decoration: const InputDecoration(hintText: 'name@example.com'),
              ),
              const SizedBox(height: 16),
              const FieldLabel('Password'),
              PasswordField(
                controller: _password,
                validator: validateNewPassword,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
              ),
              const SizedBox(height: 16),
              FieldLabel('auth.confirmLabel'.tr()),
              PasswordField(
                controller: _confirm,
                hint: 'auth.confirmHint'.tr(),
                validator: (v) => v != _password.text ? 'auth.mismatch'.tr() : null,
                onSubmitted: (_) => _submit(),
                autofillHints: const [AutofillHints.newPassword],
              ),
              const SizedBox(height: 20),
            ]),
          ),
        ),
        if (_error != null) ...[MessageBox(_error!), const SizedBox(height: 12)],
        PrimaryButton(label: 'auth.sendCode'.tr(), loading: _loading, onPressed: _submit),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('auth.signup.haveAccount'.tr(), style: TextStyle(color: AppColors.muted)),
          TextButton(onPressed: () => context.go('/login'), child: Text('auth.signup.login'.tr())),
        ]),
      ]);
}

// ---------------------------------------------------------------- Resend timer
mixin _ResendCooldown<T extends StatefulWidget> on State<T> {
  int secondsLeft = 60;
  Timer? _timer;

  void startCooldown() {
    _timer?.cancel();
    setState(() => secondsLeft = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => secondsLeft--);
      if (secondsLeft <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

// ---------------------------------------------------------------- Verify signup OTP
class VerifyOtpScreen extends ConsumerStatefulWidget {
  const VerifyOtpScreen({super.key, required this.email});
  final String email;
  @override
  ConsumerState<VerifyOtpScreen> createState() => _VerifyOtpScreenState();
}

class _VerifyOtpScreenState extends ConsumerState<VerifyOtpScreen> with _ResendCooldown {
  final _code = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    startCooldown();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify([String? value]) async {
    final token = value ?? _code.text;
    if (token.length != 6 || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _auth(ref).verifyOTP(type: OtpType.signup, email: widget.email, token: token);
      // signed in -> router moves on to mess setup
    } catch (e) {
      _code.clear();
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _error = null;
      _info = null;
    });
    try {
      await _auth(ref).resend(type: OtpType.signup, email: widget.email);
      startCooldown();
      setState(() => _info = 'auth.verify.codeSent'.tr());
    } catch (e) {
      setState(() => _error = friendlyError(e));
    }
  }

  // The email sits inside a translated sentence; split around a marker to style it.
  static const _emailMark = '\u0001';
  List<String> _sentParts() {
    final text = 'auth.verify.sent'.tr(namedArgs: {'email': _emailMark});
    final parts = text.split(_emailMark);
    return [if (parts.first.isNotEmpty) parts.first, _emailMark, if (parts.last.isNotEmpty) parts.last];
  }

  String get _countdown =>
      '${bnDigits(secondsLeft ~/ 60)}:${bnDigits((secondsLeft % 60).toString().padLeft(2, '0'))}';

  @override
  Widget build(BuildContext context) => _AuthPage(showBack: true, children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(20)),
            child: Icon(Icons.mail_outline_rounded, size: 30, color: AppColors.primary),
          ),
        ),
        const SizedBox(height: 24),
        Text('auth.verify.title'.tr(), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.3)),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            for (final part in _sentParts())
              part == _emailMark
                  ? TextSpan(text: widget.email, style: TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700))
                  : TextSpan(text: part),
          ]),
          style: TextStyle(fontSize: 15, color: AppColors.muted, height: 1.5),
        ),
        const SizedBox(height: 24),
        OtpInput(controller: _code, onCompleted: _verify),
        const SizedBox(height: 24),
        if (_error != null) ...[MessageBox(_error!), const SizedBox(height: 12)],
        if (_info != null) ...[MessageBox(_info!, error: false), const SizedBox(height: 12)],
        PrimaryButton(label: 'auth.verify.button'.tr(), loading: _loading, onPressed: () => _verify()),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('auth.verify.didntGet'.tr(),
                style: TextStyle(fontSize: 14, color: AppColors.muted)),
            TextButton(
              onPressed: secondsLeft > 0 ? null : _resend,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                disabledForegroundColor: AppColors.primary.withValues(alpha: 0.6),
              ),
              child: Text(secondsLeft > 0 ? 'auth.verify.resendIn'.tr(namedArgs: {'time': _countdown}) : 'auth.verify.resend'.tr(),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        Center(
          child: TextButton(
            onPressed: () => context.pop(),
            child: Text('auth.verify.changeEmail'.tr(), style: TextStyle(color: AppColors.muted)),
          ),
        ),
      ]);
}

// ---------------------------------------------------------------- Forgot password
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final email = _email.text.trim().toLowerCase();
    try {
      await _auth(ref).resetPasswordForEmail(email);
      if (mounted) context.push('/reset?email=${Uri.encodeComponent(email)}');
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(showBack: true, children: [
        _Heading('auth.forgot.title'.tr(), 'auth.forgot.subtitle'.tr()),
        Form(
          key: _form,
          child: TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            validator: validateEmail,
            onFieldSubmitted: (_) => _submit(),
            style: const TextStyle(fontSize: 16),
            decoration: const InputDecoration(hintText: 'name@example.com'),
          ),
        ),
        const SizedBox(height: 20),
        if (_error != null) ...[MessageBox(_error!), const SizedBox(height: 12)],
        PrimaryButton(label: 'auth.sendCode'.tr(), loading: _loading, onPressed: _submit),
      ]);
}

// ---------------------------------------------------------------- Reset password (code + new password)
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, required this.email});
  final String email;
  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> with _ResendCooldown {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    startCooldown();
  }

  @override
  void dispose() {
    for (final c in [_code, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_code.text.length != 6) {
      setState(() => _error = 'auth.reset.codeRequired'.tr());
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final session = ref.read(sessionProvider);
    session.holdRedirect = true; // stay here until the new password is saved
    try {
      await _auth(ref).verifyOTP(type: OtpType.recovery, email: widget.email, token: _code.text);
      await _auth(ref).updateUser(UserAttributes(password: _password.text));
      if (mounted) showSnack(context, 'auth.reset.changed'.tr());
    } catch (e) {
      if (_auth(ref).currentSession != null) await _auth(ref).signOut();
      _code.clear();
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      session.holdRedirect = false;
      await session.refreshMembership(); // triggers the redirect
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    try {
      await _auth(ref).resetPasswordForEmail(widget.email);
      startCooldown();
      if (mounted) showSnack(context, 'auth.reset.codeSent'.tr());
    } catch (e) {
      setState(() => _error = friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(showBack: true, children: [
        _Heading('auth.reset.title'.tr(), 'auth.reset.subtitle'.tr(namedArgs: {'email': widget.email})),
        OtpInput(controller: _code, onCompleted: (_) => FocusScope.of(context).nextFocus()),
        Center(
          child: secondsLeft > 0
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('auth.reset.resendIn'.tr(namedArgs: {'seconds': bnDigits(secondsLeft)}),
                      style: TextStyle(color: AppColors.muted, fontSize: 13)),
                )
              : TextButton(onPressed: _resend, child: Text('auth.reset.resend'.tr())),
        ),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FieldLabel('auth.reset.newPassword'.tr()),
              PasswordField(
                controller: _password,
                validator: validateNewPassword,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
              ),
              const SizedBox(height: 16),
              FieldLabel('auth.reset.confirmNew'.tr()),
              PasswordField(
                controller: _confirm,
                hint: 'auth.confirmHint'.tr(),
                validator: (v) => v != _password.text ? 'auth.mismatch'.tr() : null,
                onSubmitted: (_) => _submit(),
                autofillHints: const [AutofillHints.newPassword],
              ),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        if (_error != null) ...[MessageBox(_error!), const SizedBox(height: 12)],
        PrimaryButton(label: 'auth.reset.button'.tr(), loading: _loading, onPressed: _submit),
      ]);
}
