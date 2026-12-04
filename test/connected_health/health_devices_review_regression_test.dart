import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/paid_plan_catalog.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_value_mask.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_copy.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_page.dart';
import 'package:body_intelligence_log/features/connected_health/providers/connected_health_provider.dart';
import 'package:body_intelligence_log/features/connected_health/providers/fitness_device_provider.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/connected_health_card.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/live_health_watch.dart';
import 'package:body_intelligence_log/features/global_platform/fitness_devices/native_ble_fitness_bridge.dart';
import 'package:body_intelligence_log/features/global_platform/platform/native_platform_bridges.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import '../visual_closure/visual_evidence_font.dart';

const _capture = bool.fromEnvironment('BIL_CAPTURE_HEALTH_REVIEW');

Future<void> _captureSurface(WidgetTester tester, String name) async {
  if (!_capture) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('health-review-capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final target = File(
        'build/diagnostics/health_devices_review_20260909/$name.png',
      );
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

final _now = DateTime(2026, 9, 9, 20, 42);

class _Preferences implements PreferencesRepository {
  @override
  Stream<String?> watch(String key) => Stream.value(null);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ConnectedHealthSignalView _reading(
  String key,
  double value,
  String unit, {
  DateTime? at,
  String source = 'iPhone',
}) => ConnectedHealthSignalView(
  key: key,
  value: value,
  unit: unit,
  source: source,
  observedAt: at ?? _now,
  confidence: 1,
);

ConnectedHealthSnapshot _snapshot(
  TargetPlatform platform,
) => ConnectedHealthSnapshot(
  status: ConnectedHealthStatus.synchronized,
  platformSource: platform == TargetPlatform.iOS
      ? 'Apple Health'
      : 'Health Connect',
  availableSources: [
    platform == TargetPlatform.iOS ? 'Apple Health' : 'Health Connect',
  ],
  signals: [
    _reading('steps', 4321, 'count'),
    _reading('heartRate', 71, 'count/min'),
    _reading('activeEnergy', 415, 'kcal'),
    _reading('sleep', 7.5, 'h'),
    _reading(
      'restingHeartRate',
      66,
      'count/min',
      source: 'com.apple.health.example.long.id',
    ),
    _reading('distance', 21.9, 'm'),
    _reading('hrv', 87.8, 'ms'),
  ],
  // A previous build can have a history missing today, but a current signal.
  stepHistory: [
    _reading(
      'steps',
      9000,
      'count',
      at: _now.subtract(const Duration(days: 1)),
    ),
  ],
  importedCount: 7,
  lastSyncAt: _now.subtract(const Duration(minutes: 16)),
  failureCode: null,
  deviceVerified: true,
  bilReadRequestRecorded: true,
  androidReadPermissionGranted: platform == TargetPlatform.android
      ? true
      : null,
);

class _Gateway implements ConnectedHealthGateway {
  _Gateway(this.value);
  ConnectedHealthSnapshot value;
  int syncs = 0;
  int loads = 0;
  int exports = 0;
  Completer<ConnectedHealthSnapshot>? pending;
  @override
  Future<ConnectedHealthSnapshot> load() async {
    loads++;
    return value;
  }

  @override
  Future<ConnectedHealthSnapshot> synchronize() {
    syncs++;
    return (pending = Completer()).future;
  }

  void finish() {
    value = value.copyWith(lastSyncAt: _now);
    pending!.complete(value);
  }

  @override
  Future<ConnectedHealthSnapshot> requestPermissions() async => value;
  @override
  Future<ConnectedHealthSnapshot> requestWeightWritePermission() async {
    exports++;
    return value;
  }

  @override
  Future<ConnectedHealthSnapshot> revokePermissions() async => value;
  @override
  Future<void> openSystemSettings() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (_capture) setUpAll(loadVisualEvidenceFont);
  for (final language in ['ar', 'en']) {
    testWidgets(
      'passive Bluetooth entitlement reads stay silent in $language at 320/2x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var read = Completer<SubscriptionState>();
        final container = ProviderContainer(
          overrides: [
            preferencesRepositoryProvider.overrideWithValue(_Preferences()),
            connectedHealthGatewayProvider.overrideWithValue(
              _Gateway(_snapshot(TargetPlatform.iOS)),
            ),
            verifiedEntitlementOwnerSeedProvider.overrideWithValue('fixture-a'),
            verifiedEntitlementOwnerProvider.overrideWith(
              (_) => Stream.value('fixture-a'),
            ),
            verifiedEntitlementLoaderProvider.overrideWithValue(
              () => read.future,
            ),
            fitnessDeviceProvider.overrideWith(
              (ref) => FitnessDeviceController(MethodChannelBleFitnessBridge()),
            ),
            liveHealthNowProvider.overrideWithValue(() => _now),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: const ConnectedHealthPage(),
            ),
          ),
        );
        await container.read(connectedHealthProvider.notifier).refresh();
        await tester.pump();
        final button = find.byKey(const Key('scan-fitness-devices-button'));
        await tester.scrollUntilVisible(
          button,
          320,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        final checking = language == 'ar'
            ? 'جارٍ التحقق من الاشتراك'
            : 'Checking subscription';
        expect(find.text(checking), findsNothing);
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
        final free = SubscriptionState(
          plan: CommercePlan.free,
          entitlements: FreePlan.entitlements,
          authority: EntitlementAuthority.verifiedServer,
          isPurchasable: false,
          canRestorePurchases: false,
        );
        read.complete(free);
        await tester.pump();
        await tester.pump();
        final upgrade = find.descendant(
          of: button,
          matching: find.text(language == 'ar' ? 'ترقية' : 'Upgrade'),
        );
        expect(upgrade, findsOneWidget);
        final before = tester.getRect(button);
        read = Completer<SubscriptionState>();
        container.invalidate(verifiedSubscriptionStateProvider);
        await tester.pump();
        await tester.pump();
        expect(
          container.read(verifiedSubscriptionAccessProvider).isLoading,
          isTrue,
        );
        expect(upgrade, findsOneWidget);
        expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
        expect(tester.getRect(button), before);
        expect(find.text(checking), findsNothing);
        read.complete(free);
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
  for (final (locale, label) in [
    (const Locale('en'), 'Continue'),
    (const Locale('ar'), 'متابعة'),
    (const Locale('ja'), '続ける'),
  ]) {
    testWidgets(
      'iOS Bluetooth requests follow the neutral action in ${locale.languageCode}',
      (tester) async {
        const channel = MethodChannel('bil.global/fitness_ble');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'discover' => [
              {
                'id': 'fixture-scale',
                'name': 'Fitness scale',
                'profiles': ['181D'],
              },
            ],
            'deviceStatus' => {'connected': true},
            'readMeasurements' => <Map<String, Object?>>[],
            _ => null,
          };
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesRepositoryProvider.overrideWithValue(_Preferences()),
              connectedHealthGatewayProvider.overrideWithValue(
                _Gateway(_snapshot(TargetPlatform.iOS)),
              ),
              verifiedSubscriptionAccessProvider.overrideWithValue(
                AsyncData(
                  SubscriptionState(
                    plan: CommercePlan.premium,
                    entitlements: PaidPlanCatalog.composedEntitlementsFor(
                      CommercePlan.premium,
                    ),
                    authority: EntitlementAuthority.verifiedServer,
                    isPurchasable: true,
                    canRestorePurchases: true,
                  ),
                ),
              ),
              fitnessDeviceProvider.overrideWith(
                (ref) =>
                    FitnessDeviceController(MethodChannelBleFitnessBridge()),
              ),
            ],
            child: MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: const ConnectedHealthPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scan = find.byKey(const Key('scan-fitness-devices-button'));
        await tester.scrollUntilVisible(
          scan,
          320,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.descendant(of: scan, matching: find.text(label)),
          findsOneWidget,
        );
        await tester.ensureVisible(scan);
        // Render the scroll jump before dispatching the tap.
        await tester.pump();
        final visibleScan = scan.hitTestable();
        expect(visibleScan, findsOneWidget);
        expect(calls, isEmpty);
        await tester.tap(visibleScan);
        await tester.pumpAndSettle();
        expect(calls, ['requestPermissions', 'discover']);

        final device = find.byKey(const Key('fitness-device-fixture-scale'));
        final pair = find.descendant(
          of: device,
          matching: find.widgetWithText(FilledButton, label),
        );
        expect(pair, findsOneWidget);
        await tester.ensureVisible(pair);
        await tester.pump();
        final visiblePair = pair.hitTestable();
        expect(visiblePair, findsOneWidget);
        expect(calls, ['requestPermissions', 'discover']);
        await tester.tap(visiblePair);
        await tester.pumpAndSettle();
        expect(calls, [
          'requestPermissions',
          'discover',
          'requestPermissions',
          'pair',
          'deviceStatus',
          'readMeasurements',
        ]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }

  for (final (platform, plan) in [
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android])
      for (final plan in [CommercePlan.premium, CommercePlan.free])
        (platform, plan),
  ]) {
    for (final (locale, narrow, dark) in [
      for (final locale in AppLocalizations.supportedLocales)
        (locale, false, false),
      for (final locale in [const Locale('ar'), const Locale('en')])
        for (final dark in [false, true]) (locale, true, dark),
    ]) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      final variantTag =
          '$tag${narrow ? '_narrow_320_2x_${dark ? 'dark' : 'light'}' : ''}';
      testWidgets(
        '${platform.name}/$variantTag/${plan.name} manual refresh, phone steps, navigation and uncluttered readings',
        (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          tester.view.physicalSize = Size(narrow ? 320 : 390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final gateway = _Gateway(_snapshot(platform));
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConnectedHealthCard(
                      languageCode: tag,
                      compact: true,
                      dashboardCompact: true,
                    ),
                  ),
                ),
              ),
              GoRoute(
                path: '/connected-health',
                builder: (_, _) => const ConnectedHealthPage(),
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                preferencesRepositoryProvider.overrideWithValue(_Preferences()),
                connectedHealthGatewayProvider.overrideWithValue(gateway),
                fitnessDeviceProvider.overrideWith(
                  (ref) =>
                      FitnessDeviceController(MethodChannelBleFitnessBridge()),
                ),
                verifiedSubscriptionStateProvider.overrideWith(
                  (ref) async => SubscriptionState(
                    plan: plan,
                    entitlements: plan == CommercePlan.free
                        ? FreePlan.createState().entitlements
                        : PaidPlanCatalog.composedEntitlementsFor(plan),
                    authority: EntitlementAuthority.verifiedServer,
                    isPurchasable: true,
                    canRestorePurchases: true,
                  ),
                ),
                liveHealthNowProvider.overrideWithValue(() => _now),
              ],
              child: MaterialApp.router(
                routerConfig: router,
                locale: locale,
                theme: _capture
                    ? visualEvidenceTheme(
                        dark
                            ? BilFlagshipTheme.dark(isArabic: tag == 'ar')
                            : BilFlagshipTheme.light(isArabic: tag == 'ar'),
                        fontFamily: tag == 'ar'
                            ? 'NotoArabicEvidence'
                            : 'RobotoEvidence',
                      )
                    : dark
                    ? BilFlagshipTheme.dark(isArabic: tag == 'ar')
                    : null,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(narrow ? 2 : 1.3)),
                  child: RepaintBoundary(
                    key: const Key('health-review-capture'),
                    child: child!,
                  ),
                ),
              ),
            ),
          );
          final container = ProviderScope.containerOf(
            tester.element(find.byType(MaterialApp)),
          );
          await container.read(connectedHealthProvider.notifier).refresh();
          await tester.pumpAndSettle();
          expect(gateway.syncs, 0);
          expect(find.text('4321'), findsOneWidget);
          // Keep both platform matrices: Android intentionally presents only
          // its declared Health Connect activity types, even if a historical
          // fixture contains Apple-only readings.
          final isIos = platform == TargetPlatform.iOS;
          for (final key in ['heart-rate', 'sleep']) {
            expect(
              find.byKey(Key('watch-metric-$key')),
              isIos ? findsOneWidget : findsNothing,
              reason: '$key follows the declared ${platform.name} scope',
            );
          }
          expect(find.byKey(const Key('watch-metric-steps')), findsOneWidget);
          expect(
            find.byKey(const Key('watch-metric-active-energy')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('watch-metric-distance')),
            isIos ? findsNothing : findsOneWidget,
          );
          expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
          await _captureSurface(
            tester,
            '${platform.name}_${variantTag}_${plan.name}_dashboard',
          );
          final refresh = find.byKey(const Key('dashboard-fitness-last-sync'));
          await tester.tap(refresh);
          await tester.pump();
          // iOS deliberately yields one UI turn after publishing the busy
          // state, so the spinner paints before a native HealthKit query can
          // begin. The gateway therefore starts on the following pump.
          expect(container.read(connectedHealthProvider).value!.isBusy, isTrue);
          await tester.pump(const Duration(milliseconds: 1));
          expect(gateway.syncs, 1);
          expect(
            container.read(connectedHealthProvider).value!.lastSyncAt,
            isNot(_now),
          );
          await tester.tap(refresh);
          await tester.pump();
          expect(find.byType(ConnectedHealthPage), findsNothing);
          expect(gateway.syncs, 1);
          gateway.finish();
          await tester.pumpAndSettle();
          expect(
            container.read(connectedHealthProvider).value!.lastSyncAt,
            _now,
          );
          await tester.tap(
            find.text(
              connectedHealthTextForLanguage(
                tag,
                'Fitness snapshot',
                'ملخص اللياقة',
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ConnectedHealthPage), findsOneWidget);
          if (narrow) {
            final clock = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.byKey(const Key('watch-digital-time')),
                matching: find.byType(RichText),
              ),
            );
            expect(clock.text.toPlainText(), '20:42  00');
            final clockPainter = TextPainter(
              text: clock.text,
              textDirection: TextDirection.ltr,
              textScaler: clock.textScaler,
              maxLines: 1,
            )..layout(maxWidth: clock.size.width);
            expect(clockPainter.computeLineMetrics(), hasLength(1));
            expect(clockPainter.didExceedMaxLines, isFalse);
            expect(clockPainter.width, lessThanOrEqualTo(clock.size.width));
            clockPainter.dispose();
            final pageTitle = tester.widget<Text>(
              find
                  .descendant(
                    of: find.byType(AppBar),
                    matching: find.byType(Text),
                  )
                  .first,
            );
            expect(pageTitle.maxLines, greaterThan(1));
            expect(pageTitle.overflow, TextOverflow.visible);
            expect(
              find.descendant(
                of: find.byType(AppBar),
                matching: find.byType(FittedBox),
              ),
              findsNothing,
              reason: 'Device/page titles must keep the requested text scale',
            );
          }
          expect(gateway.syncs, 1);
          expect(
            find.byKey(const Key('connected-health-live-watch-card')),
            findsOneWidget,
          );
          await _captureSurface(
            tester,
            '${platform.name}_${variantTag}_${plan.name}_devices',
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('fitness-bluetooth-section')),
              matching: find.byType(PremiumValueMask),
            ),
            findsNothing,
            reason:
                'Device identity, connection warnings and help are public; only paid actions are gated',
          );
          await tester.tap(
            find.byKey(const Key('connected-health-watch-refresh')),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1));
          expect(gateway.syncs, 2);
          // Back must work while the native operation is still unresolved.
          // Select the actual localized action, independently of the approved
          // platform/theme arrow glyph.
          final appBar = find.byType(AppBar);
          final backTooltip = MaterialLocalizations.of(
            tester.element(appBar),
          ).backButtonTooltip;
          final back = find.descendant(
            of: appBar,
            matching: find.byTooltip(backTooltip),
          );
          expect(back, findsOneWidget);
          expect(back.hitTestable(), findsOneWidget);
          await tester.tap(back);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          expect(find.byType(ConnectedHealthPage), findsNothing);
          gateway.finish();
          await tester.pumpAndSettle();
          router.push('/connected-health');
          await tester.pumpAndSettle();
          final settings = find.byKey(
            const Key('connected-health-source-settings'),
          );
          await tester.scrollUntilVisible(settings, 220);
          await tester.ensureVisible(settings);
          await tester.pumpAndSettle();
          await _captureSurface(
            tester,
            '${platform.name}_${variantTag}_${plan.name}_source',
          );
          await tester.tap(settings);
          await tester.pumpAndSettle();
          final export = find.byKey(
            const Key('connected-health-weight-export'),
          );
          if (platform == TargetPlatform.iOS) {
            await tester.ensureVisible(export);
            await tester.pumpAndSettle();
            await tester.tap(export);
            await tester.pumpAndSettle();
            expect(gateway.exports, 1);
          } else {
            expect(export, findsNothing);
            expect(gateway.exports, 0);
          }
          expect(gateway.syncs, 2);
          final signals = find.byKey(
            const Key('connected-health-signals-card'),
          );
          await tester.scrollUntilVisible(signals, 250);
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: signals, matching: find.text('iPhone')),
            findsNothing,
          );
          expect(
            find.textContaining('com.apple.health.example.long.id'),
            findsNothing,
          );
          expect(
            find.descendant(
              of: signals,
              matching: find.textContaining('count/min'),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          debugDefaultTargetPlatformOverride = null;
        },
      );
    }
  }

  test(
    'timed-out sync retry attaches to native flight instead of importing twice',
    () async {
      final gateway = _Gateway(_snapshot(TargetPlatform.iOS));
      final controller = ConnectedHealthController(
        gateway,
        synchronizationTimeout: Duration.zero,
      );
      await controller.refresh();
      final originalTime = controller.state.value!.lastSyncAt;
      await controller.synchronize();
      await controller.synchronize();
      expect(gateway.syncs, 1);
      expect(controller.state.value!.isBusy, isFalse);
      expect(controller.state.value!.lastSyncAt, originalTime);
      gateway.finish();
      await Future<void>.delayed(Duration.zero);
      // Late completion doesn't turn a failed UI attempt into a claimed success.
      expect(controller.state.value!.failureCode, 'health_sync_timed_out');
      controller.dispose();
    },
  );

  for (final channelName in ['bil/apple_health', 'bil/health_connect']) {
    test(
      '$channelName daily totals preserve OS aggregation and calendar provenance',
      () async {
        final channel = MethodChannel(channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'readDailyTotals');
          expect((call.arguments as Map).keys, ['asOf']);
          return [
            for (final source in ['health.statistics', 'health.statistics'])
              {
                'id': 'daily:steps:2026-09-09',
                'type': 'steps',
                'value': 4321,
                'unit': 'count',
                'observedAt': _now.toUtc().toIso8601String(),
                'sourceId': source,
                'timeZoneId': 'Africa/Cairo',
                'attributes': {
                  'aggregation': 'native_daily',
                  'sources': ['phone', 'watch'],
                },
              },
          ];
        });
        final records = await MethodChannelHealthBridge(
          channelName: channelName,
        ).readDailyTotals(asOf: _now);
        final projected = nativeDailyActivitySignals(records, _now);
        expect(projected, hasLength(1));
        expect(projected.single.canonicalValue, 4321); // never 8642
        expect(projected.single.provenance.providerId, channelName);
        expect(projected.single.attributes['sources'], ['phone', 'watch']);
        expect(nativeDailyActivitySignals([], _now), isEmpty);
        expect(
          nativeDailyActivitySignals(
            records,
            _now.subtract(const Duration(days: 1)),
          ),
          isEmpty,
        );
        expect(
          nativeDailyActivitySignals(
            records,
            _now.add(const Duration(days: 31)),
          ),
          isEmpty,
        );
      },
    );
  }

  test(
    'identical BLE pulse at a later time is a new observation; corrupt packets abstain',
    () {
      const parser = BleGattMeasurementParser();
      Map<String, Object?> packet(DateTime at) => {
        'peripheralId': 'sensor',
        'characteristic': '2A37',
        'packet': base64Encode([0, 71]),
        'receivedAt': at.toIso8601String(),
      };
      final first = parser.parse(packet(_now), asOf: _now).single;
      final repeat = parser
          .parse(packet(_now.add(const Duration(seconds: 5))), asOf: _now)
          .single;
      expect(first['value'], repeat['value']);
      expect(first['sampleId'], isNot(repeat['sampleId']));
      expect(
        parser.parse({...packet(_now), 'packet': '!!!'}, asOf: _now),
        isEmpty,
      );
    },
  );

  test(
    'native bridges use unfiltered OS totals, bounded foreground queries and scoped BLE reads',
    () {
      final swift = File(
        'ios/Runner/BILGlobalHealthBridge.swift',
      ).readAsStringSync();
      final kotlin = File(
        'android/app/src/main/kotlin/com/bilhealth/bodyintelligencelog/BILGlobalHealthBridge.kt',
      ).readAsStringSync();
      expect(swift, contains('HKStatisticsCollectionQuery('));
      expect(swift, contains('options: .cumulativeSum'));
      expect(swift, contains('value: -29'));
      expect(swift, isNot(contains('options: .separateBySource')));
      expect(kotlin, contains('aggregateGroupByPeriod('));
      expect(kotlin, contains('Period.ofDays(1)'));
      expect(kotlin, isNot(contains('dataOriginFilter =')));
      expect(
        kotlin,
        contains('HealthPermission.getReadPermission(StepsRecord::class)'),
      );
      final ble = File(
        'ios/Runner/BILFitnessBleBridge.swift',
      ).readAsStringSync();
      expect(ble, contains('session.seenPackets.insert'));
      expect(ble, isNot(contains('private var seenPackets')));
      expect(ble, contains('peripheral.setNotifyValue(false'));
      expect(ble, contains('central.retrievePeripherals(withIdentifiers:'));
      final androidBle = File(
        'android/app/src/experimental/kotlin/com/bilhealth/bodyintelligencelog/BILFitnessBleBridge.kt',
      ).readAsStringSync();
      expect(
        androidBle,
        contains('BluetoothAdapter.checkBluetoothAddress(id)'),
      );
      expect(androidBle, contains('getRemoteDevice(id)'));
    },
  );
}
