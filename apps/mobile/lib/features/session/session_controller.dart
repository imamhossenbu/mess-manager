import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/fmt.dart';
import '../../core/errors.dart';
import '../../core/language.dart';
import '../lock/app_lock.dart';
import '../notifications/push_service.dart';

enum GateStatus { loading, ok, maintenance, forceUpdate }

class AppConfig {
  AppConfig({
    required this.latestVersion,
    required this.minVersion,
    required this.softUpdate,
    required this.maintenance,
    this.maintenanceMessage,
    this.maintenanceUntil,
    required this.flags,
    this.supportEmail,
  });

  final String latestVersion;
  final String minVersion;
  final bool softUpdate;
  final bool maintenance;
  final String? maintenanceMessage;
  final DateTime? maintenanceUntil;
  final Map<String, dynamic> flags;
  final String? supportEmail;

  bool feature(String key) => flags[key] != false;

  factory AppConfig.fromJson(Map<String, dynamic> j) => AppConfig(
    latestVersion: j['latest_version'] as String? ?? '1.0.0',
    minVersion: j['min_version'] as String? ?? '1.0.0',
    softUpdate: j['soft_update'] as bool? ?? true,
    maintenance: j['maintenance'] as bool? ?? false,
    maintenanceMessage: j['maintenance_message'] as String?,
    maintenanceUntil: j['maintenance_until'] == null
        ? null
        : DateTime.tryParse(j['maintenance_until'] as String)?.toLocal(),
    flags: (j['feature_flags'] as Map?)?.cast<String, dynamic>() ?? const {},
    supportEmail: j['support_email'] as String?,
  );
}

class Membership {
  Membership({
    required this.messId,
    required this.messName,
    required this.inviteCode,
    required this.role,
    this.address,
    this.room,
    this.status = 'active',
  });

  final String messId;
  final String messName;
  final String inviteCode;
  final String role;
  final String? address;
  final String? room;

  /// active, blocked (an admin stopped it) or closed.
  final String status;

  bool get isManager => role == 'manager';
  bool get isBlocked => status == 'blocked';
}

/// Single source of truth for "where should the app be?".
/// The router listens to it (refreshListenable) and redirects.
class SessionController extends ChangeNotifier {
  SessionController(this.client) {
    _start();
  }

  final SupabaseClient client;

  GateStatus gate = GateStatus.loading;
  AppConfig? config;
  String appVersion = '0.0.0';

  Membership? membership;
  bool membershipLoaded = false;
  String? membershipError;

  /// While true the router does not redirect (used mid password-reset).
  bool holdRedirect = false;

  /// Until then a fresh sign-in (a password re-check) does not cancel a pending deletion.
  /// A time, not a flag: auth events reach the listener asynchronously.
  DateTime? _keepDeletionUntil;

  StreamSubscription<AuthState>? _authSub;
  AppLifecycleListener? _lifecycle;
  String? _lastUserId;

  Session? get session => client.auth.currentSession;
  User? get user => client.auth.currentUser;

  Future<void> _start() async {
    try {
      appVersion = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    await loadConfig();
    _authSub = client.auth.onAuthStateChange.listen(_onAuth);
    // maintenance / force update / feature switches set from the admin panel
    _lifecycle = AppLifecycleListener(onResume: loadConfig);
  }

  Future<void> loadConfig() async {
    try {
      final row = await client.from('app_config').select().eq('id', 1).maybeSingle();
      config = row == null ? null : AppConfig.fromJson(row);
    } catch (e) {
      debugPrint('app_config failed: $e'); // offline: don't block the app
    }
    final c = config;
    if (c != null && c.maintenance) {
      gate = GateStatus.maintenance;
    } else if (c != null && compareVersions(appVersion, c.minVersion) < 0) {
      gate = GateStatus.forceUpdate;
    } else {
      gate = GateStatus.ok;
    }
    notifyListeners();
  }

  bool get updateAvailable {
    final c = config;
    return c != null && c.softUpdate && compareVersions(appVersion, c.latestVersion) < 0;
  }

  void _onAuth(AuthState state) {
    final uid = state.session?.user.id;
    if (state.event == AuthChangeEvent.signedIn && uid != null && !_keepingDeletion) {
      // a pending account deletion is cancelled by logging in again
      client.rpc('cancel_account_deletion').catchError((_) {});
    }
    if (uid != _lastUserId || state.event == AuthChangeEvent.initialSession) {
      _lastUserId = uid;
      if (uid != null) _syncLanguage(uid);
      refreshMembership();
    } else {
      notifyListeners();
    }
  }

  /// Phone's language choice wins over the profile's; with none, the profile's is used.
  Future<void> _syncLanguage(String uid) async {
    try {
      final row = await client.from('profiles').select('locale').eq('id', uid).maybeSingle();
      await syncLanguageOnSignIn(
        profileLocale: row?['locale'] as String? ?? 'bn',
        phoneHasChoice: phoneHasLanguageChoice,
        saveToProfile: saveLanguageToProfile,
      );
    } catch (e) {
      debugPrint('language sync failed: $e'); // offline: keep what the phone shows
    }
  }

  Future<void> refreshMembership() async {
    final uid = user?.id;
    if (uid == null) {
      membership = null;
      membershipLoaded = true;
      membershipError = null;
      notifyListeners();
      return;
    }
    try {
      final row = await client
          .from('mess_members')
          .select('role, room, mess:messes(id, name, invite_code, address, status)')
          .eq('user_id', uid)
          .isFilter('left_at', null)
          .maybeSingle();
      if (row == null) {
        membership = null;
      } else {
        final mess = row['mess'] as Map<String, dynamic>;
        membership = Membership(
          messId: mess['id'] as String,
          messName: mess['name'] as String,
          inviteCode: mess['invite_code'] as String,
          address: mess['address'] as String?,
          role: row['role'] as String,
          room: row['room'] as String?,
          status: mess['status'] as String? ?? 'active',
        );
      }
      membershipError = null;
    } catch (e) {
      membershipError = friendlyError(e);
    }
    membershipLoaded = true;
    notifyListeners();
  }

  /// Re-checks the signed-in user's password. Throws on a wrong password.
  Future<void> verifyPassword(String password) async {
    final email = user?.email;
    if (email == null) throw const AuthException('not signed in');
    _keepDeletionUntil = DateTime.now().add(const Duration(seconds: 10));
    await client.auth.signInWithPassword(email: email, password: password);
  }

  bool get _keepingDeletion => _keepDeletionUntil?.isAfter(DateTime.now()) ?? false;

  Future<void> signOut() async {
    await PushService.instance.unregister();
    await AppLock.instance.clear(); // the PIN belongs to this person, not the next one to sign in
    await client.auth.signOut();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}

final sessionProvider = Provider<SessionController>((ref) {
  throw UnimplementedError('overridden in main()');
});
