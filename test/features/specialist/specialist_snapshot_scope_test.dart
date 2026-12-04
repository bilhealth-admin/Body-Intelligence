import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_adapters.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'b20a0000-0000-4000-8000-000000000001';
const _other = 'b20a0000-0000-4000-8000-000000000002';

void main() {
  late AppDatabase db;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory(), localOwnerId: _owner);
  });
  tearDown(() => db.close());

  test(
    'snapshot shares only selected civil days and scopes, known zero and frozen history',
    () async {
      final first = DateTime(2026, 3, 8);
      final last = DateTime(2026, 3, 9);
      final outside = DateTime(2026, 3, 10);
      final diary = DailyLogRepository(db);
      final meals = MealRepository(db);
      Future<int> meal(
        DateTime day,
        String name, {
        bool incomplete = false,
      }) async {
        final food = await FoodRepository(db).addFood(
          name: name,
          category: 'custom',
          servingSize: 100,
          servingUnit: 'g',
          calories: incomplete ? 0 : 120,
          protein: incomplete ? 5 : 6,
          carbs: incomplete ? 0 : 10,
          carbsKnown: !incomplete,
          fats: incomplete ? 0 : 4,
          fiber: incomplete ? null : 2,
        );
        final id = await meals.createMeal(date: day, name: name, type: 'lunch');
        await meals.addMealItem(
          mealId: id,
          foodId: food,
          quantity: 100,
          quantityInGrams: true,
        );
        return id;
      }

      await meal(
        first,
        'Private food name must not be shared',
        incomplete: true,
      );
      final closedMeal = await meal(last, 'Closed meal');
      final outsideMeal = await meal(outside, 'Outside day must not be shared');
      // A later/earlier event instant never moves a row out of its stored diary
      // assignment, including a civil range spanning a DST transition.
      await (db.update(db.meals)..where((row) => row.id.equals(outsideMeal)))
          .write(MealsCompanion(date: Value(first)));
      await diary.save(
        date: first,
        steps: 0,
        sleepHours: 7.25,
        notes: 'Private diary context',
        exerciseNotes: 'Private workout names',
      );
      await diary.save(date: last, steps: 9000, sleepHours: 8);
      await diary.save(date: outside, steps: 999999, sleepHours: 24);
      await WeightRepository(db).addWeight(
        80,
        date: first,
        note: 'Private weight note',
        progressPhotoPath: '/private/progress.jpg',
      );
      await diary.closeDay(last);
      final frozen = await diary.readLedger(last);
      // Simulate a late local/cloud tombstone after the day was explicitly
      // closed. Reports must use its saved historical ledger, not today's rows.
      await (db.update(db.mealItems)
            ..where((row) => row.mealId.equals(closedMeal)))
          .write(MealItemsCompanion(deletedAt: Value(DateTime.now())));

      final period = SpecialistPeriod(first, last);
      final nutrition = await loadSpecialistJournalSnapshot(
        db,
        _owner,
        period,
        {SpecialistScope.nutrition},
        () => true,
      );
      expect(nutrition.map((row) => specialistDayKey(row.date)), [
        '2026-03-08',
        '2026-03-09',
      ]);
      expect(
        nutrition.every((row) => row.scope == SpecialistScope.nutrition),
        isTrue,
      );
      expect(nutrition.first.metrics, {
        'energy_kcal': 0,
        'protein_g': 5,
        'fat_g': 0,
      });
      expect(nutrition.last.metrics, {
        'energy_kcal': frozen.calories,
        'protein_g': frozen.protein,
        'carbohydrate_g': frozen.carbohydrates,
        'fat_g': frozen.fat,
        'fiber_g': frozen.fiber,
      });
      expect(nutrition.last.metrics['energy_kcal'], 120);
      expect(nutrition.first.metrics.containsKey('carbohydrate_g'), isFalse);
      expect(nutrition.first.metrics.containsKey('fiber_g'), isFalse);

      final selected = await loadSpecialistJournalSnapshot(
        db,
        _owner,
        SpecialistPeriod(first, first),
        {
          SpecialistScope.activity,
          SpecialistScope.sleep,
          SpecialistScope.progress,
        },
        () => true,
      );
      expect(selected.map((row) => row.scope), [
        SpecialistScope.activity,
        SpecialistScope.sleep,
        SpecialistScope.progress,
      ]);
      expect(selected.map((row) => row.metrics), [
        {'steps': 0},
        {'sleep_minutes': 435},
        {'weight_kg': 80},
      ]);
      expect(
        selected.every((row) => specialistDayKey(row.date) == '2026-03-08'),
        isTrue,
      );
      expect(
        selected.any((row) => row.metrics.containsKey('active_minutes')),
        isFalse,
      );
      // Creating a preview only reads; it never reopens or alters the diary.
      expect((await diary.getForDay(last))!.lifecycleState, 'closed');
      expect((await diary.getForDay(first))!.notes, 'Private diary context');
    },
  );

  test(
    'snapshot refuses a foreign owner, retired visit and unbounded period',
    () async {
      final period = SpecialistPeriod(
        DateTime(2026, 3, 8),
        DateTime(2026, 3, 9),
      );
      await expectLater(
        loadSpecialistJournalSnapshot(db, _other, period, {
          SpecialistScope.nutrition,
        }, () => true),
        throwsA(isA<SpecialistSessionChanged>()),
      );
      await expectLater(
        loadSpecialistJournalSnapshot(db, _owner, period, {
          SpecialistScope.nutrition,
        }, () => false),
        throwsA(isA<SpecialistSessionChanged>()),
      );
      await expectLater(
        loadSpecialistJournalSnapshot(
          db,
          _owner,
          SpecialistPeriod(DateTime(2000), DateTime(2026)),
          SpecialistScope.values.toSet(),
          () => true,
        ),
        throwsFormatException,
      );
      expect(await db.select(db.dailyLogs).get(), isEmpty);
      expect(await db.select(db.meals).get(), isEmpty);
    },
  );
}
