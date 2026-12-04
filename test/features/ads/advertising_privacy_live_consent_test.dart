import 'dart:async';

import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_advertising_disclosure.dart';

import 'package:body_intelligence_log/features/ads/advertising_privacy_page.dart';
import 'package:body_intelligence_log/features/ads/providers/ad_providers.dart';
import 'package:body_intelligence_log/features/ads/services/admob_ump_consent_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  test('ad disclosure separates recorded BIL data from Google SDK data', () {
    final english = advertisingPrivacySurfaceCopy('en')[1];
    final arabic = advertisingPrivacySurfaceCopy('ar')[1];
    expect(english, contains('your recorded health'));
    expect(english, contains('in ad requests'));
    expect(english, contains('Google’s ad SDK may process'));
    expect(
      english,
      contains('approximate location inferred from your IP address'),
    );
    expect(english, isNot(contains('never uses')));
    expect(arabic, contains('بياناتك المسجلة'));
    expect(arabic, contains('ضمن طلبات الإعلانات'));
    expect(arabic, contains('قد تعالج حزمة إعلانات Google'));
    expect(arabic, contains('موقع تقريبي يُستنتج من عنوان IP'));
  });

  test('every production locale reaches its advertising disclosure', () {
    final translations = AdvertisingDisclosureRuntimeCopy.values;
    expect(translations.keys.toSet(), RuntimeCopy.supported);
    final english = translations['en']!;
    for (final locale in RuntimeCopy.supported) {
      final actual = advertisingPrivacySurfaceCopy(locale)[1];
      expect(actual, translations[locale], reason: 'Disclosure for $locale');
      expect(actual.trim(), isNotEmpty);
      expect(actual, contains('Google'));
      expect(actual, contains('IP'));
      if (locale != 'en') expect(actual, isNot(english));
    }
    expect(advertisingPrivacySurfaceCopy('pt_BR')[1], translations['pt-BR']);
    expect(
      advertisingPrivacySurfaceCopy('zh_Hant')[1],
      translations['zh-Hant'],
    );
    expect(
      AdvertisingDisclosureRuntimeCopy.forLocale('ar-EG'),
      translations['ar'],
    );
    expect(
      AdvertisingDisclosureRuntimeCopy.forLocale('ar_SA'),
      translations['ar'],
    );
  });

  testWidgets('English and Arabic pages display the scoped SDK disclosure', (
    tester,
  ) async {
    const ready = UmpConsentSnapshot(
      phase: UmpConsentPhase.ready,
      canRequestAds: false,
      privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
    );
    for (final locale in const [Locale('en'), Locale('ar', 'EG')]) {
      final coordinator = _ControllableCoordinator(ready);
      final expected = AdvertisingDisclosureRuntimeCopy.forLocale(
        locale.toLanguageTag(),
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: locale,
            supportedLocales: [locale],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: AdvertisingPrivacyPage(umpConsentCoordinator: coordinator),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      coordinator.dispose();
    }
  });

  testWidgets('iOS distinguishes Apple tracking from Google consent', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel('bil/ads_privacy');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    for (final (locale, status, title) in const [
      (Locale('en'), 'denied', 'Tracking is off'),
      (Locale('ar'), 'restricted', 'التتبّع متوقف'),
      (Locale('en'), 'authorized', 'Google advertising privacy'),
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'iosAdPrivacyStatus');
        return {'trackingAuthorizationStatus': status};
      });
      final coordinator = _ControllableCoordinator(
        const UmpConsentSnapshot.uninitialized(),
        refreshResult: const UmpConsentSnapshot(
          phase: UmpConsentPhase.blocked,
          canRequestAds: false,
          privacyOptionsRequirement: UmpPrivacyOptionsRequirement.unknown,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registeredAdultFreeAdAudienceProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            locale: locale,
            supportedLocales: [locale],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: AdvertisingPrivacyPage(umpConsentCoordinator: coordinator),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final appleBlocked = status != 'authorized';
      expect(coordinator.refreshCalls, appleBlocked ? 0 : 1);
      expect(
        find.byKey(const Key('advertising-ios-tracking-blocked')),
        appleBlocked ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const Key('advertising-google-consent-blocked')),
        appleBlocked ? findsNothing : findsOneWidget,
      );
      expect(find.text(title), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      coordinator.dispose();
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'privacy options appear when an in-flight startup refresh becomes ready',
    (tester) async {
      final update = Completer<void>();
      final platform = _DeferredUmpPlatform(update.future);
      final coordinator = AdMobUmpConsentGate(
        platform: platform,
        isApplicable: true,
      );
      final refresh = coordinator.refresh(force: true);
      expect(coordinator.snapshot.phase, UmpConsentPhase.updating);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: AdvertisingPrivacyPage(umpConsentCoordinator: coordinator),
          ),
        ),
      );
      expect(
        find.byKey(const Key('advertising-google-privacy-options')),
        findsNothing,
      );

      update.complete();
      await refresh;
      await tester.pump();

      expect(
        find.byKey(const Key('advertising-google-privacy-options')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      coordinator.dispose();
    },
  );

  testWidgets('disposing the page detaches an in-flight consent listener', (
    tester,
  ) async {
    final update = Completer<void>();
    final platform = _DeferredUmpPlatform(update.future);
    final coordinator = AdMobUmpConsentGate(
      platform: platform,
      isApplicable: true,
    );
    final refresh = coordinator.refresh(force: true);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: AdvertisingPrivacyPage(umpConsentCoordinator: coordinator),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());

    update.complete();
    await refresh;
    await tester.pump();

    expect(tester.takeException(), isNull);
    coordinator.dispose();
  });

  testWidgets('rebind ignores completion from the previous coordinator', (
    tester,
  ) async {
    const required = UmpConsentSnapshot(
      phase: UmpConsentPhase.ready,
      canRequestAds: true,
      privacyOptionsRequirement: UmpPrivacyOptionsRequirement.required,
    );
    const notRequired = UmpConsentSnapshot(
      phase: UmpConsentPhase.ready,
      canRequestAds: true,
      privacyOptionsRequirement: UmpPrivacyOptionsRequirement.notRequired,
    );
    final oldPrivacyResult = Completer<UmpConsentSnapshot>();
    final oldCoordinator = _ControllableCoordinator(
      required,
      privacyResult: oldPrivacyResult.future,
    );
    final currentCoordinator = _ControllableCoordinator(notRequired);

    Widget app(UmpConsentCoordinator coordinator) => ProviderScope(
      child: MaterialApp(
        home: AdvertisingPrivacyPage(umpConsentCoordinator: coordinator),
      ),
    );

    await tester.pumpWidget(app(oldCoordinator));
    final options = find.byKey(const Key('advertising-google-privacy-options'));
    expect(options, findsOneWidget);
    await tester.tap(options);
    await tester.pump();

    await tester.pumpWidget(app(currentCoordinator));
    expect(options, findsNothing);

    oldPrivacyResult.complete(required);
    await tester.pump();
    expect(options, findsNothing);

    currentCoordinator.publish(required);
    await tester.pump();
    expect(options, findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    oldCoordinator.dispose();
    currentCoordinator.dispose();
  });
}

final class _ControllableCoordinator extends ChangeNotifier
    implements UmpConsentCoordinator {
  _ControllableCoordinator(
    this._snapshot, {
    this.privacyResult,
    this.refreshResult,
  });
  UmpConsentSnapshot _snapshot;
  final Future<UmpConsentSnapshot>? privacyResult;
  final UmpConsentSnapshot? refreshResult;
  int refreshCalls = 0;

  void publish(UmpConsentSnapshot snapshot) {
    _snapshot = snapshot;
    notifyListeners();
  }

  @override
  bool get isApplicable => true;

  @override
  UmpConsentSnapshot get snapshot => _snapshot;

  @override
  Future<UmpConsentSnapshot> refresh({
    bool force = false,
    bool Function()? stillEligible,
  }) async {
    refreshCalls++;
    return refreshResult ?? _snapshot;
  }

  @override
  Future<UmpConsentSnapshot> showPrivacyOptions() =>
      privacyResult ?? Future.value(_snapshot);

  @override
  Future<UmpConsentSnapshot> verifyCanRequestAds({
    bool Function()? stillEligible,
  }) async => _snapshot;
}

final class _DeferredUmpPlatform implements UmpPlatformBridge {
  const _DeferredUmpPlatform(this.update);

  final Future<void> update;

  @override
  Future<bool> canRequestAds() async => true;

  @override
  Future<UmpPrivacyOptionsRequirement> getPrivacyOptionsRequirement() async =>
      UmpPrivacyOptionsRequirement.required;

  @override
  Future<void> loadAndShowConsentFormIfRequired({
    bool Function()? stillEligible,
  }) async {}

  @override
  Future<void> requestConsentInfoUpdate({bool Function()? stillEligible}) =>
      update;

  @override
  Future<void> showPrivacyOptionsForm() async {}
}
