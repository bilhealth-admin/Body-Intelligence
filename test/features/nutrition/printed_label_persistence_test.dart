import 'dart:io';

import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/printed_label_clear_intents.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/database/stored_printed_label_nutrition.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_nutrition_evidence.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'test-printed-label-owner';
final _day = DateTime(2026, 11, 27);

Future<int> _create(
  AppDatabase db, [
  ConfirmedPrintedLabelNutrition? printed,
]) => FoodRepository(db).addFood(
  name: 'Fixture product',
  category: 'custom',
  calories: 100,
  protein: 2,
  carbs: 0,
  carbsKnown: false,
  fats: 1,
  fiber: 3,
  servingSize: printed?.basisQuantity ?? 100,
  servingUnit: printed?.basisUnit ?? 'g',
  printedLabelNutrition: printed,
);

Future<void> _edit(
  AppDatabase database,
  int id, {
  double servingSize = 100,
  Value<ConfirmedPrintedLabelNutrition?> label = const Value.absent(),
  bool Function()? isCurrent,
}) => FoodRepository(database).updateCustomFood(
  id: id,
  name: 'Fixture product',
  category: 'custom',
  calories: 100,
  protein: 2,
  carbs: 0,
  carbsKnown: false,
  fats: 1,
  fiber: 3,
  servingSize: servingSize,
  servingUnit: 'g',
  printedLabelNutrition: label,
  isCurrent: isCurrent,
);
void main() {
  test(
    'only an explicit label clear creates a matching, compare-acknowledged intent',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: _owner,
      );
      addTearDown(db.close);
      final intents = PrintedLabelClearIntents(db);
      final label = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        netCarbohydratesGrams: 8,
      );
      final original = await _create(db, label);
      await _edit(db, original);
      expect(await intents.pending(), isEmpty);

      final automatic = await _create(db, label);
      await _edit(db, automatic, servingSize: 200);
      expect(await intents.pending(), isEmpty);
      await _edit(db, automatic, servingSize: 200, label: const Value(null));
      expect(await intents.pending(), isEmpty);

      var ownerChecks = 0;
      await expectLater(
        _edit(
          db,
          original,
          label: const Value(null),
          isCurrent: () => ++ownerChecks < 3,
        ),
        throwsStateError,
      );
      final stillLabeled = await (db.select(
        db.foods,
      )..where((row) => row.id.equals(original))).getSingle();
      expect(StoredPrintedLabelNutrition.readFood(stillLabeled), isNotNull);
      expect(await intents.pending(), isEmpty);

      await _edit(db, original, label: const Value(null));
      final first = (await intents.pending()).single;
      expect(first.foodUuid, stillLabeled.uuid);
      expect(first.foodRevision, stillLabeled.revision + 1);

      await _edit(db, original);
      final carried = (await intents.pending()).single;
      expect(carried.token, first.token);
      expect(carried.foodRevision, first.foodRevision + 1);
      await intents.acknowledge(first);
      expect(await intents.pending(), [carried]);

      await _edit(db, original, label: Value(label));
      expect(await intents.pending(), isEmpty);
      await _edit(db, original, label: const Value(null));
      final second = (await intents.pending()).single;
      expect(second.token, isNot(first.token));
      await intents.acknowledge(carried);
      expect(await intents.pending(), [second]);
      await intents.acknowledge(second);
      expect(await intents.pending(), isEmpty);
    },
  );

  test(
    'clear intent survives database re-open only for its owner and is purged on dataset reset',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'bil-printed-clear-intent-',
      );
      final file = File('${directory.path}/clear.sqlite');
      var db = AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: _owner,
      );
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      final label = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        netCarbohydratesGrams: 8,
      );
      final id = await _create(db, label);
      await _edit(db, id, label: const Value(null));
      final saved = (await PrintedLabelClearIntents(db).pending()).single;
      await db.close();

      db = AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: 'different-owner',
      );
      final other = PrintedLabelClearIntents(db);
      expect(await other.pending(), isEmpty);
      await other.acknowledge(saved);
      await db.close();

      db = AppDatabase.forTesting(NativeDatabase(file), localOwnerId: _owner);
      expect(await PrintedLabelClearIntents(db).pending(), [saved]);
      await LocalDataLifecycleService(db).clearAll();
      expect(await PrintedLabelClearIntents(db).pending(), isEmpty);
      final raw = await db
          .customSelect(
            'SELECT count(*) AS count FROM bil_local_printed_label_clears_v1',
          )
          .getSingle();
      expect(raw.read<int>('count'), 0);
    },
  );

  test(
    'known printed net is frozen across quantity edit, copy and close',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: _owner,
      );
      addTearDown(db.close);
      final printed = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        netCarbohydratesGrams: 8,
        preparationState: 'cooked',
      );
      final id = await _create(db, printed);
      final meals = MealRepository(db);
      final days = DailyLogRepository(db);
      await days.startDay(_day);
      final added = await meals.addReviewedFoodAtomically(
        date: _day,
        mealType: 'lunch',
        foodId: id,
        quantity: 50,
        quantityInGrams: true,
      );
      expect(MealFoodEvidence.read(added).directNetCarbohydrates, 4);
      expect(
        MealFoodEvidence.read(added).value(TrackedNutrient.carbohydrates),
        isNull,
      );
      expect(added.foodEvidenceJson, isNot(contains('printed-label')));
      expect(
        StoredPrintedLabelNutrition.readMeal(added)?.preparationState,
        'cooked',
      );

      await meals.updateMealItem(id: added.id, quantity: 25);
      final updated = await db.select(db.mealItems).getSingle();
      expect(DailyLogNutritionEvidence.forItems([updated]).netCarbs, 2);
      await FoodRepository(db).updateCustomFood(
        id: id,
        name: 'Edited product',
        category: 'custom',
        calories: 100,
        protein: 2,
        carbs: 0,
        carbsKnown: false,
        fats: 1,
        servingSize: 100,
        servingUnit: 'g',
        printedLabelNutrition: const Value(null),
      );
      expect(
        StoredPrintedLabelNutrition.readFood(
          await db.select(db.foods).getSingle(),
        ),
        isNull,
      );
      final historical = (await meals.watchMealsForDate(_day).first).single;
      final nextDay = DateTime(2026, 11, 28);
      await meals.copyHistoricalMealToDates(
        source: historical,
        dates: [nextDay],
        destinationMealType: 'dinner',
        appendToExisting: false,
      );
      final copied =
          (await meals.watchMealsForDate(nextDay).first).single.items.single;
      expect(
        copied.printedLabelNutritionJson,
        updated.printedLabelNutritionJson,
      );
      expect(MealFoodEvidence.read(copied).directNetCarbohydrates, 2);

      await days.closeDay(_day);
      final closed = await days.getForDay(_day);
      expect(closed!.finalPrintedLabelNetJson, isNotNull);
      expect(closed.finalVisionNutrientEvidenceJson, isNull);
      final ledger = await days.readLedger(_day);
      expect(ledger.netCarbohydrates, 2);
      expect(ledger.carbohydrates, isNull);
      await days.reopenDay(_day);
      expect((await days.getForDay(_day))!.finalPrintedLabelNetJson, isNull);
      await meals.updateMealItem(id: added.id, quantity: 100);
      await days.closeDay(_day);
      expect((await days.readLedger(_day)).netCarbohydrates, 8);
    },
  );

  test(
    'printed volume zero stays known without inventing carbohydrate totals',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: _owner,
      );
      addTearDown(db.close);
      final printed = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Milliliters,
        netCarbohydratesGrams: 0,
      );
      final id = await _create(db, printed);
      final item = await MealRepository(db).addReviewedFoodAtomically(
        date: _day,
        mealType: 'lunch',
        foodId: id,
        quantity: 200,
        quantityInGrams: false,
      );
      final ledger = DailyLogNutritionEvidence.forItems([item]);
      expect(ledger.netCarbs, 0);
      expect(ledger.total(TrackedNutrient.carbohydrates), isNull);
      expect(StoredPrintedLabelNutrition.readMeal(item)?.basisUnit, 'ml');
    },
  );

  test(
    'schema 23 rows upgrade to nullable fields without changing saved evidence',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'bil-printed-v24-',
      );
      final file = File('${directory.path}/ledger.sqlite');
      var db = AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: _owner,
      );
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      final id = await _create(db);
      await DailyLogRepository(db).startDay(_day);
      final item = await MealRepository(db).addReviewedFoodAtomically(
        date: _day,
        mealType: 'lunch',
        foodId: id,
        quantity: 100,
        quantityInGrams: true,
      );
      final food = await db.select(db.foods).getSingle();
      final day = await db.select(db.dailyLogs).getSingle();
      await db.customStatement(
        'ALTER TABLE foods DROP COLUMN printed_label_nutrition_json',
      );
      await db.customStatement(
        'ALTER TABLE meal_items DROP COLUMN printed_label_nutrition_json',
      );
      await db.customStatement(
        'ALTER TABLE daily_logs DROP COLUMN final_printed_label_net_json',
      );
      await db.customStatement('PRAGMA user_version=23');
      await db.close();

      db = AppDatabase.forTesting(NativeDatabase(file), localOwnerId: _owner);
      expect(await db.select(db.foods).getSingle(), food);
      expect(await db.select(db.mealItems).getSingle(), item);
      expect(await db.select(db.dailyLogs).getSingle(), day);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    },
  );
}
