import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Public client Supabase configuration.
///
/// Note: SUPABASE_SECRET_KEY should NEVER be placed here or anywhere in the Flutter app.
/// It is only for server-side environment variables or migrations.
class SupabaseConfig {
  SupabaseConfig._();

  static const String _defineUrl =
      String.fromEnvironment('SUPABASE_URL', defaultValue: '');
  static const String _defineKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY', defaultValue: '');

  static String get url {
    if (dotenv.isInitialized) {
      final envUrl = dotenv.maybeGet('SUPABASE_URL')?.trim();
      if (envUrl != null && envUrl.isNotEmpty) return envUrl;
    }
    return _defineUrl.trim();
  }

  static String get publishableKey {
    if (dotenv.isInitialized) {
      final envKey = dotenv.maybeGet('SUPABASE_PUBLISHABLE_KEY')?.trim();
      if (envKey != null && envKey.isNotEmpty) return envKey;
    }
    return _defineKey.trim();
  }

  static bool get isConfigured =>
      url.isNotEmpty && publishableKey.isNotEmpty;
}
