import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/settings/diary_wake_suggestion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

ConnectedHealthSignalView _sleep(DateTime start, {String? endedAt}) =>
    ConnectedHealthSignalView(
      key: 'sleep',
      value: 7,
      unit: 'h',
      source: 'synthetic native sleep',
      observedAt: start,
      confidence: 1,
      attributes: {'endedAt': ?endedAt},
    );

ConnectedHealthSnapshot _snapshot(
  List<ConnectedHealthSignalView> nights, {
  bool granted = true,
}) => ConnectedHealthSnapshot(
  status: ConnectedHealthStatus.synchronized,
  platformSource: 'fixture Apple Health',
  availableSources: const [],
  signals: const [],
  importedCount: nights.length,
  lastSyncAt: DateTime.utc(2026, 11, 27, 8),
  failureCode: null,
  deviceVerified: true,
  signalHistory: nights,
  bilReadRequestRecorded: granted,
);

void main() {
  test('uses an actual recent recorded sleep end in the chosen zone', () {
    final chosenZone = tz.Location('Fixture/+03', [], [], [
      const tz.TimeZone(Duration(hours: 3), isDst: false, abbreviation: 'FST'),
    ]);
    final suggestion = diaryWakeSuggestion(
      snapshot: _snapshot([
        _sleep(DateTime.utc(2026, 11, 26, 21), endedAt: '2026-11-27T04:40:00Z'),
        _sleep(DateTime.utc(2026, 11, 25, 21), endedAt: '2026-11-26T05:15:00Z'),
      ]),
      zone: chosenZone,
      now: DateTime.utc(2026, 11, 27, 8),
    );
    expect(suggestion, isNotNull);
    expect((suggestion!.hour, suggestion.minute), (7, 40));
    expect(suggestion.toUtc(), DateTime.utc(2026, 11, 27, 4, 40));
  });

  test(
    'missing, undated, old, future and revoked sleep keep manual available',
    () {
      final now = DateTime.utc(2026, 11, 27, 8);
      final valid = _sleep(
        DateTime.utc(2026, 11, 26, 21),
        endedAt: '2026-11-27T04:40:00Z',
      );
      for (final snapshot in [
        null,
        _snapshot([valid], granted: false),
        _snapshot([_sleep(DateTime.utc(2026, 11, 26, 21))]),
        _snapshot([
          _sleep(
            DateTime.utc(2026, 11, 26, 21),
            endedAt: '2026-11-27T04:40:00',
          ),
        ]),
        _snapshot([
          _sleep(
            DateTime.utc(2026, 11, 26, 21),
            endedAt: '2026-11-27T09:40:00Z',
          ),
        ]),
        _snapshot([
          _sleep(
            DateTime.utc(2026, 11, 19, 21),
            endedAt: '2026-11-20T04:40:00Z',
          ),
        ]),
      ]) {
        expect(
          diaryWakeSuggestion(snapshot: snapshot, zone: tz.UTC, now: now),
          isNull,
        );
      }
    },
  );
}
