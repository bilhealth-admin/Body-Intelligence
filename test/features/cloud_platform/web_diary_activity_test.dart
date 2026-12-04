import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_diary_event_sync.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_activity.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_copy.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '00000000-0000-4000-8000-000000000001';
const _other = '00000000-0000-4000-8000-000000000002';
const _water = Key('web-diary-water-total');
const _exercise = Key('web-diary-exercise-history');

void main() {
  test(
    'only verified scopes for the bound owner and selected logical day are read',
    () async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: _owner,
      );
      addTearDown(database.close);
      final day = DateTime(2026, 12, 3);
      final later = DateTime(2026, 12, 4);
      final at = DateTime.utc(2026, 12, 4, 3, 2, 1, 123, 456);

      Future<WebDiaryActivityDay?> read({
        String owner = _owner,
        DateTime? selected,
        bool water = true,
        bool exercise = true,
        bool current = true,
      }) => WebDiaryActivityDay.read(
        database: database,
        ownerId: owner,
        day: selected ?? day,
        waterReady: water,
        exerciseReady: exercise,
        isCurrent: () => current,
      );

      expect(await read(), isNull);
      await LocalDataAccountBoundary(database).bindAuthenticatedOwner(_owner);
      final water = WaterRepository(database);
      await water.add(amountMl: 420, diaryDate: day, occurredAt: at);
      final deleted = await water.add(
        amountMl: 310,
        diaryDate: day,
        occurredAt: at,
      );
      await water.delete(deleted);
      await water.add(amountMl: 240, diaryDate: later, occurredAt: at);
      final exercises = DailyLogRepository(database);
      await exercises.save(date: day, exerciseNotes: 'Private free-form note');
      String line(String name) => jsonEncode({
        'id': 'walk',
        'name': name,
        'minutes': 15,
        'recordedAt': at.toIso8601String(),
      });
      await exercises.appendExerciseNotes(
        date: day,
        encodedEntries: [line('Old workout without a receipt')],
      );
      await exercises.appendRecordedExerciseNotes(
        date: day,
        encodedEntries: [line('Brisk walk')],
        evidence: DiaryDayEvidence.capture(
          const DiaryDayPolicy.calendar().resolve(
            occurredAt: at,
            selectedDate: day,
          ),
          observedZoneId: 'Asia/Amman',
        ),
        isCurrent: () => true,
        captureForSync: false,
      );

      expect(await read(water: false, exercise: false), isNull);
      expect(await read(owner: _other), isNull);
      expect(await read(current: false), isNull);
      expect((await read(exercise: false))?.waterMl, 420);
      expect((await read(exercise: false))?.exerciseTitles, isNull);
      expect((await read(water: false))?.waterMl, isNull);
      expect((await read(water: false))?.exerciseTitles, ['Brisk walk']);
      expect((await read(selected: later))?.waterMl, 240);
      expect((await read(selected: later))?.exerciseTitles, isEmpty);
      expect((await read(selected: DateTime(2026, 12, 5)))?.waterMl, 0);
    },
  );

  testWidgets(
    'replacing a round hides previous data until fresh per-scope readback',
    (tester) async {
      Future<void> show(Future<WebDiaryActivityDay?> result) =>
          tester.pumpWidget(
            MaterialApp(
              home: Scaffold(body: WebDiaryActivityPanel(readback: result)),
            ),
          );
      await show(
        Future.value(
          const WebDiaryActivityDay(
            waterMl: 420,
            exerciseTitles: ['Brisk walk'],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('420 mL'), findsOneWidget);
      expect(find.text('Brisk walk'), findsOneWidget);

      final nextRound = Completer<WebDiaryActivityDay?>();
      await show(nextRound.future);
      await tester.pump();
      expect(find.byKey(_water), findsNothing);
      expect(find.byKey(_exercise), findsNothing);
      expect(find.text('0 mL'), findsNothing);

      nextRound.complete(
        const WebDiaryActivityDay(exerciseTitles: ['Mobility flow']),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_water), findsNothing);
      expect(find.text('Brisk walk'), findsNothing);
      expect(find.text('Mobility flow'), findsOneWidget);

      await show(Future.value(null));
      await tester.pumpAndSettle();
      expect(find.byKey(_exercise), findsNothing);
    },
  );

  test('activity captions resolve across all 25 supported web languages', () {
    for (final tag in BilLocalePolicy.productionTags) {
      final locale = BilLocalePolicy.localeFromTag(tag);
      expect(WebDiaryCopy.resolve(tag, 'Water', 'الماء'), isNotEmpty);
      expect(
        WebDiaryCopy.resolve(
          tag,
          'No activity logged',
          'لا توجد تمارين مسجّلة',
        ),
        isNotEmpty,
      );
      expect(
        DiaryEventSyncCopy.text(locale, DiaryEventSyncText.exercise),
        isNotEmpty,
      );
      expect(
        RegExp(
          r'\{value\}',
        ).allMatches(WebDiaryCopy.resolve(tag, '{value} mL', '{value} مل')),
        hasLength(1),
      );
    }
  });
}
