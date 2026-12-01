import 'dart:convert';

import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/database/unit_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

AppDatabase _database(String owner) {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: owner,
  );
  addTearDown(database.close);
  return database;
}

Future<int> _saveMeal(
  AppDatabase database, {
  required String uuid,
  required String day,
  required String slot,
  required DateTime date,
  required double energy,
  required double protein,
  required double? carbs,
}) async {
  final meal = await database
      .into(database.meals)
      .insert(
        MealsCompanion.insert(
          uuid: Value(uuid),
          dayKey: day,
          type: Value(slot),
          date: date,
          name: const Value('Private meal title'),
        ),
      );
  final food = await database
      .into(database.foods)
      .insert(
        FoodsCompanion.insert(
          name: 'Private food name',
          calories: 0,
          protein: 0,
          carbs: 0,
          fats: 0,
        ),
      );
  await database
      .into(database.mealItems)
      .insert(
        MealItemsCompanion.insert(
          mealId: meal,
          foodId: food,
          calories: Value(energy),
          protein: Value(protein),
          carbs: Value(carbs ?? 0),
          fats: const Value(0),
          nutrientEvidenceMask: Value(
            NutrientEvidenceMask.fromValues(
              calories: energy,
              protein: protein,
              carbohydrates: carbs,
              fat: 0,
            ),
          ),
        ),
      );
  return meal;
}

ProgressHistoryDocument _decode(String csv) =>
    ProgressHistoryCsv.decode(utf8.encode(csv));

void main() {
  test('restores a genuine BIL export as owner-local meal totals', () async {
    const day = '2026-11-27';
    const exportedLunchUuid = '975c089a-d08e-452d-8078-ffdc8637ee4d';
    final sender = _database('portable-export-owner');
    final receiver = _database('portable-restore-owner');
    await _saveMeal(
      sender,
      uuid: exportedLunchUuid,
      day: day,
      slot: 'lunch',
      date: DateTime.utc(2026, 11, 26, 12, 30),
      energy: 200.5,
      protein: 8,
      carbs: null,
    );
    await _saveMeal(
      sender,
      uuid: 'f110a193-5173-4cfa-b992-a8207d3500fd',
      day: day,
      slot: 'breakfast',
      date: DateTime.utc(2026, 11, 27, 7),
      energy: 300,
      protein: 20,
      carbs: 25,
    );
    final existingBreakfast = await _saveMeal(
      receiver,
      uuid: '200d2371-6cd6-4e6d-a74a-602786890f62',
      day: day,
      slot: 'breakfast',
      date: DateTime(2026, 11, 27, 7),
      energy: 150,
      protein: 5,
      carbs: 10,
    );
    final export = await LocalDataLifecycleService(
      sender,
    ).exportPortableMealSummariesCsv();
    expect(export, contains('2026-11-26T12:30:00.000Z'));
    expect(export, isNot(contains('Private')));
    final document = _decode(export);
    expect(document.externalKind, ProgressHistoryKind.mealSummary);
    expect(document.usesDeviceCalendar, isFalse);
    final lunch = document.rows.first.value!;
    expect(lunch.label, 'lunch');
    expect(lunch.mealSummarySource, ProgressHistoryMealSource.bilPortable);
    expect(lunch.dayKey, day);
    expect(lunch.date, DateTime(2026, 11, 27, 12));
    expect(lunch.values, {'energyKcal': 200.5, 'proteinG': 8.0, 'fatG': 0.0});

    final transfer = ProgressHistoryTransfer(receiver, isCurrent: () => true);
    final preview = await transfer.preview(document);
    expect(preview.rows.map((entry) => entry.outcome), [
      ProgressHistoryOutcome.insert,
      ProgressHistoryOutcome.conflict,
    ]);
    expect(await receiver.select(receiver.meals).get(), hasLength(1));
    final result = await transfer.commit(preview);
    expect(result.imported, 1);
    expect(result.conflict, 1);

    final restored = (await receiver.select(receiver.meals).get()).singleWhere(
      (meal) => meal.type == 'lunch',
    );
    expect(restored.uuid, isNot(exportedLunchUuid));
    expect(restored.dayKey, day);
    final items = await receiver.select(receiver.mealItems).get();
    final aggregate = items.singleWhere((item) => item.mealId == restored.id);
    final evidence = MealFoodEvidence.read(
      aggregate,
      ownerKey: LocalDatabaseScope.keyForOwner('portable-restore-owner'),
    );
    expect(evidence.isValid, isTrue);
    expect(evidence.unit!.source, UnitFoodEvidence.portableMealSummarySource);
    expect(evidence.fullValue(FoodNutrient.calories), 200.5);
    expect(evidence.fullValue(FoodNutrient.carbohydrates), isNull);
    expect(evidence.fullValue(FoodNutrient.fat), 0);
    expect(
      (await FoodRepository(receiver).getFoods()).map((food) => food.name),
      ['Private food name'],
    );

    expect(
      (await transfer.preview(document)).rows.first.outcome,
      ProgressHistoryOutcome.duplicate,
    );
    final mfp = _decode(
      'Date,Meal,Calories,Protein (g),Fat (g)\n'
      '$day,Lunch,200.5,8,0\n',
    );
    expect(
      (await transfer.preview(mfp)).rows.single.outcome,
      ProgressHistoryOutcome.duplicate,
    );
    final receipt = (await transfer.pendingUndo())!;
    expect(await transfer.undo(receipt.id), (removed: 1, kept: 0));
    final remaining = await receiver.select(receiver.mealItems).get();
    expect(
      remaining
          .singleWhere((item) => item.mealId == existingBreakfast)
          .deletedAt,
      isNull,
    );
    expect(
      remaining.singleWhere((item) => item.id == aggregate.id).deletedAt,
      isNotNull,
    );
  });

  test(
    'validates the versioned summary rather than importing raw meal rows',
    () {
      const header =
          'summarySchema,mealUuid,dayKey,mealDateUtc,mealType,itemCount,'
          'caloriesKcal,proteinG,carbohydratesG,fatG';
      const uuid = '975c089a-d08e-452d-8078-ffdc8637ee4d';
      const utc = '2026-11-26T12:30:00.000Z';
      final document = _decode(
        '$header\n'
        'bil-meal-summary-v1,$uuid,2026-11-27,$utc,snack,1,,,,\n'
        'bil-meal-summary-v1,$uuid,2026-11-31,$utc,snack,1,1,,,\n'
        'bil-meal-summary-v2,$uuid,2026-11-27,$utc,snack,1,1,,,\n'
        'bil-meal-summary-v1,$uuid,2026-11-27,$utc,other,1,1,,,\n'
        'bil-meal-summary-v1,$uuid,2026-11-27,$utc,snack,0,1,,,\n',
      );
      expect(document.rows.first.value!.values, isEmpty);
      expect(document.rows.skip(1).map((row) => row.issue), [
        ProgressHistoryRowIssue.invalid,
        ProgressHistoryRowIssue.unsupported,
        ProgressHistoryRowIssue.unsupported,
        ProgressHistoryRowIssue.invalid,
      ]);
      expect(() => _decode('$header,foodItem\n'), throwsFormatException);
      expect(
        () => _decode('recordType,mealId,foodId,quantity\nmealItem,1,1,1\n'),
        throwsFormatException,
      );
    },
  );
}
