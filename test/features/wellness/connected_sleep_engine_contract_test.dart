import 'dart:io';

import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/wellness/presentation/sleep_insights_projection.dart';
import 'package:flutter_test/flutter_test.dart';

String _librarySource(String path) {
  final library = File(path);
  final entrypoint = library.readAsStringSync();
  final parts = RegExp(r"part '([^']+)';")
      .allMatches(entrypoint)
      .map((match) => File('${library.parent.path}/${match.group(1)!}'));
  return <String>[
    entrypoint,
    for (final part in parts) part.readAsStringSync(),
  ].join('\n');
}

void main() {
  test('sleep UI prefers verified connected evidence with source and sync', () {
    final page = File(
      'lib/features/wellness/presentation/sleep_tracker_experience.dart',
    ).readAsStringSync();
    expect(page, contains('connectedHealthProvider'));
    expect(page, contains('hasVerifiedSleepConnection(snapshot)'));
    expect(page, contains('verifiedNativeSleepNight(signal, now)'));
    expect(page, contains("Key('sleep-connected-source')"));
    expect(page, contains('wellnessSleepMeasuredByLabel(context)'));
    expect(
      page,
      contains('connectedHealthDisplayName(context, connectedSleep.signal)'),
    );
    expect(
      page,
      isNot(contains('connectedHealthDisplaySource(connectedSleep.signal)')),
    );
    expect(page, contains('wellnessSleepStageLabel(context, stage)'));
    expect(page, contains("tr('Last sync'"));
    expect(page, contains("Key('sleep-measured-stages')"));
    expect(page, contains("signal.attributes['measuredStages']"));
    expect(page, contains("signal.attributes['stages']"));
    for (final excluded in const ['awake', 'inBed', 'unknown', 'unspecified']) {
      expect(page, contains("'$excluded'"));
    }
    expect(page, isNot(contains('Sleep stages appear only when')));
    expect(page, contains("Key('sleep-connect-health')"));
  });

  test(
    'sleep refuses retained measurements when read access is unverified',
    () {
      final now = DateTime(2026, 11, 28, 9);
      final sample = ConnectedHealthSignalView(
        key: 'sleep',
        value: 7,
        unit: 'h',
        source: 'Watch',
        observedAt: now.subtract(const Duration(hours: 8)),
        confidence: 1,
      );
      final snapshot = ConnectedHealthSnapshot(
        status: ConnectedHealthStatus.synchronized,
        platformSource: 'Apple Health',
        availableSources: const ['Apple Health'],
        signals: [sample],
        signalHistory: [sample],
        importedCount: 1,
        lastSyncAt: now,
        failureCode: null,
        deviceVerified: true,
        bilReadRequestRecorded: true,
      );
      expect(hasVerifiedSleepConnection(snapshot), isTrue);
      expect(verifiedNativeSleepNight(sample, now), isNotNull);
      expect(
        verifiedNativeSleepNight(sample, now.subtract(const Duration(days: 1))),
        isNull,
      );

      for (final unverified in [
        snapshot.copyWith(status: ConnectedHealthStatus.authorizationRequested),
        snapshot.copyWith(status: ConnectedHealthStatus.permissionDenied),
        snapshot.copyWith(
          platformSource: 'Health Connect',
          androidReadPermissionGranted: false,
        ),
        snapshot.copyWith(bilReadRequestRecorded: false),
      ]) {
        expect(hasVerifiedSleepConnection(unverified), isFalse);
        final projection = projectSleepInsights(
          native: unverified,
          manualRows: const [],
          now: now,
          windowDays: 7,
        );
        expect(projection.latest, isNull);
        expect(projection.average, isNull);
      }
    },
  );

  test('connected signal view preserves native stage evidence', () {
    final model = File(
      'lib/features/connected_health/connected_health_model.dart',
    ).readAsStringSync();
    expect(model, contains('this.attributes = const <String, Object?>{}'));
    expect(
      model,
      contains('Map<String, Object?>.unmodifiable(signal.attributes)'),
    );
  });

  test('Coach context dedupes connected sleep over same-night manual data', () {
    final provider = _librarySource(
      'lib/features/intelligence_center/services/coach_context_provider.dart',
    );
    expect(provider, contains('connectedHealthProvider'));
    expect(provider, contains('connectedHealth?.deviceVerified == true'));
    expect(
      provider,
      matches(
        RegExp(
          r"'sleep'\s*:\s*connectedSleep\s*!=\s*null[\s\S]*?"
          r"'source'\s*:\s*'connected_health'",
        ),
      ),
    );
    expect(provider, contains("'sleepSource'] = 'connected_health'"));
    expect(provider, contains("'sleepDeviceSource'] = signal.source"));
    expect(provider, contains("'sleepLastSyncAt']"));
    expect(provider, contains('signal.observedAt.isAfter(previousAt)'));
  });
}
