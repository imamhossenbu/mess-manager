import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../session/session_controller.dart';
import 'app_lock.dart';

/// Four dots and a number pad. [onDone] gets the PIN once four digits are typed.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onDone, this.error, this.onBiometric, this.disabled = false});
  final ValueChanged<String> onDone;
  final String? error;
  final VoidCallback? onBiometric;
  final bool disabled;

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> {
  String _pin = '';

  void clear() => setState(() => _pin = '');

  void _key(String d) {
    if (widget.disabled || _pin.length >= AppLock.pinLength) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += d);
    if (_pin.length == AppLock.pinLength) {
      final pin = _pin;
      Future.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        setState(() => _pin = '');
        widget.onDone(pin);
      });
    }
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Widget _button(Widget child, VoidCallback? onTap, {String? label}) => Semantics(
    button: true,
    label: label,
    excludeSemantics: label != null,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: widget.disabled ? null : onTap,
      child: SizedBox(width: 76, height: 76, child: Center(child: child)),
    ),
  );

  Widget _digit(int n) => _button(
    Text(bnDigits(n), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w600, color: AppColors.ink)),
    () => _key('$n'),
    label: bnDigits(n),
  );

  @override
  Widget build(BuildContext context) {
    final err = widget.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: 'lock.typed'.tr(namedArgs: {'n': bnDigits(_pin.length)}),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < AppLock.pinLength; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? (err != null ? AppColors.danger : AppColors.primary) : null,
                    border: Border.all(color: err != null ? AppColors.danger : AppColors.primary, width: 2),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: Center(
            child: err == null
                ? null
                : Text(err, textAlign: TextAlign.center, style: TextStyle(color: AppColors.danger, fontSize: 14)),
          ),
        ),
        for (final row in const [
          [1, 2, 3],
          [4, 5, 6],
          [7, 8, 9],
        ])
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final n in row) _digit(n)]),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            widget.onBiometric == null
                ? const SizedBox(width: 76, height: 76)
                : _button(
                    Icon(Icons.fingerprint_rounded, size: 34, color: AppColors.primary),
                    widget.onBiometric,
                    label: 'lock.useBiometric'.tr(),
                  ),
            _digit(0),
            _button(Icon(Icons.backspace_outlined, color: AppColors.ink), _back, label: 'lock.backspace'.tr()),
          ],
        ),
      ],
    );
  }
}

/// Puts the lock screen over the whole app while it is locked and someone is signed in.
class AppLockGate extends StatelessWidget {
  const AppLockGate({super.key, required this.session, required this.child});
  final SessionController session;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppLock.instance, session]),
    builder: (context, _) {
      final show = AppLock.instance.locked && session.user != null;
      return Stack(
        children: [
          // the app underneath can't be read or tapped by screen readers while locked
          ExcludeSemantics(excluding: show, child: child),
          if (show) Positioned.fill(child: _LockScreen(session: session)),
        ],
      );
    },
  );
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.session});
  final SessionController session;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final _pad = GlobalKey<PinPadState>();
  String? _error;
  bool _forgot = false;

  AppLock get _lock => AppLock.instance;

  @override
  void initState() {
    super.initState();
    if (_lock.biometric) WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  Future<void> _bio() => _lock.tryBiometric(reason: 'lock.biometricReason'.tr());

  void _pin(String pin) {
    if (_lock.tryPin(pin)) return;
    final wait = _lock.waitUntil;
    setState(() => _error = wait != null ? 'lock.tooMany'.tr(namedArgs: {'s': bnDigits(AppLock.waitAfterTries.inSeconds)}) : 'lock.wrong'.tr());
    if (wait != null) {
      Future.delayed(AppLock.waitAfterTries, () {
        if (mounted) setState(() => _error = null);
      });
    }
  }

  Future<void> _logout() async {
    await _lock.clear();
    await widget.session.signOut();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.ground,
    child: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: _forgot ? _forgotView() : _pinView(),
        ),
      ),
    ),
  );

  Widget _pinView() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(18)),
        child: const Icon(Icons.lock_rounded, color: Colors.white, size: 32),
      ),
      const SizedBox(height: 16),
      Text('lock.title'.tr(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(
        _lock.biometric ? 'lock.hintBio'.tr() : 'lock.hint'.tr(),
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.muted),
      ),
      const SizedBox(height: 22),
      PinPad(
        key: _pad,
        onDone: _pin,
        error: _error,
        disabled: _lock.waitUntil != null,
        onBiometric: _lock.biometric ? _bio : null,
      ),
      const SizedBox(height: 8),
      TextButton(onPressed: () => setState(() => _forgot = true), child: Text('lock.forgot'.tr())),
    ],
  );

  Widget _forgotView() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('lock.forgotTitle'.tr(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      Text('lock.forgotBody'.tr(), style: TextStyle(color: AppColors.body, height: 1.5)),
      const SizedBox(height: 22),
      PrimaryButton(label: 'lock.forgotLogout'.tr(), onPressed: _logout),
      const SizedBox(height: 8),
      OutlinedButton(onPressed: () => setState(() => _forgot = false), child: Text('common.cancel'.tr())),
    ],
  );
}

/// Sets a new PIN: type it, then type it again. With [checkOld], first asks for the current PIN.
/// Pops true when the PIN was saved.
class PinSetupScreen extends StatefulWidget {
  const PinSetupScreen({super.key, this.checkOld = false});
  final bool checkOld;

  @override
  State<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends State<PinSetupScreen> {
  late int _step = widget.checkOld ? 0 : 1; // 0 current, 1 new, 2 again
  String? _first;
  String? _error;

  Future<void> _done(String pin) async {
    if (_step == 0) {
      if (!AppLock.instance.pinMatches(pin)) return setState(() => _error = 'lock.wrong'.tr());
      return setState(() {
        _step = 1;
        _error = null;
      });
    }
    if (_step == 1) {
      return setState(() {
        _first = pin;
        _step = 2;
        _error = null;
      });
    }
    if (pin != _first) {
      return setState(() {
        _step = 1;
        _first = null;
        _error = 'lock.mismatch'.tr();
      });
    }
    await AppLock.instance.setPin(pin);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.checkOld ? 'lock.changePin'.tr() : 'lock.setPin'.tr())),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(
              ['lock.stepOld', 'lock.stepNew', 'lock.stepAgain'][_step].tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 24),
            PinPad(key: ValueKey(_step), onDone: _done, error: _error),
          ],
        ),
      ),
    ),
  );
}

/// Settings → App lock: on / off, change PIN, fingerprint, and when it locks.
class AppLockSettingsScreen extends ConsumerStatefulWidget {
  const AppLockSettingsScreen({super.key});

  @override
  ConsumerState<AppLockSettingsScreen> createState() => _AppLockSettingsScreenState();
}

class _AppLockSettingsScreenState extends ConsumerState<AppLockSettingsScreen> {
  bool? _bioAvailable;

  AppLock get _lock => AppLock.instance;

  @override
  void initState() {
    super.initState();
    _lock.biometricAvailable().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
  }

  Future<void> _turnOn() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const PinSetupScreen()));
    if (ok != true || !mounted) return;
    if (_bioAvailable == true) await _lock.setBiometric(true);
    if (mounted) showSnack(context, 'lock.on'.tr());
  }

  Future<void> _turnOff() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _ConfirmPinScreen()));
    if (ok != true) return;
    await _lock.clear();
    if (mounted) showSnack(context, 'lock.off'.tr());
  }

  Future<void> _changePin() async {
    final ok = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const PinSetupScreen(checkOld: true)));
    if (ok == true && mounted) showSnack(context, 'lock.pinChanged'.tr());
  }

  String _timeoutLabel(int s) => s == 0 ? 'lock.timeout.now'.tr() : 'lock.timeout.min'.tr(namedArgs: {'n': bnDigits(s ~/ 60)});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('lock.settingsTitle'.tr())),
    body: ListenableBuilder(
      listenable: _lock,
      builder: (context, _) {
        final on = _lock.enabled;
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    value: on,
                    onChanged: (v) => v ? _turnOn() : _turnOff(),
                    secondary: Icon(Icons.lock_outline_rounded, color: AppColors.primary),
                    title: Text('lock.toggle'.tr(), style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('lock.toggleHint'.tr()),
                  ),
                  if (on) ...[
                    Divider(height: 1, color: AppColors.line),
                    ListTile(
                      leading: Icon(Icons.pin_outlined, color: AppColors.primary),
                      title: Text('lock.changePin'.tr(), style: const TextStyle(fontWeight: FontWeight.w600)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _changePin,
                    ),
                    if (_bioAvailable == true) ...[
                      Divider(height: 1, color: AppColors.line),
                      SwitchListTile(
                        value: _lock.biometric,
                        onChanged: _lock.setBiometric,
                        secondary: Icon(Icons.fingerprint_rounded, color: AppColors.primary),
                        title: Text('lock.biometric'.tr(), style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('lock.biometricHint'.tr()),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            if (on) ...[
              const SizedBox(height: 18),
              Text('lock.whenLabel'.tr(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              PillTabs(
                labels: [for (final s in AppLock.timeouts) _timeoutLabel(s)],
                index: AppLock.timeouts.indexOf(_lock.timeout).clamp(0, AppLock.timeouts.length - 1),
                onChanged: (i) => _lock.setTimeout(AppLock.timeouts[i]),
              ),
              const SizedBox(height: 8),
              Text(
                _lock.timeout == 0
                    ? 'lock.whenNow'.tr()
                    : 'lock.whenAfter'.tr(namedArgs: {'n': bnDigits(_lock.timeout ~/ 60)}),
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            ],
            const SizedBox(height: 18),
            MessageBox('lock.note'.tr(), error: false),
          ],
        );
      },
    ),
  );
}

/// Asks for the current PIN; pops true when it is right.
class _ConfirmPinScreen extends StatefulWidget {
  const _ConfirmPinScreen();

  @override
  State<_ConfirmPinScreen> createState() => _ConfirmPinScreenState();
}

class _ConfirmPinScreenState extends State<_ConfirmPinScreen> {
  String? _error;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('lock.turnOffTitle'.tr())),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text('lock.stepOld'.tr(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 24),
            PinPad(
              error: _error,
              onDone: (pin) => AppLock.instance.pinMatches(pin)
                  ? Navigator.of(context).pop(true)
                  : setState(() => _error = 'lock.wrong'.tr()),
            ),
          ],
        ),
      ),
    ),
  );
}
