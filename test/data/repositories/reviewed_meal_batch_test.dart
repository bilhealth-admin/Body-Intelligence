import 'dart:io';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/diary_day_evidence_store.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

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

  ReviewedMealBatchDayTarget target(DateTime date) => (
    date: date,
    dayEvidence: DiaryDayEvidence.capture(
      const DiaryDayPolicy.calendar().resolve(
        occurredAt: DateTime.utc(2026, 12, 10, 14, 25),
        selectedDate: date,
      ),
    ),
  );

  test(
    'multi-day review saves only these portions and replays the same dates',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final repository = MealRepository(db);
      final rice = await food(db, name: 'Rice');
      final smoothie = await food(db, name: 'Smoothie', unit: 'ml');
      final earlier = await repository.addReviewedFoodAtomically(
        date: day,
        mealType: 'lunch',
        foodId: rice,
        quantity: 40,
        quantityInGrams: true,
      );
      final laterDay = DateTime(2026, 12, 6);
      final reviewed = [row(rice, 125), row(smoothie, 200, grams: false)];
      Future<Map<String, ReviewedMealBatchReceipt>> save(
        List<ReviewedMealBatchDayTarget> targets, {
        String mealType = 'lunch',
        List<ReviewedMealBatchItem>? replacement,
      }) => repository.checkoutReviewedMealBatchForDays(
        operationId: 'review-multiple-local-days',
        mealType: mealType,
        items: replacement ?? reviewed,
        targets: targets,
        isCurrent: () => true,
      );

      final results = await Future.wait([
        save([target(laterDay), target(day)]),
        save([target(day), target(laterDay)]),
      ]);
      final first = results.singleWhere(
        (result) => result.values.every((receipt) => !receipt.replayed),
      );
      final replay = results.singleWhere(
        (result) => result.values.every((receipt) => receipt.replayed),
      );
      expect(first.keys, ['2026-12-02', '2026-12-06']);
      expect(replay.keys, first.keys);
      for (final dayKey in first.keys) {
        expect(replay[dayKey]!.operationId, first[dayKey]!.operationId);
        expect(replay[dayKey]!.itemIds, first[dayKey]!.itemIds);
      }
      expect(
        first.values.map((receipt) => receipt.operationId).toSet(),
        hasLength(2),
      );
      expect(first.values.first.mealId, earlier.mealId);
      final evidenceStore = DiaryDayEvidenceStore(db);
      for (final MapEntry(key: dayKey, value: receipt) in first.entries) {
        expect(receipt.items.map((item) => item.quantity), [125, 200]);
        expect(receipt.items.map((item) => item.servingUnitSnapshot), [
          'g',
          'ml',
        ]);
        for (final item in receipt.items) {
          final evidence = await evidenceStore.read(
            DiaryDayEvidenceKind.food,
            item.uuid,
          );
          expect(evidence?.dayKey, dayKey);
          expect(evidence?.source, DiaryDaySource.explicitSelection);
          expect(evidence?.eventInstant, DateTime.utc(2026, 12, 10, 14, 25));
        }
      }
      expect(await repository.getMealItem(earlier.id), earlier);
      expect(await repository.watchMealsForDate(otherDay).first, isEmpty);
      expect(await db.select(db.mealItems).get(), hasLength(5));

      final sameTargets = [target(day), target(laterDay)];
      final mismatch = throwsA(
        conflict(CoachMealConflictReason.operationMismatch),
      );
      await expectLater(save([...sameTargets, target(otherDay)]), mismatch);
      await expectLater(save(sameTargets, mealType: 'dinner'), mismatch);
      await expectLater(
        save(sameTargets, replacement: [row(rice, 100)]),
        mismatch,
      );
      expect(await db.select(db.mealItems).get(), hasLength(5));
    },
  );

  test(
    'multi-day review rejects duplicate dates and mismatched evidence',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final rice = await food(db);
      Future<Map<String, ReviewedMealBatchReceipt>> save(
        List<ReviewedMealBatchDayTarget> targets,
      ) => MealRepository(db).checkoutReviewedMealBatchForDays(
        operationId: 'invalid-destinations',
        mealType: 'lunch',
        items: [row(rice, 125)],
        targets: targets,
        isCurrent: () => true,
      );
      await expectLater(save([]), throwsArgumentError);
      await expectLater(
        save(
          List.generate(8, (index) => target(DateTime(2026, 12, 1 + index))),
        ),
        throwsArgumentError,
      );
      await expectLater(
        save([target(day), target(DateTime(2026, 12, 2, 21))]),
        throwsArgumentError,
      );
      await expectLater(
        save([(date: otherDay, dayEvidence: target(day).dayEvidence)]),
        throwsA(conflict(CoachMealConflictReason.invalidEvidence)),
      );
      expect(await db.select(db.meals).get(), isEmpty);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(await db.select(db.preferences).get(), isEmpty);
    },
  );

  test(
    'a later closed day rolls back prior writes and permits a clean retry',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final diary = DailyLogRepository(db);
      await diary.startDay(otherDay);
      await diary.closeDay(otherDay);
      final rice = await food(db);
      Future<Map<String, ReviewedMealBatchReceipt>> save() =>
          MealRepository(db).checkoutReviewedMealBatchForDays(
            operationId: 'multi-day-rollback',
            mealType: 'lunch',
            items: [row(rice, 125)],
            targets: [target(day), target(otherDay)],
            isCurrent: () => true,
          );
      final before = await db.select(db.preferences).get();
      await expectLater(
        save(),
        throwsA(conflict(CoachMealConflictReason.closedDay)),
      );
      expect(await db.select(db.meals).get(), isEmpty);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(await db.select(db.preferences).get(), before);
      await diary.reopenDay(otherDay);
      final receipts = await save();
      expect(receipts.values.every((receipt) => !receipt.replayed), isTrue);
      expect(await db.select(db.mealItems).get(), hasLength(2));
    },
  );

  test(
    'an owner visit expiring after a staged insert rolls back all days',
    () async {
      late sqlite.Database native;
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(setup: (connection) => native = connection),
        localOwnerId: owner,
      );
      addTearDown(db.close);
      final rice = await food(db);
      var sawStagedRow = false;
      bool isCurrent() {
        sawStagedRow |= native.select('SELECT id FROM meal_items').isNotEmpty;
        return !sawStagedRow;
      }

      final save = MealRepository(db).checkoutReviewedMealBatchForDays(
        operationId: 'multi-day-stale-owner',
        mealType: 'lunch',
        items: [row(rice, 125)],
        targets: [target(day), target(otherDay)],
        isCurrent: isCurrent,
      );
      await expectLater(
        save,
        throwsA(
          isA<CoachMealConflict>()
              .having(
                (error) => error.reason,
                'reason',
                CoachMealConflictReason.ownerChanged,
              )
              .having((error) => error.committed, 'committed', isFalse),
        ),
      );
      expect(sawStagedRow, isTrue);
      expect(await db.select(db.meals).get(), isEmpty);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(await db.select(db.preferences).get(), isEmpty);
    },
  );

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
