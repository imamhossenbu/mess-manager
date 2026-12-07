import 'package:flutter/foundation.dart';

/// Build-time config. Pass with:
///   flutter run --dart-define-from-file=env/dev.json
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;

  /// Firebase (push). Leave empty to run without push.
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseAndroidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const firebaseIosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');

  static const playStoreUrl = 'https://play.google.com/store/apps/details?id=com.messmanager.mess_manager';

  /// Debug only: --dart-define=DEBUG_START=/verify?email=a@b.c opens that screen once
  /// from the login page, so screens behind an email step can be checked without sending email.
  static const _debugStart = String.fromEnvironment('DEBUG_START');
  static bool _debugStartUsed = false;
  static String? takeDebugStartRoute() {
    if (!kDebugMode || _debugStart.isEmpty || _debugStartUsed) return null;
    _debugStartUsed = true;
    return _debugStart;
  }
}
