import 'dart:async';

import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/connected_health/providers/connected_health_provider.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late tz.LocationDatabase timeZones;
  setUpAll(() async {
    final container = ProviderContainer();
    try {
      timeZones = await container.read(diaryDayTimeZonesProvider.future);
    } finally {
      container.dispose();
    }
  });

  DiaryDayPolicy custom(String zoneId, int cutoffMinutes) =>
      DiaryDayPolicy.custom(
        zoneId: zoneId,
        cutoffMinutes: cutoffMinutes,
        locationForId: timeZones.get,
      );

  test('missing preference preserves the device calendar and true event', () {
    final event = DateTime(2026, 12, 3, 0, 12, 34, 567, 890);
    final result = DiaryDayPolicy.decode(null).resolve(occurredAt: event);

    expect(result.dayKey, dayKeyFor(event));
    expect(result.civilDate, DateTime.utc(2026, 12, 3));
    expect(result.dayStartInstant, DateTime(2026, 12, 3).toUtc());
    expect(result.nextBoundaryInstant, DateTime(2026, 12, 4).toUtc());
    expect(result.eventInstant, event.toUtc());
    expect(result.observedOffset, event.timeZoneOffset);
    expect(result.source, DiaryDaySource.deviceCalendar);
  });

  test('honors explicit civil dates and retains existing stored dates', () {
    final event = DateTime.utc(2026, 12, 3, 6, 30);
    final firstPolicy = custom('America/New_York', 240);
    final resolved = firstPolicy.resolve(
      occurredAt: event,
      observedOffset: const Duration(hours: 9),
    );
    expect(resolved.dayKey, '2026-12-02');
    expect(resolved.eventInstant, event);
    expect(resolved.observedOffset, const Duration(hours: 9));
    expect(resolved.dayStartInstant, DateTime.utc(2026, 12, 2, 9));
    expect(resolved.nextBoundaryInstant, DateTime.utc(2026, 12, 3, 9));

    final selected = firstPolicy.resolve(
      occurredAt: event,
      selectedDate: DateTime.utc(2026, 11, 30, 23, 59),
    );
    expect(selected.dayKey, '2026-11-30');
    expect(selected.eventInstant, event);
    expect(selected.source, DiaryDaySource.explicitSelection);

    final nextPolicy = custom('Asia/Tokyo', 0);
    expect(nextPolicy.resolve(occurredAt: event).dayKey, '2026-12-03');
    final retained = nextPolicy.resolve(
      occurredAt: event,
      persistedDayKey: resolved.dayKey,
      observedOffset: resolved.observedOffset,
    );
    expect(retained.dayKey, resolved.dayKey);
    expect(retained.eventInstant, resolved.eventInstant);
    expect(retained.observedOffset, resolved.observedOffset);
    expect(retained.source, DiaryDaySource.persisted);
    expect(
      () =>
          nextPolicy.resolve(occurredAt: event, persistedDayKey: '2026-02-30'),
      throwsFormatException,
    );
  });

  test(
    'uses an actual wake across a DST fold without overwriting saved history',
    () {
      final manual = DiaryDayPolicy.custom(
        zoneId: 'America/New_York',
        cutoffMinutes: 90,
        followsRecordedWake: true,
        locationForId: timeZones.get,
      );
      final actualWake = DateTime.utc(2025, 11, 2, 6, 30); // second 1:30
      final event = DateTime.utc(2025, 11, 2, 5, 45);
      final observed = manual.withObservedWakeTimes([actualWake]);
      final alreadySaved = manual.resolve(occurredAt: event);
      expect(alreadySaved.dayKey, '2025-11-02');
      expect(alreadySaved.source, DiaryDaySource.wakeFallback);
      final before = observed.resolve(occurredAt: event);
      expect(before.dayKey, '2025-11-01');
      expect(before.nextBoundaryInstant, actualWake);
      expect(before.source, DiaryDaySource.recordedWake);
      expect(observed.resolve(occurredAt: actualWake).dayKey, '2025-11-02');
      expect(
        observed
            .resolve(occurredAt: event, persistedDayKey: alreadySaved.dayKey)
            .dayKey,
        alreadySaved.dayKey,
      );
      expect(
        observed
            .resolve(occurredAt: event, selectedDate: DateTime(2025, 10, 31))
            .dayKey,
        '2025-10-31',
      );
      final evidence = DiaryDayEvidence.capture(before);
      expect(
        DiaryDayEvidence.decode(evidence.encode()).source,
        DiaryDaySource.recordedWake,
      );
      expect(evidence.encode(), isNot(contains(actualWake.toIso8601String())));
      expect(observed.encode(), manual.encode());
      final reopened = DiaryDayPolicy.decode(
        observed.encode(),
        locationForId: timeZones.get,
      );
      expect(reopened.followsRecordedWake, isTrue);
      expect(reopened.resolve(occurredAt: event).dayKey, alreadySaved.dayKey);
    },
  );

  test(
    'owner-scoped health observation powers the ordinary policy provider with a fallback',
    () async {
      final prefs = _Preferences();
      addTearDown(prefs.stored.close);
      final now = DateTime.utc(2026, 12, 3, 15);
      final wake = DateTime.utc(2026, 12, 3, 7);
      final sample = ConnectedHealthSignalView(
        key: 'sleep',
        value: 7,
        unit: 'h',
        source: 'Fixture Health',
        observedAt: wake.subtract(const Duration(hours: 7)),
        confidence: 0.9,
        attributes: {'endedAt': wake.toIso8601String()},
      );
      final source = ConnectedHealthSnapshot(
        status: ConnectedHealthStatus.synchronized,
        platformSource: 'Fixture Health',
        availableSources: const ['Fixture Health'],
        signals: [sample],
        importedCount: 1,
        lastSyncAt: now,
        failureCode: null,
        deviceVerified: true,
        bilReadRequestRecorded: true,
      );
      final ownerObservation =
          NotifierProvider<_Health, ConnectedHealthSnapshot?>(
            () => _Health(source),
          );
      final container = ProviderContainer(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          diaryDayTimeZonesProvider.overrideWith((_) async => timeZones),
          diaryDayWakeClockProvider.overrideWithValue(() => now),
          connectedHealthSnapshotForOwnerProvider.overrideWith(
            (ref, owner) =>
                owner == 'fixture-owner' ? ref.watch(ownerObservation) : null,
          ),
        ],
      );
      addTearDown(container.dispose);
      final read = Completer<DiaryDayPolicy>();
      final subscription = container.listen(diaryDayPolicyProvider, (_, value) {
        if (value.asData case final data? when !read.isCompleted) {
          read.complete(data.value);
        }
      });
      addTearDown(subscription.close);
      prefs.stored.add(
        DiaryDayPolicy.custom(
          zoneId: 'Asia/Amman',
          cutoffMinutes: 240,
          followsRecordedWake: true,
          locationForId: timeZones.get,
        ).encode(),
      );
      final event = DateTime.utc(2026, 12, 3, 5);
      expect(
        (await read.future).resolve(occurredAt: event).dayKey,
        '2026-12-02',
      );
      container.read(ownerObservation.notifier).revoke();
      await container.pump();
      final fallback = container
          .read(diaryDayPolicyProvider)
          .requireValue
          .resolve(occurredAt: event);
      expect(fallback.dayKey, '2026-12-03');
      expect(fallback.source, DiaryDaySource.wakeFallback);
    },
  );

  test('moves a nonexistent spring cutoff to the first valid instant', () {
    final policy = custom('America/New_York', 150);
    final before = policy.resolve(
      occurredAt: DateTime.utc(2025, 3, 9, 6, 59, 59, 999, 999),
    );
    final after = policy.resolve(occurredAt: DateTime.utc(2025, 3, 9, 7));

    expect(before.dayKey, '2025-03-08');
    expect(before.nextBoundaryInstant, DateTime.utc(2025, 3, 9, 7));
    expect(after.dayKey, '2025-03-09');
    expect(after.dayStartInstant, before.nextBoundaryInstant);
    expect(after.nextBoundaryInstant, DateTime.utc(2025, 3, 10, 6, 30));
  });

  test('uses first repeated cutoff and never changes back on fall fold', () {
    final policy = custom('America/New_York', 90);
    final before = policy.resolve(
      occurredAt: DateTime.utc(2025, 11, 2, 5, 29, 59),
    );
    final first = policy.resolve(occurredAt: DateTime.utc(2025, 11, 2, 5, 30));
    final repeated = policy.resolve(
      occurredAt: DateTime.utc(2025, 11, 2, 6, 15),
    );

    expect(before.dayKey, '2025-11-01');
    expect(before.nextBoundaryInstant, DateTime.utc(2025, 11, 2, 5, 30));
    expect(first.dayKey, '2025-11-02');
    expect(repeated.dayKey, first.dayKey);
    expect(repeated.dayStartInstant, first.dayStartInstant);
    expect(repeated.nextBoundaryInstant, DateTime.utc(2025, 11, 3, 6, 30));
  });

  test('midnight calendar boundaries span 23 or 25 real hours on DST days', () {
    final policy = custom('America/New_York', 0);
    final spring = policy.resolve(occurredAt: DateTime.utc(2025, 3, 9, 12));
    final fall = policy.resolve(occurredAt: DateTime.utc(2025, 11, 2, 12));
    expect(
      spring.nextBoundaryInstant.difference(spring.dayStartInstant),
      const Duration(hours: 23),
    );
    expect(
      fall.nextBoundaryInstant.difference(fall.dayStartInstant),
      const Duration(hours: 25),
    );
  });

  test('a fully skipped civil date gets no automatic assignments', () {
    final policy = custom('Pacific/Apia', 240);
    final before = policy.resolve(occurredAt: DateTime.utc(2011, 12, 30, 13));
    final after = policy.resolve(occurredAt: DateTime.utc(2011, 12, 30, 14));
    expect(before.dayKey, '2011-12-29');
    expect(after.dayKey, '2011-12-31');
    expect(before.nextBoundaryInstant, after.dayStartInstant);
  });

  test('validates version, cutoff, IANA zone and round-trip preferences', () {
    final policy = custom('Asia/Amman', 225);
    final restored = DiaryDayPolicy.decode(
      policy.encode(),
      locationForId: timeZones.get,
    );
    expect(restored.zoneId, 'Asia/Amman');
    expect(restored.cutoffMinutes, 225);
    expect(
      DiaryDayPolicy.decode(
        const DiaryDayPolicy.calendar().encode(),
      ).usesDeviceCalendar,
      isTrue,
    );
    expect(
      () => DiaryDayPolicy.decode('{"version":2,"mode":"deviceCalendar"}'),
      throwsFormatException,
    );
    expect(() => custom('Asia/Amman', 1440), throwsRangeError);
    expect(
      () => custom('Asia/UnknownCity', 240),
      throwsA(isA<tz.LocationNotFoundException>()),
    );
  });

  test(
    'loads the locked asset without changing notification timezone',
    () async {
      tz_data.initializeTimeZones();
      final original = tz.local;
      final notificationZone = tz.getLocation('Asia/Amman');
      tz.setLocalLocation(notificationZone);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      addTearDown(() => tz.setLocalLocation(original));

      final diaryZones = await container.read(diaryDayTimeZonesProvider.future);
      final diaryZone = diaryZones.get('America/New_York');
      expect(diaryZones, isNot(same(tz.timeZoneDatabase)));
      expect(diaryZone.name, 'America/New_York');
      expect(tz.local, same(notificationZone));
    },
  );

  test(
    'owner switches invalidate the policy and missing TZ data blocks custom',
    () async {
      final first = _Preferences();
      final second = _Preferences();
      addTearDown(first.stored.close);
      addTearDown(second.stored.close);
      final owner = NotifierProvider<_Owner, PreferencesRepository>(
        () => _Owner(first),
      );
      final zones = Completer<tz.LocationDatabase>();
      final container = ProviderContainer(
        overrides: [
          preferencesRepositoryProvider.overrideWith((ref) => ref.watch(owner)),
          diaryDayTimeZonesProvider.overrideWith((ref) => zones.future),
        ],
      );
      addTearDown(container.dispose);

      final defaultLoaded = Completer<DiaryDayPolicy>();
      final customFailed = Completer<Object>();
      final watcher = container.listen(diaryDayPolicyProvider, (_, value) {
        final data = value.asData?.value;
        if (data != null && !defaultLoaded.isCompleted) {
          defaultLoaded.complete(data);
        }
        final error = value.asError?.error;
        if (error != null && !customFailed.isCompleted) {
          customFailed.complete(error);
        }
      });
      addTearDown(watcher.close);

      first.stored.add(null);
      expect((await defaultLoaded.future).usesDeviceCalendar, isTrue);
      container.read(owner.notifier).use(second);
      expect(container.read(diaryDayPolicyProvider).isLoading, isTrue);
      expect(container.read(diaryDayPolicyProvider).asData, isNull);

      second.stored.add(custom('Asia/Amman', 240).encode());
      await container.pump();
      expect(container.read(diaryDayPolicyProvider).asData, isNull);
      zones.complete(tz.LocationDatabase());
      expect(await customFailed.future, isA<tz.LocationNotFoundException>());
    },
  );
}

final class _Owner extends Notifier<PreferencesRepository> {
  _Owner(this.initial);

  final PreferencesRepository initial;

  @override
  PreferencesRepository build() => initial;

  void use(PreferencesRepository repository) => state = repository;
}

final class _Preferences implements PreferencesRepository {
  final stored = StreamController<String?>();

  @override
  String get localOwnerId => 'fixture-owner';

  @override
  Stream<String?> watch(String key) {
    expect(key, diaryDayPolicyPreferenceKey);
    return stored.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Health extends Notifier<ConnectedHealthSnapshot?> {
  _Health(this.initial);
  final ConnectedHealthSnapshot initial;

  @override
  ConnectedHealthSnapshot build() => initial;

  void revoke() => state = const ConnectedHealthSnapshot.unavailable(
    bilReadRequestRecorded: false,
  );
}
