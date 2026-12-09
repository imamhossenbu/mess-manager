import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App lock: a 4-digit PIN (kept only as a salted hash on this phone), optionally the
/// phone's fingerprint / face, and how long the app may stay in the background before
/// it asks again.
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock._();
  static final instance = AppLock._();

  static const pinLength = 4;
  static const maxTries = 5;
  static const waitAfterTries = Duration(seconds: 30);
  static const timeouts = [0, 60, 300]; // seconds in the background before locking

  static const _kHash = 'lock.pin_hash', _kSalt = 'lock.pin_salt';
  static const _kBio = 'lock.biometric', _kTimeout = 'lock.timeout';

  SharedPreferences? _prefs;
  final _auth = LocalAuthentication();

  bool _locked = false;
  DateTime? _leftAt;
  bool _authenticating = false; // the fingerprint prompt itself sends the app to the background
  int _wrong = 0;
  DateTime? _waitUntil;

  bool get enabled => _prefs?.getString(_kHash) != null;
  bool get biometric => _prefs?.getBool(_kBio) ?? false;
  int get timeout => _prefs?.getInt(_kTimeout) ?? 60;
  bool get locked => _locked && enabled;

  /// When too many wrong PINs were typed: no more tries until then.
  DateTime? get waitUntil => _waitUntil != null && _waitUntil!.isAfter(DateTime.now()) ? _waitUntil : null;

  /// Reads the settings and locks right away when a PIN is set (the app just started).
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _locked = enabled;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!enabled || _authenticating) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null && !_locked && DateTime.now().difference(left).inSeconds >= timeout) {
        _locked = true;
        notifyListeners();
      }
    }
  }

  /// Can this phone open the lock with a fingerprint or face?
  Future<bool> biometricAvailable() async {
    try {
      return await _auth.isDeviceSupported() && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String _hash(String pin, String salt) => sha256.convert(utf8.encode('$salt:$pin')).toString();

  Future<void> setPin(String pin) async {
    final r = Random.secure();
    final salt = base64Url.encode(List.generate(16, (_) => r.nextInt(256)));
    await _prefs!.setString(_kSalt, salt);
    await _prefs!.setString(_kHash, _hash(pin, salt));
    _locked = false;
    notifyListeners();
  }

  /// Checks [pin] without unlocking (used before changing or turning off the lock).
  bool pinMatches(String pin) {
    final salt = _prefs?.getString(_kSalt), hash = _prefs?.getString(_kHash);
    return salt != null && hash != null && _hash(pin, salt) == hash;
  }

  /// Unlocks when [pin] is right. Wrong too often: wait [waitAfterTries].
  bool tryPin(String pin) {
    if (waitUntil != null) return false;
    if (pinMatches(pin)) {
      _wrong = 0;
      _unlock();
      return true;
    }
    if (++_wrong >= maxTries) {
      _wrong = 0;
      _waitUntil = DateTime.now().add(waitAfterTries);
    }
    notifyListeners();
    return false;
  }

  /// Asks for the fingerprint / face; unlocks when it matches.
  Future<bool> tryBiometric({required String reason}) async {
    if (!biometric || _authenticating) return false;
    _authenticating = true;
    try {
      final ok = await _auth.authenticate(localizedReason: reason, biometricOnly: true);
      if (ok) _unlock();
      return ok;
    } catch (_) {
      return false;
    } finally {
      _authenticating = false;
    }
  }

  void _unlock() {
    _locked = false;
    _leftAt = null;
    notifyListeners();
  }

  Future<void> setBiometric(bool on) async {
    await _prefs!.setBool(_kBio, on);
    notifyListeners();
  }

  Future<void> setTimeout(int seconds) async {
    await _prefs!.setInt(_kTimeout, seconds);
    notifyListeners();
  }

  /// Turns the lock off and forgets the PIN (also on logout).
  Future<void> clear() async {
    for (final k in [_kHash, _kSalt, _kBio, _kTimeout]) {
      await _prefs?.remove(k);
    }
    _locked = false;
    _wrong = 0;
    _waitUntil = null;
    notifyListeners();
  }
}
