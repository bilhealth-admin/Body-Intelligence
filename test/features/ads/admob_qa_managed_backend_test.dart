import 'dart:convert';

import 'package:body_intelligence_log/features/ads/services/admob_qa_configuration.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

const _qaOrigin = 'https://abcdefghijklmnopqrst.supabase.co';
const _qaKey = 'sb_publishable_unit_test_key';

void main() {
  AdMobQaConfiguration configuration({
    String origin = _qaOrigin,
    String mode = 'demo',
    String umpDebugGeography = '',
    String umpTestDeviceId = '',
    String testDeviceId = '',
    String? supabaseUrl,
    String pinnedOrigin = _qaOrigin,
    String key = _qaKey,
    String? pinnedDigest,
    List<String> otherServiceUrls = const [],
    bool externalIntegrationsEnabled = false,
  }) => AdMobQaConfiguration(
    mode: mode,
    umpDebugGeography: umpDebugGeography,
    umpTestDeviceId: umpTestDeviceId,
    testDeviceId: testDeviceId,
    isTestingProfile: true,
    supabaseUrl: supabaseUrl ?? origin,
    isolatedBackendOrigin: origin,
    supabaseKey: key,
    approvedManagedOrigin: pinnedOrigin,
    approvedManagedKeySha256: pinnedDigest ?? _digest(_qaKey),
    otherServiceUrls: otherServiceUrls,
    externalIntegrationsEnabled: externalIntegrationsEnabled,
  );

  test('the managed QA project requires its exact origin and client key', () {
    expect(configuration().enabled, isTrue);
    expect(configuration(key: '').enabled, isFalse);
    expect(configuration(key: 'sb_publishable_wrong').enabled, isFalse);
    expect(configuration(pinnedOrigin: '').enabled, isFalse);
    expect(configuration(pinnedDigest: '').enabled, isFalse);
    expect(
      configuration(
        supabaseUrl: 'https://bcdefghijklmnopqrstu.supabase.co',
      ).enabled,
      isFalse,
    );
  });

  test(
    'the production project and credentials with a secret prefix are blocked',
    () {
      const production = 'https://tgmanzhqulksykhslrzb.supabase.co';
      expect(
        configuration(origin: production, pinnedOrigin: production).enabled,
        isFalse,
      );
      const secret = 'sb_secret_fake_unit_test_key';
      expect(
        configuration(key: secret, pinnedDigest: _digest(secret)).enabled,
        isFalse,
      );
    },
  );

  test('additional QA endpoints must stay on the pinned HTTPS origin', () {
    expect(
      configuration(otherServiceUrls: ['$_qaOrigin/functions/v1/qa']).enabled,
      isTrue,
    );
    expect(
      configuration(otherServiceUrls: ['$_qaOrigin:8443/private']).enabled,
      isFalse,
    );
    expect(
      configuration(otherServiceUrls: ['https://bilhealth.com']).enabled,
      isFalse,
    );
    expect(configuration(supabaseUrl: '$_qaOrigin/rest/v1').enabled, isFalse);
    expect(
      configuration(supabaseUrl: '$_qaOrigin?redirect=elsewhere').enabled,
      isFalse,
    );
    expect(configuration(externalIntegrationsEnabled: true).enabled, isFalse);
  });

  test(
    'demo UMP debugging requires an explicit supported region and UMP device together',
    () {
      const device = '0123456789abcdef0123456789abcdef';
      final ordinary = configuration();
      expect(ordinary.enabled, isTrue);
      expect(ordinary.umpDebugRegion, isNull);

      for (final (geography, region) in [
        ('eea', AdMobQaUmpRegion.eea),
        ('regulated-us-state', AdMobQaUmpRegion.regulatedUsState),
        ('other', AdMobQaUmpRegion.other),
      ]) {
        final qa = configuration(
          umpDebugGeography: geography,
          umpTestDeviceId: device,
        );
        expect(qa.enabled, isTrue);
        expect(qa.umpDebugRegion, region);
        expect(qa.inspectorEnabled, isFalse);
      }
      for (final (geography, id) in [
        ('eea', ''),
        ('', device),
        ('misspelled-region', device),
        ('eea', 'malformed'),
      ]) {
        final qa = configuration(
          umpDebugGeography: geography,
          umpTestDeviceId: id,
          testDeviceId: device,
        );
        expect(qa.requested, isTrue);
        expect(
          qa.enabled,
          isFalse,
          reason: 'Invalid explicit UMP configuration must block demo requests',
        );
        expect(qa.umpDebugRegion, isNull);
        expect(qa.inspectorEnabled, isFalse);
      }
      final simulated = configuration(
        mode: 'no-fill',
        umpDebugGeography: 'eea',
        umpTestDeviceId: device,
      );
      expect(simulated.enabled, isTrue);
      expect(simulated.umpDebugRegion, isNull);
      expect(simulated.inspectorEnabled, isFalse);
    },
  );

  test('the existing private host workflow still works', () {
    expect(
      configuration(origin: 'https://192.168.24.7:8443', key: '').enabled,
      isTrue,
    );
    expect(
      configuration(origin: 'https://192.168.24.7.invalid').enabled,
      isFalse,
    );
  });
}

String _digest(String key) => sha256.convert(utf8.encode(key)).toString();
