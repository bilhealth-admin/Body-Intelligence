import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:body_intelligence_log/features/ads/advertising_privacy_page.dart';
import 'package:body_intelligence_log/features/ads/domain/ad_policy.dart';
import 'package:body_intelligence_log/features/ads/presentation/ad_runtime_bootstrap.dart';
import 'package:body_intelligence_log/features/ads/services/admob_contextual_ad_gateway.dart';
import 'package:body_intelligence_log/features/ads/services/admob_ump_consent_gate.dart';
import 'package:body_intelligence_log/features/commerce/presentation/app_purchase_presentation_routes.dart';
import 'package:body_intelligence_log/shared/consent/consent_presentation_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final nativeStatusMessenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const nativeStatusChannel = MethodChannel('bil/ads_privacy');
  setUp(() {
    nativeStatusMessenger.setMockMethodCallHandler(
      nativeStatusChannel,
      (_) async => {'trackingAuthorizationStatus': 'authorized'},
    );
  });
  tearDown(
    () => nativeStatusMessenger.setMockMethodCallHandler(
      nativeStatusChannel,
      null,
    ),
  );
  test('UMP supports Android and iOS, never desktop or web', () {
    for (final platform in TargetPlatform.values) {
      expect(
        AdMobUmpConsentGate.supportsPlatform(platform),
        platform == TargetPlatform.android || platform == TargetPlatform.iOS,
      );
      expect(
        AdMobUmpConsentGate.supportsPlatform(platform, isWeb: true),
        isFalse,
      );
    }
  });
  for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
    group('final provider boundary on ${target.name}', () {
      setUp(() => debugDefaultTargetPlatformOverride = target);
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      test('blocked consent never initializes the SDK', () async {
        final consent = _FakeCoordinator(
          const UmpConsentSnapshot.uninitialized(),
        );
        final gateway = AdMobContextualAdGateway(
          configuredOverride: true,
          umpConsent: consent,
          adultConfirmed: () => true,
          accountKey: () => 'free-a',
        );
        expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
        expect(consent.verifyCalls, 1);
      });

      test('missing account never initializes consent or SDK', () async {
        final consent = _FakeCoordinator(
          const UmpConsentSnapshot.uninitialized(),
        );
        final gateway = AdMobContextualAdGateway(
          configuredOverride: true,
          umpConsent: consent,
          adultConfirmed: () => true,
        );
        expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
        expect(consent.verifyCalls, 0);
      });

      test(
        'paid or otherwise ineligible account never starts consent',
        () async {
          final consent = _FakeCoordinator(
            const UmpConsentSnapshot.uninitialized(),
          );
          final gateway = AdMobContextualAdGateway(
            configuredOverride: true,
            umpConsent: consent,
            adultConfirmed: () => false,
            accountKey: () => 'premium-owner',
          );
          expect(
            await gateway.loadBanner(AdPlacement.generalDiscovery),
            isNull,
          );
          expect(consent.verifyCalls, 0);
        },
      );

      test(
        'account switch while waiting for UMP invalidates the request',
        () async {
          var owner = 'free-a';
          final consent = _FakeCoordinator(
            const UmpConsentSnapshot(
              phase: UmpConsentPhase.ready,
              canRequestAds: true,
              privacyOptionsRequirement:
                  UmpPrivacyOptionsRequirement.notRequired,
            ),
          );
          consent.onVerify = () => owner = 'free-b';
          final gateway = AdMobContextualAdGateway(
            configuredOverride: true,
            umpConsent: consent,
            adultConfirmed: () => true,
            accountKey: () => owner,
          );
          expect(
            await gateway.loadBanner(AdPlacement.generalDiscovery),
            isNull,
          );
          expect(consent.verifyCalls, 1);
        },
      );

      test('upgrade while waiting for UMP invalidates the request', () async {
        var eligible = true;
        final consent = _FakeCoordinator(
          const UmpConsentSnapshot(
            phase: UmpConsentPhase.ready,
            canRequestAds: true,
            privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
          ),
        );
        consent.onVerify = () => eligible = false;
        final gateway = AdMobContextualAdGateway(
          configuredOverride: true,
          umpConsent: consent,
          adultConfirmed: () => eligible,
          accountKey: () => 'free-a',
        );
        expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
        expect(consent.verifyCalls, 1);
      });

      test('sensitive placement never reaches consent or SDK', () async {
        final consent = _FakeCoordinator(
          const UmpConsentSnapshot.uninitialized(),
        );
        final gateway = AdMobContextualAdGateway(
          configuredOverride: true,
          umpConsent: consent,
          adultConfirmed: () => true,
          accountKey: () => 'free-a',
        );
        expect(await gateway.loadBanner(AdPlacement.connectedHealth), isNull);
        expect(consent.verifyCalls, 0);
      });
    });
  }

  test('UMP must authorize before the contextual ad boundary opens', () async {
    final platform = _FakeUmpPlatform(
      canRequest: true,
      privacyRequirement: UmpPrivacyOptionsRequirement.required,
    );
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);

    final snapshot = await gate.refresh(force: true);

    expect(platform.updateCalls, 1);
    expect(platform.formCalls, 1);
    expect(snapshot.phase, UmpConsentPhase.ready);
    expect(snapshot.canRequestAds, isTrue);
    expect(snapshot.privacyOptionsRequired, isTrue);
  });

  test('banner consent waits for the existing backup choice', () async {
    final decision = Completer<void>();
    addTearDown(() {
      if (!decision.isCompleted) decision.complete();
    });
    final backup = bilConsentPresentationQueue.run(() => decision.future);
    final platform = _FakeUmpPlatform(canRequest: true);
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);
    final request = gate.verifyCanRequestAds();

    await Future<void>.delayed(Duration.zero);
    expect(platform.updateCalls, 0);
    expect(platform.formCalls, 0);
    decision.complete();
    await backup;
    expect((await request).canRequestAds, isTrue);
    expect(platform.formCalls, 1);
  });

  test('backup choice waits for an open Google consent form', () async {
    final decision = Completer<void>();
    addTearDown(() {
      if (!decision.isCompleted) decision.complete();
    });
    final platform = _FakeUmpPlatform(canRequest: true)..pendingForm = decision;
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);
    final request = gate.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(platform.formCalls, 1);

    var presented = false;
    final backup = bilConsentPresentationQueue.run(() async {
      presented = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(presented, isFalse);

    decision.complete();
    await request;
    await backup;
    expect(presented, isTrue);
  });

  test('UMP error fails closed without an ad request grant', () async {
    final platform = _FakeUmpPlatform()..failure = StateError('offline');
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);

    final snapshot = await gate.refresh(force: true);

    expect(snapshot.phase, UmpConsentPhase.blocked);
    expect(snapshot.canRequestAds, isFalse);
    expect(snapshot.failure, isA<StateError>());
  });

  test('unsupported UMP boundary remains not applicable and closed', () async {
    final platform = _FakeUmpPlatform(canRequest: true);
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: false);

    final snapshot = await gate.refresh(force: true);

    expect(snapshot.phase, UmpConsentPhase.notApplicable);
    expect(snapshot.canRequestAds, isFalse);
    expect(platform.updateCalls, 0);
  });

  test('privacy-options form is re-evaluated before ads resume', () async {
    final platform = _FakeUmpPlatform(
      canRequest: true,
      privacyRequirement: UmpPrivacyOptionsRequirement.required,
    );
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);
    await gate.refresh(force: true);

    platform.canRequest = false;
    final snapshot = await gate.showPrivacyOptions();

    expect(platform.privacyFormCalls, 1);
    expect(snapshot.canRequestAds, isFalse);
  });

  test(
    'required-form failure blocks before canRequestAds is consulted',
    () async {
      final platform = _FakeUmpPlatform(canRequest: true)
        ..formFailure = StateError('form failed');
      final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);

      final snapshot = await gate.refresh(force: true);

      expect(snapshot.phase, UmpConsentPhase.blocked);
      expect(snapshot.canRequestAds, isFalse);
      expect(platform.canRequestCalls, 0);
    },
  );

  test('parallel callers share one consent-information update', () async {
    final pending = Completer<void>();
    final platform = _FakeUmpPlatform()..pendingUpdate = pending;
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);

    final first = gate.refresh();
    final second = gate.refresh();
    expect(platform.updateCalls, 1);
    pending.complete();
    await Future.wait([first, second]);

    expect(platform.updateCalls, 1);
  });

  test(
    'account change during UMP update prevents the old consent form',
    () async {
      final pending = Completer<void>();
      final platform = _FakeUmpPlatform(canRequest: true)
        ..pendingUpdate = pending;
      final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);
      var currentOwner = 'first';

      final oldAccount = gate.refresh(
        stillEligible: () => currentOwner == 'first',
      );
      expect(platform.updateCalls, 1);

      currentOwner = 'second';
      final newAccount = gate.refresh(
        stillEligible: () => currentOwner == 'second',
      );
      expect(platform.updateCalls, 1);

      pending.complete();

      final oldSnapshot = await oldAccount;
      final newSnapshot = await newAccount;
      expect(oldSnapshot.phase, UmpConsentPhase.blocked);
      expect(oldSnapshot.canRequestAds, isFalse);
      expect(newSnapshot.phase, UmpConsentPhase.ready);
      expect(newSnapshot.canRequestAds, isTrue);
      expect(platform.updateCalls, 2);
      expect(platform.formCalls, 1);
      expect(platform.canRequestCalls, 1);
    },
  );

  testWidgets(
    'launch ignores legacy BIL switches and starts UMP for adult Free',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'bil.advertising.contextual_consent.v1': 'declined',
        'bil.advertising.adult_confirmation.v1': false,
      });
      final coordinator = _FakeCoordinator(
        const UmpConsentSnapshot(
          phase: UmpConsentPhase.ready,
          canRequestAds: false,
          privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: BilMobileUmpBootstrap(
              enabled: true,
              audienceEligible: true,
              accountKey: 'free-a',
              coordinator: coordinator,
              child: const Text('BIL'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(coordinator.refreshCalls, 1);
      expect(coordinator.lastForce, isTrue);
    },
  );

  group('automatic foreground tracking authorization', () {
    Widget app(_FakeCoordinator coordinator) => ProviderScope(
      child: MaterialApp(
        home: BilMobileUmpBootstrap(
          enabled: true,
          audienceEligible: true,
          accountKey: 'free-a',
          coordinator: coordinator,
          child: const Text('BIL'),
        ),
      ),
    );

    testWidgets('iOS waits for an active launch before checking ATT', (
      tester,
    ) async {
      final coordinator = _FakeCoordinator(
        const UmpConsentSnapshot.uninitialized(),
      );
      final calls = <String>[];
      nativeStatusMessenger.setMockMethodCallHandler(nativeStatusChannel, (
        call,
      ) async {
        calls.add(call.method);
        return {
          'trackingAuthorizationStatus':
              call.method == 'iosAdPrivacyStatus' && calls.length == 1
              ? 'notDetermined'
              : 'authorized',
        };
      });

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpWidget(app(coordinator));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(coordinator.refreshCalls, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(calls, [
        'iosAdPrivacyStatus',
        'requestIosAdTrackingAuthorization',
        'iosAdPrivacyStatus',
      ]);
      expect(coordinator.refreshCalls, 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    for (final popupBeforeEligibility in [true, false]) {
      testWidgets(
        popupBeforeEligibility
            ? 'iOS waits to check privacy until an existing Flutter dialog closes'
            : 'iOS defers an ATT request when a Flutter dialog opens during status check',
        (tester) async {
          final coordinator = _FakeCoordinator(
            const UmpConsentSnapshot.uninitialized(),
          );
          final owner = ValueNotifier<String?>(null);
          addTearDown(owner.dispose);
          final calls = <String>[];
          final firstStatus = Completer<void>();
          var authorized = false;
          nativeStatusMessenger.setMockMethodCallHandler(nativeStatusChannel, (
            call,
          ) async {
            calls.add(call.method);
            if (call.method == 'requestIosAdTrackingAuthorization') {
              authorized = true;
            } else if (calls.length == 1 && !popupBeforeEligibility) {
              await firstStatus.future;
            }
            return {
              'trackingAuthorizationStatus': authorized
                  ? 'authorized'
                  : 'notDetermined',
            };
          });
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpWidget(
            ProviderScope(
              child: ValueListenableBuilder<String?>(
                valueListenable: owner,
                builder: (context, account, child) => BilMobileUmpBootstrap(
                  enabled: true,
                  audienceEligible: account != null,
                  accountKey: account,
                  coordinator: coordinator,
                  child: child!,
                ),
                child: MaterialApp(
                  navigatorObservers: [bilStorePresentationRouteObserver],
                  home: Builder(
                    builder: (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: const Text('Backup privacy'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: const Text('Close privacy dialog'),
                              ),
                            ],
                          ),
                        ),
                        child: const Text('Open backup privacy'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (!popupBeforeEligibility) {
            owner.value = 'free-a';
            await tester.pumpAndSettle();
            expect(calls, ['iosAdPrivacyStatus']);
          }
          await tester.tap(find.text('Open backup privacy'));
          await tester.pumpAndSettle();
          expect(bilStorePresentationRouteObserver.blocked, isTrue);
          if (popupBeforeEligibility) {
            owner.value = 'free-a';
          } else {
            firstStatus.complete();
          }
          await tester.pumpAndSettle();
          expect(
            calls,
            popupBeforeEligibility ? isEmpty : ['iosAdPrivacyStatus'],
          );
          expect(coordinator.refreshCalls, 0);

          await tester.tap(find.text('Close privacy dialog'));
          await tester.pumpAndSettle();
          expect(calls, [
            if (!popupBeforeEligibility) 'iosAdPrivacyStatus',
            'iosAdPrivacyStatus',
            'requestIosAdTrackingAuthorization',
            'iosAdPrivacyStatus',
          ]);
          expect(coordinator.refreshCalls, 1);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      );
    }

    testWidgets(
      'iOS foreground transitions during a pending ATT sheet preserve one request',
      (tester) async {
        final coordinator = _FakeCoordinator(
          const UmpConsentSnapshot.uninitialized(),
        );
        final decision = Completer<String>();
        var status = 'notDetermined';
        var authorizationCalls = 0;
        nativeStatusMessenger.setMockMethodCallHandler(nativeStatusChannel, (
          call,
        ) async {
          if (call.method == 'requestIosAdTrackingAuthorization') {
            authorizationCalls++;
            status = await decision.future;
          }
          return {'trackingAuthorizationStatus': status};
        });

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(app(coordinator));
        await tester.pumpAndSettle();
        expect(authorizationCalls, 1);
        expect(coordinator.refreshCalls, 0);

        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pumpAndSettle();
          expect(authorizationCalls, 1);
          expect(coordinator.refreshCalls, 0);
        }

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        decision.complete('authorized');
        await tester.pumpAndSettle();
        expect(coordinator.refreshCalls, 0);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(authorizationCalls, 1);
        expect(coordinator.refreshCalls, 1);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets(
      'iOS rereads unresolved ATT only after a real background visit',
      (tester) async {
        final coordinator = _FakeCoordinator(
          const UmpConsentSnapshot.uninitialized(),
        );
        var status = 'notDetermined';
        var authorizationCalls = 0;
        nativeStatusMessenger.setMockMethodCallHandler(nativeStatusChannel, (
          call,
        ) async {
          if (call.method == 'requestIosAdTrackingAuthorization') {
            authorizationCalls++;
          }
          return {'trackingAuthorizationStatus': status};
        });

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(app(coordinator));
        await tester.pumpAndSettle();
        expect(authorizationCalls, 1);
        expect(coordinator.refreshCalls, 0);

        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pumpAndSettle();
        }
        expect(authorizationCalls, 1);
        expect(coordinator.refreshCalls, 0);

        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
        expect(authorizationCalls, 2);
        expect(coordinator.refreshCalls, 0);

        status = 'authorized';
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(authorizationCalls, 2);
        expect(coordinator.refreshCalls, 1);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets(
      'Android inactive startup still enters UMP without checking ATT',
      (tester) async {
        final coordinator = _FakeCoordinator(
          const UmpConsentSnapshot.uninitialized(),
        );
        final calls = <String>[];
        nativeStatusMessenger.setMockMethodCallHandler(nativeStatusChannel, (
          call,
        ) async {
          calls.add(call.method);
          return {'trackingAuthorizationStatus': 'notDetermined'};
        });

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpWidget(app(coordinator));
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
        expect(coordinator.refreshCalls, 1);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(coordinator.refreshCalls, 1);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  });

  testWidgets('unknown age never starts UMP and remains fail closed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'bil.advertising.contextual_consent.v1': 'contextual_only',
    });
    final coordinator = _FakeCoordinator(
      const UmpConsentSnapshot.uninitialized(),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: BilMobileUmpBootstrap(
            enabled: true,
            audienceEligible: false,
            accountKey: 'free-a',
            coordinator: coordinator,
            child: const Text('BIL'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(coordinator.refreshCalls, 0);
  });

  testWidgets('disabled platform bootstrap never starts consent', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'bil.advertising.contextual_consent.v1': 'contextual_only',
      'bil.advertising.adult_confirmation.v1': true,
    });
    final coordinator = _FakeCoordinator(
      const UmpConsentSnapshot.uninitialized(),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: BilMobileUmpBootstrap(
            enabled: false,
            audienceEligible: true,
            accountKey: 'free-a',
            coordinator: coordinator,
            child: const Text('BIL'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(coordinator.refreshCalls, 0);
  });

  testWidgets('account switch forces a new UMP refresh without Guest carry', (
    tester,
  ) async {
    final coordinator = _FakeCoordinator(
      const UmpConsentSnapshot(
        phase: UmpConsentPhase.ready,
        canRequestAds: true,
        privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
      ),
    );

    Widget app({required bool eligible, required String? owner}) =>
        ProviderScope(
          child: MaterialApp(
            home: BilMobileUmpBootstrap(
              enabled: true,
              audienceEligible: eligible,
              accountKey: owner,
              coordinator: coordinator,
              child: const Text('BIL'),
            ),
          ),
        );

    await tester.pumpWidget(app(eligible: true, owner: 'free-a'));
    await tester.pumpAndSettle();
    expect(coordinator.refreshCalls, 1);

    await tester.pumpWidget(app(eligible: false, owner: null));
    await tester.pumpAndSettle();
    expect(coordinator.refreshCalls, 1);

    await tester.pumpWidget(app(eligible: true, owner: 'free-b'));
    await tester.pumpAndSettle();
    expect(coordinator.refreshCalls, 2);
  });

  test(
    'gateway exits before Mobile Ads initialization when UMP blocks',
    () async {
      final coordinator = _FakeCoordinator(
        const UmpConsentSnapshot(
          phase: UmpConsentPhase.blocked,
          canRequestAds: false,
          privacyOptionsRequirement: UmpPrivacyOptionsRequirement.unknown,
        ),
      );
      final gateway = AdMobContextualAdGateway(
        configuredOverride: true,
        umpConsent: coordinator,
        adultConfirmed: () => true,
        accountKey: () => 'adult-free',
      );

      expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
      expect(coordinator.verifyCalls, 1);
    },
  );

  test(
    'gateway never starts UMP when adult eligibility is not confirmed',
    () async {
      final coordinator = _FakeCoordinator(
        const UmpConsentSnapshot(
          phase: UmpConsentPhase.ready,
          canRequestAds: true,
          privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
        ),
      );
      final gateway = AdMobContextualAdGateway(
        configuredOverride: true,
        umpConsent: coordinator,
        adultConfirmed: () => false,
        accountKey: () => 'adult-free',
      );

      expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
      expect(coordinator.verifyCalls, 0);
    },
  );

  test('gateway re-checks live canRequestAds before every request', () async {
    final platform = _FakeUmpPlatform(canRequest: false);
    final gate = AdMobUmpConsentGate(platform: platform, isApplicable: true);
    await gate.refresh(force: true);
    final initialChecks = platform.canRequestCalls;
    final gateway = AdMobContextualAdGateway(
      configuredOverride: true,
      umpConsent: gate,
      adultConfirmed: () => true,
      accountKey: () => 'adult-free',
    );

    expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
    expect(await gateway.loadBanner(AdPlacement.generalDiscovery), isNull);
    expect(platform.canRequestCalls, initialChecks + 2);
  });

  testWidgets('Advertising Privacy exposes required Google privacy options', (
    tester,
  ) async {
    final coordinator = _FakeCoordinator(
      const UmpConsentSnapshot(
        phase: UmpConsentPhase.ready,
        canRequestAds: true,
        privacyOptionsRequirement: UmpPrivacyOptionsRequirement.required,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: AdvertisingPrivacyPage(umpConsentCoordinator: coordinator),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final options = find.byKey(const Key('advertising-google-privacy-options'));
    expect(options, findsOneWidget);
    await tester.tap(options);
    await tester.pumpAndSettle();
    expect(coordinator.privacyCalls, 1);
  });
}

final class _FakeUmpPlatform implements UmpPlatformBridge {
  _FakeUmpPlatform({
    this.canRequest = false,
    this.privacyRequirement = UmpPrivacyOptionsRequirement.notRequired,
  });

  bool canRequest;
  UmpPrivacyOptionsRequirement privacyRequirement;
  Object? failure;
  Object? formFailure;
  Completer<void>? pendingUpdate;
  Completer<void>? pendingForm;
  int updateCalls = 0;
  int formCalls = 0;
  int privacyFormCalls = 0;
  int canRequestCalls = 0;

  @override
  Future<bool> canRequestAds() async {
    canRequestCalls++;
    return canRequest;
  }

  @override
  Future<UmpPrivacyOptionsRequirement> getPrivacyOptionsRequirement() async =>
      privacyRequirement;

  @override
  Future<void> loadAndShowConsentFormIfRequired({
    bool Function()? stillEligible,
  }) async {
    formCalls++;
    final error = formFailure;
    if (error != null) throw error;
    await pendingForm?.future;
  }

  @override
  Future<void> requestConsentInfoUpdate({
    bool Function()? stillEligible,
  }) async {
    updateCalls++;
    final error = failure;
    if (error != null) throw error;
    await pendingUpdate?.future;
  }

  @override
  Future<void> showPrivacyOptionsForm() async {
    privacyFormCalls++;
  }
}

final class _FakeCoordinator implements UmpConsentCoordinator {
  _FakeCoordinator(this.value);

  UmpConsentSnapshot value;
  int refreshCalls = 0;
  int verifyCalls = 0;
  int privacyCalls = 0;
  bool lastForce = false;
  void Function()? onVerify;

  @override
  bool get isApplicable => true;

  @override
  UmpConsentSnapshot get snapshot => value;

  @override
  Future<UmpConsentSnapshot> refresh({
    bool force = false,
    bool Function()? stillEligible,
  }) async {
    refreshCalls++;
    lastForce = force;
    return value;
  }

  @override
  Future<UmpConsentSnapshot> verifyCanRequestAds({
    bool Function()? stillEligible,
  }) async {
    verifyCalls++;
    onVerify?.call();
    return value;
  }

  @override
  Future<UmpConsentSnapshot> showPrivacyOptions() async {
    privacyCalls++;
    return value;
  }
}
