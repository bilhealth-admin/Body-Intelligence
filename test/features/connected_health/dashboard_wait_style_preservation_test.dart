import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/connected_health/providers/connected_health_provider.dart';
import 'package:body_intelligence_log/features/connected_health/providers/fitness_device_provider.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/connected_health_card.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/live_health_watch.dart';
import 'package:body_intelligence_log/features/global_platform/fitness_devices/ble_fitness_device_platform.dart';
import 'package:body_intelligence_log/shared/widgets/bil_compact_activity_indicator.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 11, 15, 12);
final _snapshot = ConnectedHealthSnapshot(
  status: ConnectedHealthStatus.synchronized,
  platformSource: 'Health Connect',
  availableSources: const ['Health Connect'],
  signals: [
    ConnectedHealthSignalView(
      key: 'steps',
      value: 1234,
      unit: 'count',
      source: 'synthetic-phone-fixture',
      observedAt: _now,
      confidence: 1,
    ),
  ],
  importedCount: 1,
  lastSyncAt: _now,
  failureCode: null,
);

class _Gateway implements ConnectedHealthGateway {
  _Gateway({this.failFirstLoad = false});

  final bool failFirstLoad;
  final pendingLoad = Completer<ConnectedHealthSnapshot>();
  final pendingSync = Completer<ConnectedHealthSnapshot>();
  int loads = 0;
  int syncs = 0;
  int permissionActions = 0;

  @override
  Future<ConnectedHealthSnapshot> load() {
    loads++;
    if (failFirstLoad) {
      if (loads == 1) {
        return Future.error(StateError('fixture initial failure'));
      }
      return pendingLoad.future;
    }
    return Future.value(_snapshot);
  }

  @override
  Future<ConnectedHealthSnapshot> synchronize() {
    syncs++;
    return pendingSync.future;
  }

  void finishPending() {
    if (!pendingLoad.isCompleted) pendingLoad.complete(_snapshot);
    if (!pendingSync.isCompleted) pendingSync.complete(_snapshot);
  }

  @override
  Future<void> openSystemSettings() async {
    permissionActions++;
  }

  @override
  Future<ConnectedHealthSnapshot> requestPermissions() async {
    permissionActions++;
    return _snapshot;
  }

  @override
  Future<ConnectedHealthSnapshot> requestWeightWritePermission() async {
    permissionActions++;
    return _snapshot;
  }

  @override
  Future<ConnectedHealthSnapshot> revokePermissions() async {
    permissionActions++;
    return _snapshot;
  }
}

class _NoNativeBle implements BleFitnessBridge {
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw StateError('BLE must not be used by this waiting-style fixture');
  }
}

class _DailyRefreshGateway extends _Gateway
    implements ConnectedHealthDailyActivityGateway {
  final pendingActivity = Completer<ConnectedHealthSnapshot>();
  final pendingRetry = Completer<ConnectedHealthSnapshot>();
  int activityReads = 0;

  @override
  Future<ConnectedHealthSnapshot> load() async =>
      _snapshot.copyWith(deviceVerified: true);

  @override
  Future<ConnectedHealthSnapshot> loadDailyActivity() {
    activityReads++;
    return pendingActivity.future;
  }

  @override
  Future<ConnectedHealthSnapshot> synchronize() {
    syncs++;
    return syncs == 1 ? pendingSync.future : pendingRetry.future;
  }

  @override
  void finishPending() {
    super.finishPending();
    if (!pendingActivity.isCompleted) pendingActivity.complete(_snapshot);
    if (!pendingRetry.isCompleted) pendingRetry.complete(_snapshot);
  }
}

Widget _subject(
  ConnectedHealthController controller,
  _NoNativeBle ble, {
  required bool dashboardCompact,
  bool reducedMotion = false,
  Locale locale = const Locale('en'),
  double textScale = 1,
}) => ProviderScope(
  overrides: [
    connectedHealthProvider.overrideWith((ref) => controller),
    fitnessDeviceProvider.overrideWith((ref) => FitnessDeviceController(ble)),
    liveHealthNowProvider.overrideWithValue(() => _now),
  ],
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: reducedMotion,
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConnectedHealthCard(
          languageCode: locale.languageCode,
          compact: dashboardCompact,
          dashboardCompact: dashboardCompact,
        ),
      ),
    ),
  ),
);

Finder _legacyRingInside(Finder parent) => find.descendant(
  of: parent,
  matching: find.byType(CircularProgressIndicator),
);

void _expectNeutralWait(WidgetTester tester, Finder parent, double size) {
  final wait = find.descendant(
    of: parent,
    matching: find.byType(CupertinoActivityIndicator),
  );
  expect(wait, findsOneWidget);
  final widget = tester.widget<CupertinoActivityIndicator>(wait);
  expect(widget.color, const Color(0xFF697178));
  expect(widget.animating, isTrue);
  expect(_legacyRingInside(parent), findsNothing);
  expect(
    tester.getSize(
      find.descendant(
        of: parent,
        matching: find.byType(BilCompactActivityIndicator),
      ),
    ),
    Size.square(size),
  );
}

void main() {
  test(
    'verified scale batch retains its sync time without adding watch readings',
    () {
      final deniedHealth = _snapshot.copyWith(
        status: ConnectedHealthStatus.permissionDenied,
        androidReadPermissionGranted: false,
      );
      final receivedAt = _now.toUtc().add(const Duration(minutes: 5));
      for (final (kind, value, unit) in [
        ('weight', 79, 'kg'),
        ('body_fat', 23, '%'),
      ]) {
        final projected = dashboardWatchSnapshot(
          deniedHealth,
          FitnessDeviceSnapshot(
            status: FitnessDeviceConnectionStatus.connected,
            connectedDeviceId: 'fixture-scale',
            measurements: [
              {
                'kind': kind,
                'value': value,
                'unit': unit,
                'observedAt': _now.toUtc().toIso8601String(),
              },
            ],
            lastMeasurementAt: receivedAt,
          ),
        );
        expect(liveHealthWatchCanShowMetrics(projected), isTrue);
        expect(projected.lastSyncAt, receivedAt);
        expect(projected.signals, isEmpty);
      }
    },
  );

  test(
    'invalid or disconnected scale data cannot replace a Health sync time',
    () {
      final deviceAt = _now.toUtc().add(const Duration(minutes: 5));
      for (final (status, unit, failure) in [
        (FitnessDeviceConnectionStatus.connected, 'lb', null),
        (FitnessDeviceConnectionStatus.failed, 'kg', null),
        (FitnessDeviceConnectionStatus.connected, 'kg', 'fixture-read-failed'),
      ]) {
        final projected = dashboardWatchSnapshot(
          _snapshot,
          FitnessDeviceSnapshot(
            status: status,
            connectedDeviceId: 'fixture-scale',
            failureCode: failure,
            measurements: [
              {
                'kind': 'weight',
                'value': 79,
                'unit': unit,
                'observedAt': deviceAt.toIso8601String(),
              },
            ],
            lastMeasurementAt: deviceAt,
          ),
        );
        expect(projected.lastSyncAt, _snapshot.lastSyncAt);
      }
    },
  );

  for (final width in [360.0, 1024.0]) {
    testWidgets(
      'Dashboard health loading uses a neutral pending read at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final gateway = _Gateway(failFirstLoad: true);
        final controller = ConnectedHealthController(gateway);
        final ble = _NoNativeBle();
        // Retry a real AsyncError without cached data to exercise AsyncLoading.
        await controller.refresh();
        final pending = controller.refresh();
        try {
          await tester.pumpWidget(
            _subject(controller, ble, dashboardCompact: width < 600),
          );
          await tester.pump(const Duration(milliseconds: 80));
          _expectNeutralWait(
            tester,
            find.byKey(const Key('connected-health-card')),
            24,
          );
          expect(gateway.loads, 2);
          expect(gateway.syncs, 0);
          expect(gateway.permissionActions, 0);
          expect(ble.calls, 0);
          expect(tester.takeException(), isNull);
        } finally {
          gateway.finishPending();
          await pending;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      },
    );

    for (final reduced in [false, true]) {
      testWidgets(
        'watch sync uses neutral segmented wait at width $width reduced=$reduced',
        (tester) async {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final gateway = _Gateway();
          final controller = ConnectedHealthController(gateway);
          final ble = _NoNativeBle();
          await controller.refresh();
          Future<void>? pending;
          try {
            await tester.pumpWidget(
              _subject(
                controller,
                ble,
                dashboardCompact: true,
                reducedMotion: reduced,
              ),
            );
            await tester.pump(const Duration(milliseconds: 80));
            final sync = find.byKey(const Key('dashboard-fitness-last-sync'));
            await tester.tap(sync);
            await tester.pump(const Duration(milliseconds: 80));
            pending = controller.synchronize();
            expect(_legacyRingInside(sync), findsNothing);
            final wait = find.descendant(
              of: sync,
              matching: find.byType(CupertinoActivityIndicator),
            );
            expect(wait, findsOneWidget);
            final indicator = tester.widget<CupertinoActivityIndicator>(wait);
            expect(indicator.color, const Color(0xFF697178));
            expect(indicator.animating, !reduced);
            expect(
              tester.getSize(
                find.descendant(
                  of: sync,
                  matching: find.byType(BilCompactActivityIndicator),
                ),
              ),
              const Size(17, 17),
            );
            await tester.tap(sync);
            await tester.pump();
            expect(find.text('Synchronizing…'), findsOneWidget);
            expect(controller.state.value?.isBusy, isTrue);
            expect(gateway.syncs, 1);
            expect(gateway.permissionActions, 0);
            expect(ble.calls, 0);
            expect(tester.takeException(), isNull);
          } finally {
            gateway.finishPending();
            if (pending != null) await pending;
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          }
        },
      );
    }
  }

  for (final locale in const [Locale('en'), Locale('ar')]) {
    final isAr = locale.languageCode == 'ar';
    final later = _now.add(const Duration(minutes: 1));
    testWidgets(
      '${locale.languageCode} daily refresh retains partial outcome and permits visible retry',
      (tester) async {
        tester.view.physicalSize = const Size(390, 950);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final gateway = _DailyRefreshGateway();
        final controller = ConnectedHealthController(
          gateway,
          synchronizationTimeout: const Duration(seconds: 2),
        );
        final ble = _NoNativeBle();
        final partial = _snapshot.copyWith(
          status: ConnectedHealthStatus.degraded,
          deviceVerified: true,
          failureCode: 'health_history_sync_incomplete',
        );
        final partialLabel = isAr
            ? 'مزامنة جزئية · أعد المحاولة'
            : 'Partial sync · Retry';
        final pendingLabel = isAr ? 'تتم المزامنة…' : 'Synchronizing…';
        Future<void>? activity;
        Future<void>? retry;
        await controller.refresh();
        try {
          await tester.pumpWidget(
            _subject(controller, ble, dashboardCompact: true, locale: locale),
          );
          await tester.pump(const Duration(milliseconds: 80));
          final action = find.byKey(const Key('dashboard-fitness-last-sync'));
          final steps = find.byKey(const Key('watch-metric-steps'));
          void expectRetainedSteps() {
            expect(
              find.descendant(of: steps, matching: find.text('1234')),
              findsOneWidget,
            );
            expect(controller.state.value?.signals, _snapshot.signals);
          }

          expectRetainedSteps();
          await tester.tap(action);
          await tester.pump(const Duration(milliseconds: 80));
          gateway.pendingSync.complete(partial);
          await tester.pump(const Duration(milliseconds: 80));
          expect(find.byTooltip(partialLabel), findsOneWidget);

          activity = controller.refreshDailyActivity(force: true);
          await tester.pump(const Duration(milliseconds: 80));
          expect(gateway.activityReads, 1);
          expect(controller.state.value?.isBusy, isTrue);
          expect(
            controller.state.value?.status,
            ConnectedHealthStatus.degraded,
          );
          expect(find.byTooltip(partialLabel), findsOneWidget);
          expect(find.text(pendingLabel), findsNothing);
          expect(
            find.descendant(
              of: action,
              matching: find.byType(CupertinoActivityIndicator),
            ),
            findsNothing,
          );
          expectRetainedSteps();

          // An explicit retry remains available while that passive read waits.
          await tester.tap(action);
          await tester.pump(const Duration(milliseconds: 80));
          retry = controller.synchronize();
          expect(gateway.syncs, 2);
          expect(find.text(pendingLabel), findsOneWidget);
          expect(find.byTooltip(partialLabel), findsNothing);
          expect(
            find.descendant(
              of: action,
              matching: find.byType(CupertinoActivityIndicator),
            ),
            findsOneWidget,
          );
          expectRetainedSteps();

          gateway.pendingRetry.complete(partial);
          await retry;
          await tester.pump(const Duration(milliseconds: 80));
          gateway.pendingActivity.complete(_snapshot);
          await activity;
          await tester.pump(const Duration(milliseconds: 80));
          expect(find.byTooltip(partialLabel), findsOneWidget);
          expect(find.text(pendingLabel), findsNothing);
          expectRetainedSteps();
          expect(gateway.permissionActions, 0);
          expect(ble.calls, 0);
          expect(tester.takeException(), isNull);
        } finally {
          gateway.finishPending();
          if (activity != null) await activity;
          if (retry != null) await retry;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      },
    );
    final replies = <(String, ConnectedHealthSnapshot, String?)>[
      (
        'completed',
        _snapshot.copyWith(lastSyncAt: later, deviceVerified: true),
        null,
      ),
      (
        'no records',
        ConnectedHealthSnapshot(
          status: ConnectedHealthStatus.authorizationRequested,
          platformSource: 'Apple Health',
          availableSources: const ['Apple Health'],
          signals: const [],
          importedCount: 0,
          lastSyncAt: later,
          failureCode: null,
        ),
        isAr ? 'لا توجد سجلات' : 'No records',
      ),
      (
        'cached empty',
        _snapshot.copyWith(
          status: ConnectedHealthStatus.degraded,
          failureCode: 'health_sync_empty_result_cache_preserved',
        ),
        isAr ? 'لا توجد سجلات جديدة' : 'No new records',
      ),
      (
        'access missing',
        _snapshot.copyWith(
          status: ConnectedHealthStatus.permissionDenied,
          androidReadPermissionGranted: false,
        ),
        isAr ? 'يلزم إذن الوصول' : 'Access needed',
      ),
      (
        'partial',
        _snapshot.copyWith(
          status: ConnectedHealthStatus.degraded,
          failureCode: 'health_history_sync_incomplete',
        ),
        isAr ? 'مزامنة جزئية · أعد المحاولة' : 'Partial sync · Retry',
      ),
      (
        'failure',
        _snapshot.copyWith(
          status: ConnectedHealthStatus.degraded,
          failureCode: 'health_sync_timed_out',
        ),
        isAr ? 'تعذرت المزامنة · أعد المحاولة' : 'Sync failed · Retry',
      ),
    ];
    for (final (name, reply, label) in replies) {
      testWidgets(
        '${locale.languageCode} watch shows Last sync immediately after $name at 200%',
        (tester) async {
          tester.view.physicalSize = const Size(390, 950);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final gateway = _Gateway();
          final controller = ConnectedHealthController(gateway);
          final ble = _NoNativeBle();
          await controller.refresh();
          try {
            await tester.pumpWidget(
              _subject(
                controller,
                ble,
                dashboardCompact: true,
                locale: locale,
                textScale: 2,
              ),
            );
            await tester.pump(const Duration(milliseconds: 80));
            final action = find.byKey(const Key('dashboard-fitness-last-sync'));
            await tester.ensureVisible(action);
            await tester.tap(action);
            await tester.pump(const Duration(milliseconds: 80));
            expect(
              find.text(isAr ? 'تتم المزامنة…' : 'Synchronizing…'),
              findsOneWidget,
            );
            if (name == 'completed') {
              await tester.pump(const Duration(seconds: 2));
              expect(
                find.text(
                  isAr ? 'جارٍ التحقق من المصادر…' : 'Checking sources…',
                ),
                findsOneWidget,
              );
              await tester.pump(const Duration(seconds: 2));
              expect(
                find.text(isAr ? 'بانتظار البيانات…' : 'Waiting for data…'),
                findsOneWidget,
              );
            }
            gateway.pendingSync.complete(reply);
            await tester.pump(const Duration(milliseconds: 80));
            final confirmed = switch (name) {
              'completed' => later,
              'no records' || 'access missing' => null,
              _ => _now,
            };
            final lastTime = confirmed == null
                ? '—'
                : TimeOfDay.fromDateTime(
                    confirmed.toLocal(),
                  ).format(tester.element(action));
            expect(
              find.descendant(
                of: action,
                matching: find.text(
                  '${isAr ? 'آخر مزامنة' : 'Last sync'}  $lastTime',
                ),
              ),
              findsOneWidget,
            );
            final attempt = find.byKey(
              const Key('dashboard-fitness-last-attempt'),
            );
            expect(attempt, label == null ? findsNothing : findsOneWidget);
            if (label != null) {
              expect(find.byTooltip(label), findsOneWidget);
              expect(
                tester.widget<Text>(attempt).data,
                startsWith(isAr ? 'آخر محاولة  ' : 'Last attempt  '),
              );
            }
            expect(find.byType(SnackBar), findsNothing);
            expect(gateway.syncs, 1);
            expect(gateway.permissionActions, 0);
            expect(ble.calls, 0);
            expect(tester.takeException(), isNull);
            if (name == 'cached empty') {
              expect(controller.state.value?.lastSyncAt, _now);
              expect(controller.state.value?.signals, _snapshot.signals);
            }
          } finally {
            gateway.finishPending();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          }
        },
      );
    }
  }

  testWidgets('wide Dashboard busy content adds no new waiting indicator', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gateway = _Gateway();
    final controller = ConnectedHealthController(gateway);
    final ble = _NoNativeBle();
    await controller.refresh();
    final pending = controller.synchronize();
    try {
      await tester.pumpWidget(
        _subject(controller, ble, dashboardCompact: false),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byType(ConnectedHealthCard), findsOneWidget);
      expect(controller.state.value?.isBusy, isTrue);
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(gateway.syncs, 1);
      expect(gateway.permissionActions, 0);
      expect(ble.calls, 0);
      expect(tester.takeException(), isNull);
    } finally {
      gateway.finishPending();
      await pending;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}
