import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_entry_repository.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_protocol.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = 'owner';
  const watchId = '324c3221-f171-4ee1-b330-54d759319568';
  const requestId = 'dfefccd6-2ee0-4dc6-b3ac-9733733a8f6a';
  final event = DateTime(2026, 12, 3, 21, 58);
  final day = const DiaryDayPolicy.calendar().resolve(occurredAt: event);
  final pairRequest = WearableDiaryRequest.parse(
    jsonEncode({
      'v': 1,
      'type': 'pair',
      'id': '44a4f270-e986-4bc8-bee6-b6dfd5755279',
      'watchId': watchId,
      'occurredAtMs': event.millisecondsSinceEpoch,
      'quickCalorieV': 1,
    }),
  )!;
  final pair = WearableDiaryPair.create(
    owner: owner,
    peer: 'watch',
    request: pairRequest,
  );
  final envelope = <String, Object?>{
    'v': 1,
    'id': requestId,
    'watchId': watchId,
    'epoch': pair.epoch,
    'dayKey': day.dayKey,
    'dayTicket': pair.issueDayTicket(day),
    'occurredAtMs': event.millisecondsSinceEpoch,
  };
  final calories = {
    ...envelope,
    'type': 'calories',
    'amountKcal': 475,
    'mealType': 'dinner',
  };
  WearableDiaryRequest? parse(Map<String, Object?> values) =>
      WearableDiaryRequest.parse(jsonEncode(values));

  test(
    'valid calories are day-bound, with extra units and capabilities rejected',
    () {
      expect(pairRequest.requestsQuickCalories, isTrue);
      final request = parse(calories)!;
      expect(pair.acceptsDay(request), isTrue);
      expect(request.mealType, 'dinner');
      expect(request.amountKcal, 475);
      expect(request.requestsQuickCalories, isFalse);
      for (final wrong in <Map<String, Object?>>[
        {'amountKcal': 0},
        {'amountKcal': 10001},
        {'amountKcal': 475.0},
        {'amountMl': 250},
        {'mealType': 'other'},
        {'quickCalorieV': 1},
        {'nutritionV': 1},
      ]) {
        expect(
          parse({...calories, ...wrong}),
          isNull,
          reason: wrong.toString(),
        );
      }
      expect(
        pair.acceptsDay(
          parse({
            ...calories,
            'occurredAtMs': day.nextBoundaryInstant.millisecondsSinceEpoch,
          })!,
        ),
        isFalse,
      );
    },
  );

  test(
    'calories save once in the chosen meal with unknown macro evidence',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final entries = WearableDiaryEntryRepository(db);
      Future<WearableDiaryEntryResult> record(Map<String, Object?> values) =>
          entries.record(parse(values)!, ownerId: owner, isCurrent: () => true);
      expect(await Future.wait([record(calories), record(calories)]), [
        WearableDiaryEntryResult.stored,
        WearableDiaryEntryResult.stored,
      ]);
      expect(
        await record({...calories, 'mealType': 'breakfast'}),
        WearableDiaryEntryResult.idConflict,
      );
      expect(
        await record({...envelope, 'type': 'water', 'amountMl': 250}),
        WearableDiaryEntryResult.idConflict,
      );
      final meal = await db.select(db.meals).getSingle();
      expect((meal.dayKey, meal.type), (day.dayKey, 'dinner'));
      expect(await db.select(db.mealItems).get(), hasLength(1));
      final ledger = await DailyLogRepository(
        db,
      ).readLedger(day.localDisplayDate);
      expect(
        (ledger.calories, ledger.protein, ledger.carbohydrates, ledger.fat),
        (475.0, null, null, null),
      );
    },
  );

  test(
    'a switched account rolls back the meal, food, and receipt together',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final entries = WearableDiaryEntryRepository(db);
      final request = parse(calories)!;
      var checks = 0;
      expect(
        await entries.record(
          request,
          ownerId: owner,
          isCurrent: () => ++checks < 4,
        ),
        WearableDiaryEntryResult.ownerChanged,
      );
      expect(await db.select(db.meals).get(), isEmpty);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(await db.select(db.foods).get(), isEmpty);
      expect(
        await entries.record(request, ownerId: owner, isCurrent: () => true),
        WearableDiaryEntryResult.stored,
      );
      expect(await db.select(db.mealItems).get(), hasLength(1));
    },
  );
}
