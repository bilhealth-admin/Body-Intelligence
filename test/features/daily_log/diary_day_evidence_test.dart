import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/diary_day_evidence_store.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  final policy = DiaryDayPolicy.custom(
    zoneId: 'UTC',
    cutoffMinutes: 240,
    locationForId: (_) => tz.UTC,
  );
  final instant = DateTime.utc(2026, 10, 11, 1, 45);
  final day = DateTime(2026, 10, 10);
  final inferred = DiaryDayEvidence.capture(
    policy.resolve(occurredAt: instant),
    observedOffset: const Duration(hours: 3),
    observedZoneId: 'Asia/Amman',
  );
  final explicit = DiaryDayEvidence.capture(
    policy.resolve(
      occurredAt: instant.add(const Duration(minutes: 4)),
      selectedDate: day,
    ),
    observedOffset: const Duration(hours: 3),
    observedZoneId: 'Asia/Amman',
  );

  test(
    'an identical civil date retains a different decision and both zones',
    () {
      expect(inferred.dayKey, explicit.dayKey);
      expect(inferred.source, DiaryDaySource.customCutoff);
      expect(explicit.source, DiaryDaySource.explicitSelection);
      final record = DiaryDayEvidence.decode(inferred.encode());
      expect(record.eventInstant, instant);
      expect(record.observedZoneId, 'Asia/Amman');
      expect(record.observedOffset, const Duration(hours: 3));
      expect(record.policyZoneId, 'UTC');
      expect(record.policyCutoffMinutes, 240);
      expect(
        () => DiaryDayEvidence.decode(
          inferred.encode().replaceFirst('customCutoff', 'persisted'),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'food entries in one meal keep separate receipts and reject a wrong day',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'diary-a',
      );
      addTearDown(db.close);
      final reader = DiaryDayEvidenceStore(db);
      final meals = MealRepository(db);
      final food = await db
          .into(db.foods)
          .insert(
            FoodsCompanion.insert(
              name: 'Fixture rice',
              calories: 120,
              protein: 2,
              carbs: 25,
              fats: 0,
            ),
          );
      Future<MealItem> save(DateTime date, DiaryDayEvidence evidence) =>
          meals.addReviewedFoodAtomically(
            date: date,
            mealType: 'dinner',
            foodId: food,
            quantity: 100,
            quantityInGrams: true,
            dayEvidence: evidence,
          );

      final first = await save(day, inferred);
      final second = await save(day, explicit);
      expect(first.mealId, second.mealId);
      expect(
        (await reader.read(DiaryDayEvidenceKind.food, first.uuid))?.encode(),
        inferred.encode(),
      );
      expect(
        (await reader.read(DiaryDayEvidenceKind.food, second.uuid))?.encode(),
        explicit.encode(),
      );
      await expectLater(
        save(DateTime(2026, 10, 11), explicit),
        throwsStateError,
      );
      expect(await db.select(db.meals).get(), hasLength(1));
      expect(await db.select(db.mealItems).get(), hasLength(2));

      final other = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'diary-b',
      );
      addTearDown(other.close);
      expect(
        await DiaryDayEvidenceStore(
          other,
        ).read(DiaryDayEvidenceKind.food, first.uuid),
        isNull,
      );
    },
  );

  test(
    'water receipt is atomic and legacy rows retain unknown provenance',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final water = WaterRepository(db);
      final historical = await water.add(occurredAt: instant, amountMl: 100);
      final id = await water.addRecorded(
        occurredAt: instant,
        amountMl: 250,
        diaryDate: day,
        evidence: inferred,
      );
      final rows = {
        for (final row in await db.select(db.waterEntries).get()) row.id: row,
      };
      final reader = DiaryDayEvidenceStore(db);
      expect(rows[id]?.dayKey, inferred.dayKey);
      expect(
        (await reader.read(DiaryDayEvidenceKind.water, rows[id]!.uuid))?.source,
        DiaryDaySource.customCutoff,
      );
      expect(
        await reader.read(DiaryDayEvidenceKind.water, rows[historical]!.uuid),
        isNull,
      );
      await expectLater(
        water.addRecorded(
          occurredAt: instant,
          amountMl: 250,
          diaryDate: DateTime(2026, 10, 12),
          evidence: inferred,
        ),
        throwsStateError,
      );
      expect(await db.select(db.waterEntries).get(), hasLength(2));
      expect(await water.totalForDay(day), 250);
    },
  );
}
