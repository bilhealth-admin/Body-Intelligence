import 'dart:async';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_day_selection.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  const zoneId = 'America/New_York';
  const custom =
      '{"version":1,"mode":"customCutoff",'
      '"zoneId":"America/New_York","cutoffMinutes":240}';
  late tz.LocationDatabase zones;

  setUpAll(() {
    tz_data.initializeTimeZones();
    zones = tz.LocationDatabase()..add(tz.getLocation(zoneId));
  });

  Future<AppDatabase> ownerDatabase(String owner) async {
    final database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: owner,
    );
    addTearDown(database.close);
    await LocalDataAccountBoundary(database).bindAuthenticatedOwner(owner);
    return database;
  }

  test(
    'the browser reads its own saved policy and keeps a missing one at calendar default',
    () async {
      final first = await ownerDatabase('qa-web-first');
      final second = await ownerDatabase('qa-web-second');
      await PreferencesRepository(
        first,
      ).set(diaryDayPolicyPreferenceKey, custom);
      final firstPolicy = await watchWebDiaryDayPolicy(
        database: first,
        ownerId: 'qa-web-first',
        isCurrent: () => true,
        loadLocations: () async => zones,
      ).first;
      final secondPolicy = await watchWebDiaryDayPolicy(
        database: second,
        ownerId: 'qa-web-second',
        isCurrent: () => true,
        loadLocations: () async => throw StateError('Unexpected tzdb load'),
      ).first;
      expect(firstPolicy.zoneId, zoneId);
      expect(firstPolicy.cutoffMinutes, 240);
      expect(secondPolicy.usesDeviceCalendar, isTrue);
      expect(
        () => watchWebDiaryDayPolicy(
          database: first,
          ownerId: 'qa-web-second',
          isCurrent: () => true,
          loadLocations: () async => zones,
        ),
        throwsStateError,
      );
    },
  );

  test(
    'invalid saved policy stays unavailable and a retired visit cannot receive the setting',
    () async {
      const owner = 'qa-web-retired';
      final database = await ownerDatabase(owner);
      final preferences = PreferencesRepository(database);
      await preferences.set(diaryDayPolicyPreferenceKey, '{}');
      await expectLater(
        watchWebDiaryDayPolicy(
          database: database,
          ownerId: owner,
          isCurrent: () => true,
          loadLocations: () async => throw StateError('Unexpected tzdb load'),
        ).first,
        throwsFormatException,
      );
      await preferences.set(diaryDayPolicyPreferenceKey, custom);
      final waiting = Completer<void>();
      final supplyZones = Completer<tz.LocationDatabase>();
      var current = true;
      final loaded = watchWebDiaryDayPolicy(
        database: database,
        ownerId: owner,
        isCurrent: () => current,
        loadLocations: () {
          waiting.complete();
          return supplyZones.future;
        },
      ).first;
      final rejected = expectLater(loaded, throwsStateError);
      await waiting.future;
      current = false;
      supplyZones.complete(zones);
      await rejected;
    },
  );

  test(
    'browser uses the selected fallback when recorded wake evidence is unavailable',
    () async {
      const owner = 'qa-web-wake';
      final database = await ownerDatabase(owner);
      await PreferencesRepository(database).set(
        diaryDayPolicyPreferenceKey,
        custom.replaceFirst('customCutoff', 'recordedWake'),
      );
      final selection = WebDiaryDaySelection()
        ..policy = await watchWebDiaryDayPolicy(
          database: database,
          ownerId: owner,
          isCurrent: () => true,
          loadLocations: () async => zones,
        ).first;
      final before = DateTime.utc(2026, 3, 8, 7, 59);
      expect(
        selection.currentAssignment(before)?.source,
        DiaryDaySource.wakeFallback,
      );
      expect(selection.currentAssignment(before)?.dayKey, '2026-03-07');
      selection.choose(DateTime(2026, 3, 4));
      expect(
        selection.assignmentForWrite(before)?.source,
        DiaryDaySource.explicitSelection,
      );
      expect(selection.assignmentForWrite(before)?.dayKey, '2026-03-04');
    },
  );

  test(
    'DST boundaries affect following today but preserve a review and explicit history',
    () {
      final day = WebDiaryDaySelection()
        ..policy = DiaryDayPolicy.decode(custom, locationForId: zones.get);
      final before = DateTime.utc(2026, 3, 8, 7, 59);
      final boundary = DateTime.utc(2026, 3, 8, 8);
      final reviewDate = day.dateAt(before);
      expect(reviewDate, DateTime.utc(2026, 3, 7));
      expect(day.currentAssignment(before)?.nextBoundaryInstant, boundary);
      expect(day.dateAt(boundary), DateTime.utc(2026, 3, 8));
      expect(reviewDate, DateTime.utc(2026, 3, 7));
      day.choose(WebDiaryDaySelection.step(reviewDate!, -1));
      day.policy = const DiaryDayPolicy.calendar();
      expect(day.dateAt(boundary), DateTime.utc(2026, 3, 6));
      day.policy = null;
      expect(day.dateAt(boundary), DateTime.utc(2026, 3, 6));
      day.followCurrentDay();
      expect(day.dateAt(boundary), isNull);
    },
  );
}
