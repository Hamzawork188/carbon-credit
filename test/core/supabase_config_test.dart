import 'package:carbon_credit/core/constants/supabase_config.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SupabaseConfig', () {
    test('returns empty config when dotenv is not loaded (no hard-coded keys)',
        () {
      dotenv.clean();
      expect(SupabaseConfig.url, isEmpty);
      expect(SupabaseConfig.publishableKey, isEmpty);
      expect(SupabaseConfig.isConfigured, isFalse);
    });

    test('reads SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY from dotenv', () {
      dotenv.loadFromString(
        envString: '''
SUPABASE_URL=https://example.supabase.co
SUPABASE_PUBLISHABLE_KEY=sb_publishable_test_key
''',
      );
      expect(SupabaseConfig.url, 'https://example.supabase.co');
      expect(SupabaseConfig.publishableKey, 'sb_publishable_test_key');
      expect(SupabaseConfig.isConfigured, isTrue);
      dotenv.clean();
    });
  });
}
