/// Build-time config. Pass with:
///   flutter run --dart-define-from-file=env/dev.json
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;

  static const playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.messmanager.mess_manager';
}
