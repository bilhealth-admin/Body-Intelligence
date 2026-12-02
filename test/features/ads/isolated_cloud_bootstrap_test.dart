import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/features/ads/services/admob_qa_configuration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const privateAdsOrigin = 'https://192.168.42.8';

  bool ready(
    String url, {
    String key = 'synthetic-qa',
    bool isolated = true,
    bool cloud = true,
    String mode = '',
  }) => AppEnvironment.isCloudConfigurationReady(
    useSupabase: cloud,
    supabaseUrl: url,
    supabaseAnonKey: key,
    requiresIsolatedCloud: isolated,
    adMobQa: AdMobQaConfiguration(
      mode: mode,
      isTestingProfile: isolated,
      supabaseUrl: url,
      isolatedBackendOrigin: privateAdsOrigin,
    ),
  );

  test(
    'the default cloud path remains available to ordinary production builds',
    () {
      const production = 'https://${AppEnvironment.productionSupabaseHost}';
      expect(ready(production, isolated: false), isTrue);
      expect(ready(production, isolated: false, mode: 'demo'), isFalse);
    },
  );

  test(
    'an isolated build needs explicit credentials and a non-production origin',
    () {
      const production = 'https://${AppEnvironment.productionSupabaseHost}';
      for (final endpoint in [
        '',
        production,
        '$production.',
        'https://www.bilhealth.com.',
        'https://credential@isolated.example.invalid',
        'https://isolated.example.invalid?unrelated=value',
        'http://isolated.example.invalid',
      ]) {
        expect(ready(endpoint), isFalse, reason: endpoint);
      }
      expect(ready('https://isolated.example.invalid', key: ''), isFalse);
      expect(ready('https://isolated.example.invalid', cloud: false), isFalse);
      expect(ready('https://isolated.example.invalid'), isTrue);
      expect(ready('http://127.0.0.1:54321'), isTrue);
    },
  );

  test(
    'an explicitly requested AdMob QA session uses its exact private origin',
    () {
      expect(ready(privateAdsOrigin, mode: 'demo'), isTrue);
      expect(ready(privateAdsOrigin, mode: 'no-fill'), isTrue);
      expect(ready('https://192.168.42.9', mode: 'demo'), isFalse);
      expect(ready(privateAdsOrigin, mode: 'typo'), isFalse);
    },
  );

  test(
    'compiled QA defaults cannot silently select the production backend',
    () {
      const profile = String.fromEnvironment(
        'BIL_ENVIRONMENT',
        defaultValue: 'development',
      );
      final isolated = const {'testing', 'staging', 'qa'}.contains(profile);
      if (!const bool.hasEnvironment('SUPABASE_URL')) {
        expect(
          AppEnvironment.supabaseUrl,
          isolated ? isEmpty : contains(AppEnvironment.productionSupabaseHost),
        );
      } else {
        expect(
          AppEnvironment.supabaseUrl,
          const String.fromEnvironment('SUPABASE_URL'),
        );
      }
      if (!const bool.hasEnvironment('SUPABASE_ANON_KEY')) {
        expect(AppEnvironment.supabaseAnonKey, isolated ? isEmpty : isNotEmpty);
      } else {
        expect(
          AppEnvironment.supabaseAnonKey,
          const String.fromEnvironment('SUPABASE_ANON_KEY'),
        );
      }
    },
  );
}
