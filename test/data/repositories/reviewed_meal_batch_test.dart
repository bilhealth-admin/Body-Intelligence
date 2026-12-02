import 'dart:io';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = DateTime(2026, 12, 2);
  final otherDay = DateTime(2026, 12, 3);
  const owner = 'reviewed-batch-owner';

  ReviewedMealBatchItem row(int foodId, double quantity, {bool grams = true}) =>
      (
        foodId: foodId,
        quantity: quantity,
        quantityInGrams: grams,
        documentedCount: null,
      );

  Future<int> food(
    AppDatabase db, {
    String name = 'Reviewed food',
    String unit = 'g',
    double calories = 80,
    bool caloriesKnown = true,
  }) => FoodRepository(db).addFood(
    name: name,
    category: 'test',
    calories: calories,
    protein: 2,
    carbs: 10,
    fats: 1,
    servingSize: 100,
    servingUnit: unit,
    caloriesKnown: caloriesKnown,
  );

  Future<ReviewedMealBatchReceipt> checkout(
    MealRepository repository,
    List<ReviewedMealBatchItem> items, {
    String operation = 'review-one',
    DateTime? date,
    String meal = 'lunch',
    bool Function()? isCurrent,
  }) => repository.checkoutReviewedMealBatch(
    operationId: operation,
    date: date ?? day,
    mealType: meal,
    items: items,
    isCurrent: isCurrent ?? () => true,
  );

  Future<ReviewedMealBatchReceipt> undo(
    MealRepository repository, {
    String operation = 'review-one',
    DateTime? date,
    String meal = 'lunch',
  }) => repository.undoReviewedMealBatch(
    operationId: operation,
    date: date ?? day,
    mealType: meal,
    isCurrent: () => true,
  );

  Matcher conflict(CoachMealConflictReason reason) => isA<CoachMealConflict>()
      .having((error) => error.reason, 'reason', reason);

  test(
    'previews and persists separate gram and mL snapshots, including unknown calories',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final repository = MealRepository(db);
      final mass = await food(db);
      final juice = await food(db, name: 'Juice', unit: 'ml', calories: 46);
      final unknown = await food(
        db,
        name: 'Unknown calories',
        calories: 0,
        caloriesKnown: false,
      );
      final items = [
        row(mass, 150),
        row(juice, 200, grams: false),
        row(unknown, 50),
      ];
      final previews = await Future.wait(
        items.map(
          (item) => repository.previewReviewedFoodCalories(
            foodId: item.foodId,
            quantity: item.quantity,
            quantityInGrams: item.quantityInGrams,
          ),
        ),
      );
      expect(previews, [120, 92, null]);
      expect(await repository.watchMealsForDate(day).first, isEmpty);

      final receipt = await checkout(repository, items);
      expect(receipt.items.map((item) => item.quantity), [150, 200, 50]);
      expect(receipt.items.map((item) => item.servingUnitSnapshot), [
        'g',
        'ml',
        'g',
      ]);
      expect(receipt.items.map((item) => item.calories), [120, 92, 0]);
      expect(receipt.itemIds.toSet(), hasLength(3));
      expect(await repository.getMealItems(receipt.mealId), receipt.items);
    },
  );

  test(
    'rolls back a mid-batch failure and retries exactly once across SQLite reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'bil-review-batch-',
      );
      final file = File.fromUri(directory.uri.resolve('diary.sqlite'));
      addTearDown(() async {
        for (final suffix in ['', '-journal', '-wal', '-shm']) {
          final part = File(file.path + suffix);
          if (await part.exists()) await part.delete();
        }
        await directory.delete();
      });
      AppDatabase open(String localOwner) => AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: localOwner,
      );
      final db = open(owner);
      late final List<ReviewedMealBatchItem> items;
      late final List<int> persistedIds;
      try {
        final repository = MealRepository(db);
        final mass = await food(db);
        items = [row(mass, 100), row(300, 150, grams: false)];
        await expectLater(checkout(repository, items), throwsStateError);
        expect(await db.select(db.meals).get(), isEmpty);
        expect(await db.select(db.mealItems).get(), isEmpty);
        expect(await db.select(db.preferences).get(), isEmpty);

        await db
            .into(db.foods)
            .insert(
              FoodsCompanion.insert(
                id: const Value(300),
                name: 'Juice',
                servingSize: const Value(100),
                servingUnit: const Value('ml'),
                calories: 46,
                protein: 0,
                carbs: 11,
                fats: 0,
              ),
            );
        final results = await Future.wait([
          checkout(repository, items),
          checkout(repository, items),
        ]);
        persistedIds = results.first.itemIds;
        expect(results.map((receipt) => receipt.itemIds), [
          persistedIds,
          persistedIds,
        ]);
        expect(results.where((receipt) => receipt.replayed), hasLength(1));
        expect(await db.select(db.mealItems).get(), hasLength(2));
      } finally {
        await db.close();
      }

      final otherOwner = open('different-owner');
      try {
        await expectLater(
          undo(MealRepository(otherOwner)),
          throwsA(conflict(CoachMealConflictReason.invalidJournal)),
        );
      } finally {
        await otherOwner.close();
      }

      final reopened = open(owner);
      try {
        final repository = MealRepository(reopened);
        final replay = await checkout(repository, items);
        expect(replay.replayed, isTrue);
        expect(replay.itemIds, persistedIds);
        await expectLater(
          checkout(repository, [...items, items.first]),
          throwsA(conflict(CoachMealConflictReason.operationMismatch)),
        );
        final undone = await undo(repository);
        expect(undone.undone, isTrue);
        expect(undone.itemIds, persistedIds);
        expect(await repository.watchMealsForDate(day).first, isEmpty);
        final afterUndo = await checkout(repository, items);
        expect((afterUndo.replayed, afterUndo.undone), (true, true));
        expect(await reopened.select(reopened.mealItems).get(), hasLength(2));
      } finally {
        await reopened.close();
      }
    },
  );

  test('stale or misdirected undo leaves all rows alone', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: owner,
    );
    addTearDown(db.close);
    final repository = MealRepository(db);
    final mass = await food(db);
    final existing = await repository.addReviewedFoodAtomically(
      date: day,
      mealType: 'lunch',
      foodId: mass,
      quantity: 80,
      quantityInGrams: true,
    );
    final batch = await checkout(repository, [row(mass, 100), row(mass, 200)]);
    await expectLater(
      undo(repository, date: otherDay),
      throwsA(conflict(CoachMealConflictReason.operationMismatch)),
    );
    await expectLater(
      undo(repository, meal: 'dinner'),
      throwsA(conflict(CoachMealConflictReason.operationMismatch)),
    );
    await repository.updateMealItem(id: batch.itemIds.last, quantity: 225);
    await expectLater(
      undo(repository),
      throwsA(conflict(CoachMealConflictReason.staleItem)),
    );
    final current = await repository.getMealItems(batch.mealId);
    expect(current.map((row) => row.id), [existing.id, ...batch.itemIds]);
    expect(current.map((row) => row.quantity), [80, 100, 225]);
    expect(current.first, existing);
  });

  test(
    'undo preserves later entries and an expired visit cannot write a batch',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final repository = MealRepository(db);
      final mass = await food(db);
      await expectLater(
        checkout(repository, [row(mass, 100)], isCurrent: () => false),
        throwsA(conflict(CoachMealConflictReason.ownerChanged)),
      );
      expect(await db.select(db.meals).get(), isEmpty);
      final batch = await checkout(repository, [
        row(mass, 100),
        row(mass, 200),
      ]);
      final later = await repository.addReviewedFoodAtomically(
        date: day,
        mealType: 'lunch',
        foodId: mass,
        quantity: 60,
        quantityInGrams: true,
      );
      final undone = await undo(repository);
      expect((undone.undone, undone.replayed), (true, false));
      expect(undone.itemIds, batch.itemIds);
      expect(undone.items.every((item) => item.deletedAt != null), isTrue);
      final repeated = await undo(repository);
      expect((repeated.undone, repeated.replayed), (true, true));
      expect(await repository.getMealItems(batch.mealId), [later]);
    },
  );
}
