import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_copy.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/connected_health/providers/fitness_device_provider.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/connected_health_card.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/live_health_watch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ConnectedHealthSignalView _signal(
  String key,
  double value,
  String unit, {
  String source = 'QA watch',
  double confidence = .98,
}) => ConnectedHealthSignalView(
  key: key,
  value: value,
  unit: unit,
  source: source,
  // Keep the fixture in the same local-time basis as [liveHealthNowProvider].
  // Using UTC here made the 30-minute freshness check depend on the CI host's
  // timezone (passing in Cairo and failing on UTC runners).
  observedAt: DateTime(2026, 8, 31, 14, 10),
  confidence: confidence,
);

ConnectedHealthSnapshot _snapshot({
  required ConnectedHealthStatus status,
  required bool verified,
  required List<ConnectedHealthSignalView> signals,
  List<ConnectedHealthSignalView> stepHistory = const [],
  String? source = 'Health Connect',
  String? failureCode,
}) => ConnectedHealthSnapshot(
  status: status,
  platformSource: source,
  availableSources: source == null ? const [] : [source],
  signals: signals,
  stepHistory: stepHistory,
  importedCount: signals.length,
  lastSyncAt: DateTime.utc(2026, 8, 31, 12),
  failureCode: failureCode,
  deviceVerified: verified,
);

Widget _subject(
  ConnectedHealthSnapshot snapshot, {
  Locale locale = const Locale('en'),
  DateTime Function()? now,
  bool compact = false,
  bool showMetrics = true,
  bool showConnectControl = true,
  VoidCallback? onConnect,
  double side = 280,
  double textScale = 1,
  bool dark = false,
}) => ProviderScope(
  overrides: [
    liveHealthNowProvider.overrideWithValue(
      now ?? () => DateTime(2026, 8, 31, 14, 22, 8),
    ),
  ],
  child: MaterialApp(
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Center(
          child: SizedBox.square(
            dimension: side,
            child: LiveHealthWatch(
              snapshot: snapshot,
              languageCode: locale.languageCode,
              compact: compact,
              showMetrics: showMetrics,
              showConnectControl: showConnectControl,
              onConnectTap: onConnect,
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  for (final failure in const [
    'health_sync_timed_out',
    'health_cached_snapshot_pending_refresh',
    'native_health_status_unavailable',
    'daily_activity_refresh_failed_cache_preserved',
  ]) {
    testWidgets('$failure retains readings, not revoked access', (
      tester,
    ) async {
      final cached = _snapshot(
        status: ConnectedHealthStatus.synchronized,
        verified: true,
        signals: [_signal('steps', 4321, 'count')],
      );
      await tester.pumpWidget(_subject(cached));
      await tester.pumpWidget(
        _subject(
          cached.copyWith(status: ConnectedHealthStatus.syncing, isBusy: true),
        ),
      );
      expect(find.text('4321'), findsOneWidget);
      await tester.pumpWidget(
        _subject(
          cached.copyWith(
            status: ConnectedHealthStatus.degraded,
            failureCode: failure,
          ),
        ),
      );
      expect(find.text('4321'), findsOneWidget);
      expect(find.byKey(const Key('watch-metric-steps')), findsOneWidget);
      await tester.pumpWidget(
        _subject(
          cached.copyWith(
            status: ConnectedHealthStatus.permissionDenied,
            failureCode: failure,
          ),
        ),
      );
      expect(find.text('4321'), findsNothing);
      expect(find.byKey(const Key('watch-metric-steps')), findsNothing);
    });
  }

  testWidgets(
    'iOS connected watch renders actual supported readings',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _subject(
          _snapshot(
            status: ConnectedHealthStatus.synchronized,
            verified: true,
            signals: [
              _signal('steps', 4321, 'steps'),
              _signal('heartRate', 71, 'bpm'),
              _signal('activeEnergy', 415, 'kcal'),
              _signal('sleep', 7.5, 'h'),
              _signal('weight', 80, 'kg'),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('watch-date-line')), findsOneWidget);
      expect(find.byKey(const Key('watch-digital-time')), findsOneWidget);
      expect(find.byKey(const Key('watch-metric-steps')), findsOneWidget);
      expect(find.byKey(const Key('watch-metric-heart-rate')), findsOneWidget);
      expect(
        find.byKey(const Key('watch-metric-active-energy')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('watch-metric-sleep')), findsOneWidget);
      expect(find.text('4321'), findsOneWidget);
      expect(find.text('71'), findsOneWidget);
      expect(find.text('415'), findsOneWidget);
      expect(find.text('7.5'), findsOneWidget);
      expect(find.byKey(const Key('watch-no-recent-readings')), findsNothing);
      expect(find.text('—'), findsNothing);
      expect(find.byIcon(Icons.directions_run_rounded), findsOneWidget);
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      expect(find.byIcon(Icons.local_fire_department_rounded), findsOneWidget);
      expect(find.byIcon(Icons.nightlight_round), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'Steps, 4321 steps')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Heart rate, 71 bpm')),
        findsOneWidget,
      );
      semantics.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Apple Health uses its selected phone step total with verified watch data',
    (tester) async {
      await tester.pumpWidget(
        _subject(
          _snapshot(
            status: ConnectedHealthStatus.synchronized,
            verified: true,
            source: 'Apple Health',
            signals: [_signal('heartRate', 71, 'bpm', source: 'Apple Watch')],
            stepHistory: [_signal('steps', 4321, 'count', source: 'iPhone')],
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('watch-metric-steps')), findsOneWidget);
      expect(find.text('4321'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'Steps, 4321 steps')),
        findsOneWidget,
      );
    },
  );

  for (final status in const [
    ConnectedHealthStatus.unavailable,
    ConnectedHealthStatus.permissionRequired,
    ConnectedHealthStatus.permissionDenied,
    ConnectedHealthStatus.authorizationRequested,
    ConnectedHealthStatus.degraded,
  ]) {
    testWidgets('$status hides stale readings but keeps clock and link CTA', (
      tester,
    ) async {
      await tester.pumpWidget(
        _subject(
          _snapshot(
            status: status,
            verified: true,
            signals: [_signal('steps', 9999, 'steps')],
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('watch-date-line')), findsOneWidget);
      expect(find.byKey(const Key('watch-digital-time')), findsOneWidget);
      expect(find.byKey(const Key('watch-metric-steps')), findsNothing);
      expect(find.byKey(const Key('watch-metric-heart-rate')), findsNothing);
      expect(find.byKey(const Key('watch-metric-active-energy')), findsNothing);
      expect(find.byKey(const Key('watch-metric-sleep')), findsNothing);
      expect(find.byKey(const Key('watch-no-recent-readings')), findsOneWidget);
      expect(find.byKey(const Key('watch-connect-health-cta')), findsNothing);
      expect(find.text('9999'), findsNothing);
      expect(find.text('—'), findsNothing);
    });
  }

  testWidgets('iPhone HealthKit readings do not require Apple Watch evidence', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(
        _snapshot(
          status: ConnectedHealthStatus.synchronized,
          verified: false,
          source: 'Apple Health',
          signals: [_signal('steps', 100, 'count', source: 'iPhone')],
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('watch-metric-steps')), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
  });

  testWidgets('sync failure keeps the last confirmed watch readings visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(
        _snapshot(
          status: ConnectedHealthStatus.degraded,
          verified: true,
          signals: [_signal('steps', 83, 'count')],
          failureCode: 'health_sync_failed_offline_cache_preserved',
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('watch-metric-steps')), findsOneWidget);
    expect(find.text('83'), findsOneWidget);
  });

  testWidgets('source-less and invalid signals stay hidden', (tester) async {
    for (final snapshot in [
      _snapshot(
        status: ConnectedHealthStatus.synchronized,
        verified: true,
        source: null,
        signals: [_signal('steps', 100, 'steps')],
      ),
      _snapshot(
        status: ConnectedHealthStatus.synchronized,
        verified: true,
        signals: [
          _signal('steps', double.nan, 'steps'),
          _signal('heartRate', 70, 'bpm', source: ''),
          _signal('sleep', 7, 'h', confidence: 0),
        ],
      ),
    ]) {
      await tester.pumpWidget(_subject(snapshot));
      await tester.pump();
      expect(find.byKey(const Key('watch-metric-steps')), findsNothing);
      expect(find.byKey(const Key('watch-metric-heart-rate')), findsNothing);
      expect(find.byKey(const Key('watch-metric-sleep')), findsNothing);
      expect(find.text('No recent readings'), findsOneWidget);
      expect(find.byKey(const Key('watch-date-line')), findsOneWidget);
      expect(find.byKey(const Key('watch-digital-time')), findsOneWidget);
    }
  });

  testWidgets(
    'recent sync cannot present prior-day activity or two-day-old vitals as current',
    (tester) async {
      final now = DateTime(2026, 8, 31, 14, 22, 8);
      ConnectedHealthSignalView old(String key, double value, String unit) =>
          ConnectedHealthSignalView(
            key: key,
            value: value,
            unit: unit,
            source: 'Native health',
            observedAt: now.subtract(const Duration(days: 2)),
            confidence: 1,
          );
      await tester.pumpWidget(
        _subject(
          ConnectedHealthSnapshot(
            status: ConnectedHealthStatus.synchronized,
            platformSource: 'Apple Health',
            availableSources: const ['Apple Health'],
            signals: [
              old('activeEnergy', 901, 'kcal'),
              old('heartRate', 88, 'bpm'),
              old('sleep', 9, 'h'),
            ],
            stepHistory: [old('steps', 9999, 'count')],
            importedCount: 4,
            lastSyncAt: now,
            failureCode: null,
            deviceVerified: true,
          ),
          now: () => now,
        ),
      );
      await tester.pump();

      expect(find.text('9999'), findsNothing);
      expect(find.text('901'), findsNothing);
      expect(find.text('88'), findsNothing);
      expect(find.text('9.0'), findsNothing);
      expect(find.byKey(const Key('watch-metric-steps')), findsNothing);
      expect(find.byKey(const Key('watch-metric-active-energy')), findsNothing);
      expect(find.byKey(const Key('watch-metric-heart-rate')), findsNothing);
      expect(find.byKey(const Key('watch-metric-sleep')), findsNothing);
    },
  );

  testWidgets('current observations replace retained older activity', (
    tester,
  ) async {
    final now = DateTime(2026, 8, 31, 14, 22, 8);
    ConnectedHealthSignalView reading(
      String key,
      double value,
      String unit,
      DateTime at,
    ) => ConnectedHealthSignalView(
      key: key,
      value: value,
      unit: unit,
      source: 'Native health',
      observedAt: at,
      confidence: 1,
    );
    await tester.pumpWidget(
      _subject(
        ConnectedHealthSnapshot(
          status: ConnectedHealthStatus.synchronized,
          platformSource: 'Apple Health',
          availableSources: const ['Apple Health'],
          signals: [
            reading(
              'activeEnergy',
              900,
              'kcal',
              now.subtract(const Duration(days: 1)),
            ),
            reading(
              'activeEnergy',
              415,
              'kcal',
              now.subtract(const Duration(minutes: 4)),
            ),
          ],
          stepHistory: [
            reading(
              'steps',
              9000,
              'count',
              now.subtract(const Duration(days: 1)),
            ),
            reading(
              'steps',
              4321,
              'count',
              now.subtract(const Duration(minutes: 4)),
            ),
          ],
          importedCount: 4,
          lastSyncAt: now,
          failureCode: null,
          deviceVerified: true,
        ),
        now: () => now,
      ),
    );
    await tester.pump();

    expect(find.text('4321'), findsOneWidget);
    expect(find.text('415'), findsOneWidget);
    expect(find.text('9000'), findsNothing);
    expect(find.text('900'), findsNothing);
    expect(find.byKey(const Key('watch-no-recent-readings')), findsNothing);
  });

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('compact stale readings explain the empty face '
          'without changing the clock dark=$dark scale=$scale', (tester) async {
        final now = DateTime(2026, 11, 15, 4);
        final snapshot = _snapshot(
          status: ConnectedHealthStatus.synchronized,
          verified: true,
          signals: [
            ConnectedHealthSignalView(
              key: 'steps',
              value: 1234,
              unit: 'count',
              source: 'Apple Health',
              observedAt: now.subtract(const Duration(days: 1)),
              confidence: 1,
            ),
          ],
        );
        Widget subject(bool showMetrics) => _subject(
          snapshot,
          now: () => now,
          compact: true,
          showMetrics: showMetrics,
          showConnectControl: false,
          onConnect: () => fail('Dashboard must not expose a connect action'),
          side: 176,
          textScale: scale,
          dark: dark,
        );
        await tester.pumpWidget(subject(false));
        await tester.pump();
        final clock = tester.getRect(
          find.byKey(const Key('watch-digital-time')),
        );
        final date = tester.getRect(find.byKey(const Key('watch-date-line')));
        expect(find.byKey(const Key('watch-no-recent-readings')), findsNothing);
        await tester.pumpWidget(subject(true));
        await tester.pump();
        final label = find.byKey(const Key('watch-no-recent-readings'));
        expect(find.text('No recent readings'), findsOneWidget);
        expect(find.text('1234'), findsNothing);
        expect(find.byKey(const Key('watch-connect-health-cta')), findsNothing);
        expect(
          tester.getRect(find.byKey(const Key('watch-digital-time'))),
          clock,
        );
        expect(tester.getRect(find.byKey(const Key('watch-date-line'))), date);
        expect(tester.getRect(label).top, greaterThanOrEqualTo(clock.bottom));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('empty watch has reviewed text in every supported locale', (
    tester,
  ) async {
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        _subject(
          const ConnectedHealthSnapshot.unavailable(),
          locale: locale,
          compact: true,
          showConnectControl: false,
          side: 176,
          textScale: 2,
        ),
      );
      await tester.pump();
      final label = tester.widget<Text>(
        find.byKey(const Key('watch-no-recent-readings')),
      );
      expect(label.data, isNotEmpty);
      if (locale.languageCode != 'en') {
        expect(
          label.data,
          isNot('No recent readings'),
          reason: locale.toString(),
        );
      }
      final context = tester.element(find.byType(LiveHealthWatch));
      expect(label.data, connectedHealthNoRecentReadingsText(context));
      expect(find.byKey(const Key('watch-connect-health-cta')), findsNothing);
      expect(tester.takeException(), isNull, reason: locale.toString());
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('watch scope contains no oxygen or SpO2 metric', () {
    expect(liveHealthWatchSignalIsActual(_signal('oxygen', 98, '%')), isFalse);
    expect(liveHealthWatchSignalIsActual(_signal('SpO2', 98, '%')), isFalse);
  });

  testWidgets('watch clock pauses offscreen and resumes without polling', (
    tester,
  ) async {
    var now = DateTime(2026, 8, 31, 14, 22, 8);
    await tester.pumpWidget(
      _subject(const ConnectedHealthSnapshot.unavailable(), now: () => now),
    );
    await tester.pump();
    String clockText() => tester
        .widget<Text>(find.byKey(const Key('watch-digital-time')))
        .textSpan!
        .toPlainText();
    expect(clockText(), contains('14:22'));

    final observer =
        tester.state(find.byType(LiveHealthWatch)) as WidgetsBindingObserver;
    observer.didChangeAppLifecycleState(AppLifecycleState.paused);
    now = DateTime(2026, 8, 31, 14, 24, 8);
    await tester.pump(const Duration(seconds: 2));
    expect(clockText(), contains('14:22'));

    observer.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(clockText(), contains('14:24'));
  });

  testWidgets('digital clock uses fixed-width figures for every digit', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(
        const ConnectedHealthSnapshot.unavailable(),
        now: () => DateTime(2026, 8, 31, 14, 22, 8),
      ),
    );
    await tester.pump();

    final clock = tester.widget<Text>(
      find.byKey(const Key('watch-digital-time')),
    );
    final rootStyle = clock.style!;
    final secondsStyle = (clock.textSpan! as TextSpan).children![1].style!;

    expect(rootStyle.fontFeatures, const [FontFeature.tabularFigures()]);
    expect(secondsStyle.fontFeatures, const [FontFeature.tabularFigures()]);
  });

  testWidgets(
    'iOS connected BLE heart rate is shown without body metrics',
    (tester) async {
      final merged = dashboardWatchSnapshot(
        _snapshot(
          status: ConnectedHealthStatus.permissionRequired,
          verified: false,
          signals: [_signal('steps', 9999, 'steps')],
        ),
        FitnessDeviceSnapshot(
          status: FitnessDeviceConnectionStatus.connected,
          connectedDeviceId: 'strap-a',
          measurements: <Map<String, Object?>>[
            <String, Object?>{
              'kind': 'weight',
              'value': 78.0,
              'unit': 'kg',
              'observedAt': DateTime(2026, 8, 31, 14, 10).toIso8601String(),
            },
            <String, Object?>{
              'kind': 'body_fat',
              'value': 20.0,
              'unit': '%',
              'observedAt': DateTime(2026, 8, 31, 14, 10).toIso8601String(),
            },
            <String, Object?>{
              'kind': 'heart_rate',
              'value': 72.0,
              'unit': 'bpm',
              'observedAt': DateTime(2026, 8, 31, 14, 10).toIso8601String(),
            },
          ],
        ),
      );

      expect(merged.status, ConnectedHealthStatus.synchronized);
      expect(merged.signals.map((signal) => signal.key), ['heartRate']);
      expect(merged.availableSources, ['Bluetooth fitness device']);

      await tester.pumpWidget(_subject(merged));
      await tester.pump();
      expect(find.byKey(const Key('watch-metric-heart-rate')), findsOneWidget);
      expect(find.byKey(const Key('watch-metric-steps')), findsNothing);
      expect(find.text('72'), findsOneWidget);
      expect(find.text('78'), findsNothing);
      expect(find.text('20'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  test('connected BLE with no packet is a source but invents no reading', () {
    final merged = dashboardWatchSnapshot(
      const ConnectedHealthSnapshot.unavailable(),
      const FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.connected,
        connectedDeviceId: 'strap-a',
      ),
    );

    expect(merged.status, ConnectedHealthStatus.ready);
    expect(merged.deviceVerified, isTrue);
    expect(merged.availableSources, ['Bluetooth fitness device']);
    expect(merged.signals, isEmpty);
    expect(merged.lastSyncAt, isNull);
  });

  test('disconnected BLE retained packets cannot appear on the watch', () {
    final base = const ConnectedHealthSnapshot.unavailable();
    final merged = dashboardWatchSnapshot(
      base,
      FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.idle,
        connectedDeviceId: 'strap-a',
        measurements: <Map<String, Object?>>[
          <String, Object?>{
            'kind': 'heart_rate',
            'value': 72.0,
            'unit': 'bpm',
            'observedAt': DateTime.utc(2026, 8, 31, 12).toIso8601String(),
          },
        ],
      ),
    );

    expect(identical(merged, base), isTrue);
    expect(merged.signals, isEmpty);
  });

  test('dashboard snapshot and status follow aggregate connection truth', () {
    final card = [
      'lib/features/connected_health/widgets/connected_health_card.dart',
      'lib/features/connected_health/widgets/connected_health_dashboard_snapshot.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');

    expect(
      card,
      contains(
        'final watchSnapshot = dashboardWatchSnapshot(snapshot, fitnessDevices);',
      ),
    );
    expect(
      card,
      matches(
        r'final showLastSync\s*=\s*'
        r'liveHealthWatchCanShowMetrics\(watchSnapshot\)\s*&&\s*'
        r'watchSnapshot\.lastSyncAt\s*!=\s*null;',
      ),
      reason: 'Last sync needs measured data and an actual sync time.',
    );
    expect(card, contains('child: _DashboardHealthDeviceSection('));
    expect(
      card,
      contains('ConnectedHealthStatusDot(status: watchSnapshot.status)'),
    );
    expect(card, contains('if (baseUsable) ...snapshot.signals'));
    expect(card, contains('?latestHeartRate'));
  });
}
