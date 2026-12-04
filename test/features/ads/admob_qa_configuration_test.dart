import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/features/ads/domain/ad_policy.dart';
import 'package:body_intelligence_log/features/ads/services/admob_configuration.dart';
import 'package:body_intelligence_log/features/ads/services/admob_contextual_ad_gateway.dart';
import 'package:body_intelligence_log/features/ads/services/admob_qa_configuration.dart';
import 'package:body_intelligence_log/features/ads/services/admob_qa_native_identity.dart';
import 'package:body_intelligence_log/features/ads/services/admob_ump_consent_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _origin = 'https://192.168.24.7:8443';
const _consent = UmpConsentSnapshot(
  phase: UmpConsentPhase.ready,
  canRequestAds: true,
  privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
);

AdMobQaConfiguration _configuration({
  String mode = 'demo',
  String origin = _origin,
  String? supabaseUrl,
  bool testing = true,
  bool external = false,
  List<String> otherServiceUrls = const [],
  String testDeviceId = '',
}) => AdMobQaConfiguration(
  mode: mode,
  isTestingProfile: testing,
  supabaseUrl: supabaseUrl ?? origin,
  isolatedBackendOrigin: origin,
  otherServiceUrls: otherServiceUrls,
  externalIntegrationsEnabled: external,
  testDeviceId: testDeviceId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const privacy = MethodChannel('bil/ads_privacy');
  const sdk = MethodChannel('plugins.flutter.io/google_mobile_ads');

  tearDown(() {
    messenger.setMockMethodCallHandler(privacy, null);
    messenger.setMockMethodCallHandler(sdk, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('private HTTPS and explicit mode are required', () {
    expect(_configuration(mode: '').requested, isFalse);
    expect(_configuration(mode: 'dem0').requested, isTrue);
    expect(_configuration(mode: 'dem0').enabled, isFalse);
    expect(_configuration(testing: false).enabled, isFalse);
    expect(_configuration(external: true).enabled, isFalse);
    expect(_configuration().enabled, isTrue);
    expect(_configuration(mode: 'no-fill').enabled, isTrue);
    expect(_configuration(mode: 'no-fill').simulatesNoFill, isTrue);
  });

  for (final origin in [
    'https://bilhealth.com',
    'https://tgmanzhqulksykhslrzb.supabase.co',
    'http://192.168.24.7:8443',
    'https://8.8.8.8',
    'https://127.0.0.1.example.com',
    'https://192.168.24.7@bilhealth.com',
    'https://bilhealth.com@192.168.24.7',
    'https://192.168.24.7?redirect=production',
    'https://172.32.1.1',
    'https://192.168.25.300',
  ]) {
    test('QA rejects $origin', () {
      expect(_configuration(origin: origin).enabled, isFalse);
    });
  }

  test(
    'all configured service URLs must remain on a single private origin',
    () {
      expect(_configuration(supabaseUrl: '').enabled, isFalse);
      expect(_configuration(supabaseUrl: '$_origin/extra').enabled, isFalse);
      expect(
        _configuration(supabaseUrl: 'https://192.168.24.7').enabled,
        isFalse,
      );
      expect(
        _configuration(otherServiceUrls: ['$_origin/vision', '']).enabled,
        isTrue,
      );
      expect(
        _configuration(
          otherServiceUrls: ['https://public.example.org/ai'],
        ).enabled,
        isFalse,
      );
    },
  );

  test(
    'native sample app and separate package identity are both required',
    () async {
      final config = _configuration();
      expect(
        await verifyAdMobQaNativeIdentity(
          configuration: config,
          platformOverride: TargetPlatform.iOS,
        ),
        isFalse,
      );
      messenger.setMockMethodCallHandler(
        privacy,
        (_) async => {
          'packageName': AdMobQaConfiguration.applicationId,
          'appId': AdMobQaConfiguration.iosSampleApp,
        },
      );
      expect(
        await verifyAdMobQaNativeIdentity(
          configuration: config,
          platformOverride: TargetPlatform.iOS,
        ),
        isTrue,
      );
      expect(
        await verifyAdMobQaNativeIdentity(
          configuration: config,
          platformOverride: TargetPlatform.android,
        ),
        isFalse,
      );
      messenger.setMockMethodCallHandler(
        privacy,
        (_) async => {
          'packageName': 'com.bilhealth.bodyintelligencelog',
          'appId': AdMobQaConfiguration.iosSampleApp,
        },
      );
      expect(
        await verifyAdMobQaNativeIdentity(
          configuration: config,
          platformOverride: TargetPlatform.iOS,
        ),
        isFalse,
      );
    },
  );

  test('inspector is opt-in for demo with a well-formed test device only', () {
    const id = '12345678901234567890abcdefabcdef';
    expect(_configuration().inspectorEnabled, isFalse);
    expect(_configuration(testDeviceId: 'wrong').enabled, isFalse);
    expect(
      _configuration(mode: 'no-fill', testDeviceId: id).inspectorEnabled,
      isFalse,
    );
    expect(_configuration(testDeviceId: id).inspectorEnabled, isTrue);
    expect(
      _configuration().matchesNativeIdentity(
        platform: BilAdPlatform.android,
        packageName: AdMobQaConfiguration.applicationId,
        appId: AdMobQaConfiguration.androidSampleApp,
      ),
      isTrue,
    );
  });

  test('compiled mode cannot request ads with an ineligible account', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final nativeCalls = <String>[];
    for (final channel in [sdk, privacy]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        nativeCalls.add(call.method);
        return null;
      });
    }
    final consent = _StubConsent(true);
    final gateway = AdMobContextualAdGateway(
      configuredOverride: true,
      adultConfirmed: () => false,
      accountKey: () => 'verified-paid-owner',
      umpConsent: consent,
    );
    addTearDown(gateway.dispose);
    expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
    expect(await gateway.openQaInspector(), isFalse);
    expect(consent.verifications, 0);
    expect(nativeCalls, isEmpty);
  });

  for (final allowed in [true, false]) {
    test(
      'no-fill QA preserves live consent result $allowed without ad calls',
      () async {
        final qa = AppEnvironment.adMobQa;
        if (!qa.requested) {
          expect(qa.enabled, isFalse);
          return;
        }
        expect(qa.enabled && qa.simulatesNoFill, isTrue);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        messenger.setMockMethodCallHandler(privacy, (call) async {
          expect(call.method, 'adMobQaIdentity');
          return {
            'packageName': AdMobQaConfiguration.applicationId,
            'appId': AdMobQaConfiguration.androidSampleApp,
          };
        });
        final adCalls = <String>[];
        messenger.setMockMethodCallHandler(sdk, (call) async {
          adCalls.add(call.method);
          return null;
        });
        final consent = _StubConsent(allowed);
        final gateway = AdMobContextualAdGateway(
          adultConfirmed: () => true,
          accountKey: () => 'verified-free-qa-owner',
          umpConsent: consent,
        );
        addTearDown(gateway.dispose);
        expect(gateway.isConfigured, isTrue);
        expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
        expect(consent.verifications, 1);
        expect(await gateway.openQaInspector(), isFalse);
        expect(adCalls, isEmpty);
      },
    );
  }
}

final class _StubConsent implements UmpConsentCoordinator {
  _StubConsent(this.allowed);
  final bool allowed;
  int verifications = 0;

  @override
  bool get isApplicable => true;

  @override
  UmpConsentSnapshot get snapshot =>
      allowed ? _consent : const UmpConsentSnapshot.uninitialized();

  @override
  Future<UmpConsentSnapshot> verifyCanRequestAds({
    bool Function()? stillEligible,
  }) async {
    verifications++;
    return snapshot;
  }

  @override
  Future<UmpConsentSnapshot> refresh({
    bool force = false,
    bool Function()? stillEligible,
  }) async => snapshot;

  @override
  Future<UmpConsentSnapshot> showPrivacyOptions() async => snapshot;
}
