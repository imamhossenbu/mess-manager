import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/env.dart';

/// A push the user tapped: its `type` plus the data the server sent.
typedef PushTap = Map<String, String>;

// The token API is deprecated in favour of FID direct-send, but HTTP v1 `message.token`
// still takes these tokens and send-push is built on it; move together when switching.
// ignore_for_file: deprecated_member_use

/// FCM glue. Does nothing when the Firebase defines are missing, so the app runs without push.
class PushService {
  PushService._();
  static final instance = PushService._();

  bool _ready = false;
  String? _token;
  SupabaseClient? _db;
  String? _appVersion;
  StreamSubscription<String>? _refreshSub;

  /// The latest tapped push that nobody has handled yet (HomeScreen consumes it).
  final pendingTap = ValueNotifier<PushTap?>(null);

  bool get enabled => _ready;

  static FirebaseOptions? get _options {
    final appId = defaultTargetPlatform == TargetPlatform.iOS ? Env.firebaseIosAppId : Env.firebaseAndroidAppId;
    if (Env.firebaseApiKey.isEmpty || Env.firebaseProjectId.isEmpty || appId.isEmpty) return null;
    return FirebaseOptions(
      apiKey: Env.firebaseApiKey,
      appId: appId,
      messagingSenderId: Env.firebaseSenderId,
      projectId: Env.firebaseProjectId,
    );
  }

  Future<void> init(SupabaseClient db) async {
    _db = db;
    final options = _options;
    if (options == null || kIsWeb) return;
    try {
      await Firebase.initializeApp(options: options);
      _ready = true;
      FirebaseMessaging.onMessageOpenedApp.listen(_tapped);
      final first = await FirebaseMessaging.instance.getInitialMessage();
      if (first != null) _tapped(first);
    } catch (e) {
      debugPrint('firebase init failed: $e');
    }
  }

  void _tapped(RemoteMessage m) {
    pendingTap.value = m.data.map((k, v) => MapEntry(k, '$v'));
  }

  /// Asks for permission (Android 13+, iOS) and registers this phone for the signed-in user.
  Future<void> register(String appVersion) async {
    _appVersion = appVersion;
    final db = _db;
    if (!_ready || db == null || db.auth.currentUser == null) return;
    try {
      final perm = await FirebaseMessaging.instance.requestPermission();
      if (perm.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return;
      await _save(token);
      _refreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen(_save);
    } catch (e) {
      debugPrint('push register failed: $e');
    }
  }

  Future<void> _save(String token) async {
    final db = _db;
    if (db == null || db.auth.currentUser == null) return;
    _token = token;
    await db.rpc(
      'register_device',
      params: {
        'p_token': token,
        'p_platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
        'p_app_version': _appVersion,
      },
    );
  }

  /// Call before signing out, while the session can still delete its own row.
  Future<void> unregister() async {
    final db = _db;
    final token = _token;
    if (!_ready || db == null || token == null) return;
    try {
      await db.rpc('unregister_device', params: {'p_token': token});
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('push unregister failed: $e');
    }
    _token = null;
  }
}
