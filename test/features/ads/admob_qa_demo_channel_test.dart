import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/features/ads/domain/ad_policy.dart';
import 'package:body_intelligence_log/features/ads/services/admob_configuration.dart';
import 'package:body_intelligence_log/features/ads/services/admob_contextual_ad_gateway.dart';
import 'package:body_intelligence_log/features/ads/services/admob_qa_configuration.dart';
import 'package:body_intelligence_log/features/ads/services/admob_ump_consent_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// Inspect the plugin's real channel codec with a mocked platform.
// ignore: implementation_imports
import 'package:google_mobile_ads/src/ad_instance_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const privacy = MethodChannel('bil/ads_privacy');
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test(
      'QA demo uses the $platform sample unit and test-only Inspector',
      () async {
        final qa = AppEnvironment.adMobQa;
        final gateway = AdMobContextualAdGateway(
          useTestUnits: false,
          umpConsent: _AllowedConsent(),
          adultConfirmed: () => true,
          accountKey: () => 'verified-free-qa-owner',
        );
        addTearDown(gateway.dispose);
        if (!qa.requested) {
          expect(gateway.canOpenQaInspector, isFalse);
          return;
        }
        expect(qa.inspectorEnabled, isTrue);
        final android = platform == TargetPlatform.android;
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        instanceManager = AdInstanceManager(
          'plugins.flutter.io/google_mobile_ads',
        );
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(instanceManager.channel, null),
        );
        addTearDown(() => messenger.setMockMethodCallHandler(privacy, null));
        messenger.setMockMethodCallHandler(
          privacy,
          (call) async => call.method == 'adMobQaIdentity'
              ? {
                  'packageName': AdMobQaConfiguration.applicationId,
                  'appId': android
                      ? AdMobQaConfiguration.androidSampleApp
                      : AdMobQaConfiguration.iosSampleApp,
                }
              : {'trackingAuthorizationStatus': 'authorized'},
        );
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(instanceManager.channel, (
          call,
        ) async {
          calls.add(call);
          if (call.method == 'MobileAds#initialize') {
            return InitializationStatus(<String, AdapterStatus>{});
          }
          if (call.method == 'loadBannerAd') {
            await messenger.handlePlatformMessage(
              instanceManager.channel.name,
              instanceManager.channel.codec.encodeMethodCall(
                MethodCall('onAdEvent', {
                  'adId': (call.arguments as Map)['adId'],
                  'eventName': 'onAdLoaded',
                }),
              ),
              (_) {},
            );
          }
          return null;
        });
        final handle = await gateway.loadBanner(AdPlacement.generalDiscovery);
        expect(handle, isNotNull);
        expect(await gateway.openQaInspector(), isTrue);
        expect(
          calls
              .where((call) => call.method != '_init')
              .map((call) => call.method),
          [
            if (!android) 'MobileAds#setSameAppKeyEnabled',
            'MobileAds#disableMediationInitialization',
            'MobileAds#updateRequestConfiguration',
            'MobileAds#initialize',
            'loadBannerAd',
            'MobileAds#openAdInspector',
          ],
        );
        final load = calls.singleWhere((call) => call.method == 'loadBannerAd');
        expect(
          (load.arguments as Map)['adUnitId'],
          android
              ? BilAdMobConfiguration.androidTestBanner
              : BilAdMobConfiguration.iosTestBanner,
        );
        expect(
          ((load.arguments as Map)['request'] as AdRequest).nonPersonalizedAds,
          isTrue,
        );
        handle!.dispose();
        await Future<void>.delayed(Duration.zero);
      },
    );
  }
}

final class _AllowedConsent implements UmpConsentCoordinator {
  @override
  bool get isApplicable => true;
  @override
  UmpConsentSnapshot get snapshot => const UmpConsentSnapshot(
    phase: UmpConsentPhase.ready,
    canRequestAds: true,
    privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
  );
  @override
  Future<UmpConsentSnapshot> refresh({
    bool force = false,
    bool Function()? stillEligible,
  }) async => snapshot;
  @override
  Future<UmpConsentSnapshot> showPrivacyOptions() async => snapshot;
  @override
  Future<UmpConsentSnapshot> verifyCanRequestAds({
    bool Function()? stillEligible,
  }) async => snapshot;
}
