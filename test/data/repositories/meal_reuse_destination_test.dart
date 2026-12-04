import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/meal_builder.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';

void main() {
  late AppDatabase db;
  late MealRepository meals;
  late int foodId;
  final day = DateTime(2026, 10, 11);
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    meals = MealRepository(db);
    foodId = await FoodRepository(db).addFood(
      name: 'Food',
      category: 'food',
      calories: 100,
      protein: 10,
      carbs: 10,
      fats: 2,
      fiber: 3,
      servingSize: 100,
      servingUnit: 'g',
    );
  });
  tearDown(() => db.close());
  MealBuilderDraft draft() => MealBuilderDraft(
    name: 'Lunch',
    mealType: 'lunch',
    items: [
      MealBuilderItemDraft(foodId: foodId, quantityGrams: 100, position: 1),
    ],
  );
  final firstCopyDate = DateTime(2026, 10, 13);
  final secondCopyDate = DateTime(2026, 10, 16);

  Future<MealWithItems> sourceMeal() async {
    await meals.createMealFromDraft(draft: draft(), date: day);
    return (await meals.watchMealsForDate(day).first).single;
  }

  Future<HistoricalMealCopyReceipt> copyDates(
    MealWithItems source, {
    bool append = false,
  }) => meals.copyHistoricalMealToDates(
    source: source,
    dates: [secondCopyDate, firstCopyDate, firstCopyDate],
    destinationMealType: 'lunch',
    appendToExisting: append,
  );

  test(
    'copy yesterday’s catalog breakfast unchanged across SQLite reopen',
    () async {
      final scratch = await Directory.systemTemp.createTemp(
        'bil-breakfast-copy-',
      );
      final file = File(
        [scratch.path, 'diary.sqlite'].join(Platform.pathSeparator),
      );
      addTearDown(() async {
        for (final suffix in ['', '-journal', '-wal', '-shm']) {
          final part = File(file.path + suffix);
          if (await part.exists()) await part.delete();
        }
        await scratch.delete();
      });
      final sourceDay = DateTime(2026, 11, 28);
      final destination = DateTime(2026, 11, 29);
      const owner = 'row91-local-proof';
      late MealWithItems source;
      final original = AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: owner,
      );
      final catalog = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      try {
        final foods = FoodRepository(original);
        final eggs = await foods.materializeUnifiedFood(
          (await catalog.findById('usda:171287'))!,
        );
        final banana = await foods.materializeUnifiedFood(
          (await catalog.findById('usda:173944'))!,
        );
        final repository = MealRepository(original);
        await repository.addReviewedMealItemsAtomically(
          date: sourceDay,
          mealType: 'breakfast',
          items: [
            (foodId: eggs.id, quantity: 100.0),
            (foodId: banana.id, quantity: 125.0),
          ],
        );
        source = (await repository.watchMealsForDate(sourceDay).first).single;
        expect(source.items.map((item) => item.servingUnitSnapshot), [
          'g',
          'g',
        ]);
        expect(source.items.map((item) => item.calories), [143, 111.25]);
        expect(await repository.watchMealsForDate(destination).first, isEmpty);
        final receipt = await repository.copyHistoricalMealToDates(
          source: source,
          dates: [destination],
          destinationMealType: 'breakfast',
          appendToExisting: false,
        );
        expect(receipt.dates, [destination]);
      } finally {
        catalog.close();
        await original.close();
      }

      final reopened = AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: owner,
      );
      try {
        final repository = MealRepository(reopened);
        final sourceReadback =
            (await repository.watchMealsForDate(sourceDay).first).single;
        final copy =
            (await repository.watchMealsForDate(destination).first).single;
        expect(sourceReadback.meal, source.meal);
        expect(sourceReadback.items, source.items);
        expect(copy.meal.type, 'breakfast');
        expect(copy.meal.dayKey, '2026-11-29');
        expect(copy.items, hasLength(2));
        expect(copy.items.map((item) => item.quantity), [100, 125]);
        for (final (index, copied) in copy.items.indexed) {
          final saved = source.items[index];
          expect(copied.id, isNot(saved.id));
          expect(copied.uuid, isNot(saved.uuid));
          expect(copied.mealId, copy.meal.id);
          // A new diary item starts its own local sync lifecycle.
          expect(copied.syncStatus, 'local');
          expect(
            copied.copyWith(
              id: saved.id,
              uuid: saved.uuid,
              mealId: saved.mealId,
              createdAt: saved.createdAt,
              updatedAt: saved.updatedAt,
              syncStatus: saved.syncStatus,
            ),
            saved,
            reason:
                'The copy preserves serving evidence and every nutrition snapshot field.',
          );
        }
      } finally {
        await reopened.close();
      }
    },
  );

  test(
    'selected meal dates preserve evidence and undo only copied items',
    () async {
      final source = await sourceMeal();
      await meals.createMealFromDraft(draft: draft(), date: secondCopyDate);
      final preexisting = (await meals.watchMealsForDate(secondCopyDate).first)
          .single
          .items
          .single;
      final receipt = await copyDates(source, append: true);
      expect(receipt.dates, [firstCopyDate, secondCopyDate]);
      final copied = (await db.select(db.mealItems).get())
          .where(
            (item) =>
                !{source.items.single.id, preexisting.id}.contains(item.id),
          )
          .toList();
      expect(copied, hasLength(2));
      for (final item in copied) {
        expect(item.quantity, source.items.single.quantity);
        expect(
          item.servingUnitSnapshot,
          source.items.single.servingUnitSnapshot,
        );
        expect(item.foodEvidenceJson, source.items.single.foodEvidenceJson);
        expect(
          item.nutrientEvidenceMask,
          source.items.single.nutrientEvidenceMask,
        );
        expect(item.protein, source.items.single.protein);
      }
      await expectLater(
        MealRepository(db).undoHistoricalMealCopy(receipt),
        throwsA(
          isA<CoachMealConflict>().having(
            (error) => error.reason,
            'reason',
            CoachMealConflictReason.ownerChanged,
          ),
        ),
      );
      await Future.wait([
        meals.undoHistoricalMealCopy(receipt),
        meals.undoHistoricalMealCopy(receipt),
      ]);
      await meals.undoHistoricalMealCopy(receipt);
      expect(
        await meals.getMealItem(source.items.single.id),
        source.items.single,
      );
      expect(await meals.getMealItem(preexisting.id), preexisting);
      for (final item in copied) {
        final deleted = await meals.getMealItem(item.id);
        expect(deleted.deletedAt, isNotNull);
        expect(deleted.revision, item.revision + 1);
      }
    },
  );

  test('a later occupied or closed date rolls back the whole copy', () async {
    final source = await sourceMeal();
    await meals.createMealFromDraft(draft: draft(), date: secondCopyDate);
    final beforeMeals = await db.select(db.meals).get();
    final beforeItems = await db.select(db.mealItems).get();
    await expectLater(copyDates(source), throwsStateError);
    final diary = DailyLogRepository(db);
    await diary.startDay(secondCopyDate);
    await diary.closeDay(secondCopyDate);
    await expectLater(
      copyDates(source, append: true),
      throwsA(
        isA<CoachMealConflict>().having(
          (error) => error.reason,
          'reason',
          CoachMealConflictReason.closedDay,
        ),
      ),
    );
    expect(await db.select(db.meals).get(), beforeMeals);
    expect(await db.select(db.mealItems).get(), beforeItems);
  });

  test(
    'a stale source or edited copied row cannot change any other day',
    () async {
      final source = await sourceMeal();
      await meals.updateMealItem(id: source.items.single.id, quantity: 80);
      await expectLater(
        copyDates(source),
        throwsA(
          isA<CoachMealConflict>().having(
            (error) => error.reason,
            'reason',
            CoachMealConflictReason.staleItem,
          ),
        ),
      );
      expect(await db.select(db.mealItems).get(), hasLength(1));

      final reviewed = (await meals.watchMealsForDate(day).first).single;
      final receipt = await copyDates(reviewed);
      final diary = DailyLogRepository(db);
      await diary.startDay(secondCopyDate);
      await diary.closeDay(secondCopyDate);
      final beforeClosedUndo = await db.select(db.mealItems).get();
      await expectLater(
        meals.undoHistoricalMealCopy(receipt),
        throwsA(
          isA<CoachMealConflict>().having(
            (error) => error.reason,
            'reason',
            CoachMealConflictReason.closedDay,
          ),
        ),
      );
      expect(await db.select(db.mealItems).get(), beforeClosedUndo);
      await diary.reopenDay(secondCopyDate);
      final item = (await meals.watchMealsForDate(secondCopyDate).first)
          .single
          .items
          .single;
      await meals.updateMealItem(id: item.id, quantity: 60);
      final beforeUndo = await db.select(db.mealItems).get();
      await expectLater(
        meals.undoHistoricalMealCopy(receipt),
        throwsA(
          isA<CoachMealConflict>().having(
            (error) => error.reason,
            'reason',
            CoachMealConflictReason.staleItem,
          ),
        ),
      );
      expect(await db.select(db.mealItems).get(), beforeUndo);
    },
  );
  test(
    'existing food cannot be overwritten; explicit append preserves it',
    () async {
      await meals.createMealFromDraft(draft: draft(), date: day);
      await expectLater(
        meals.createMealFromDraft(draft: draft(), date: day),
        throwsStateError,
      );
      expect(await db.select(db.mealItems).get(), hasLength(1));
      await meals.createMealFromDraft(
        draft: draft(),
        date: day,
        appendToExisting: true,
      );
      expect(await db.select(db.mealItems).get(), hasLength(2));
    },
  );
  test(
    'copy uses the selected date and destination without changing source',
    () async {
      await meals.createMealFromDraft(draft: draft(), date: day);
      final source = (await meals.watchAll().first).single;
      final template = meals.createTemplateFromHistoricalMeal(
        meal: source,
        templateId: 'test-copy',
        templateName: 'copy',
      );
      await meals.instantiateTemplate(
        template: template,
        date: DateTime(2026, 10, 12),
        destinationMealType: 'dinner',
      );
      final all = await meals.watchAll().first;
      expect(all, hasLength(2));
      expect(
        all
            .singleWhere((row) => row.meal.type == 'dinner')
            .items
            .single
            .calories,
        100,
      );
      expect(
        all.singleWhere((row) => row.meal.type == 'lunch').items,
        hasLength(1),
      );
    },
  );
  test(
    'fractional recipe serving scales all evidenced nutrients consistently',
    () async {
      await meals.addCalculatedRecipeServingAtomically(
        date: day,
        mealType: 'lunch',
        foodUuid: 'fractional-recipe',
        recipeName: 'Recipe',
        source: 'user-reviewed-calculation',
        calories: 200,
        protein: 20,
        carbohydrates: 25,
        fat: 4,
        fiber: 6,
        sodium: 100,
        servings: 1.5,
      );
      final item = await db.select(db.mealItems).getSingle();
      expect(item.calories, 300);
      expect(item.protein, 30);
      expect(item.fiber, 9);
      expect(item.sodium, 150);
    },
  );
}
