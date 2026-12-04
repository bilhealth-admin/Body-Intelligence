import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/final_vision_nutrition.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/database/stored_printed_label_nutrition.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = 'test-qualified-carbohydrate-owner';
  final ownerKey = LocalDatabaseScope.keyForOwner(owner);
  final day = DateTime(2026, 11, 27);
  late AppDatabase db;
  late FoodRepository foods;
  late MealRepository meals;
  late DailyLogRepository days;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory(), localOwnerId: owner);
    foods = FoodRepository(db);
    meals = MealRepository(db);
    days = DailyLogRepository(db);
  });
  tearDown(() => db.close());

  Future<int> addFood(
    String name,
    ConfirmedPrintedLabelNutrition label, {
    double? fiber,
  }) {
    final total = label.normalizedTotalCarbohydratesGrams(fiberGrams: fiber);
    return foods.addFood(
      name: name,
      category: 'custom',
      calories: 120,
      protein: 2,
      carbs: total ?? 0,
      carbsKnown: total != null,
      fats: 1,
      fiber: fiber,
      servingSize: label.basisQuantity,
      servingUnit: label.basisUnit,
      printedLabelNutrition: label,
    );
  }

  Future<MealItem> addMeal(
    int foodId, {
    double quantity = 50,
    bool grams = true,
  }) => meals.addReviewedFoodAtomically(
    date: day,
    mealType: 'lunch',
    foodId: foodId,
    quantity: quantity,
    quantityInGrams: grams,
  );

  MealFoodEvidence evidence(MealItem item) =>
      MealFoodEvidence.read(item, ownerKey: ownerKey);

  test(
    'qualified bases produce the same fiber-exclusive amount without guessing net',
    () async {
      final labelIncludingFiber = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        carbohydrateBasis: PrintedCarbohydrateBasis.includesFiber,
        declaredCarbohydratesGrams: 24,
        polyolsGrams: 5,
        marketDeclaration: 'Reviewed inclusive panel',
      );
      final labelExcludingFiber = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
        declaredCarbohydratesGrams: 20,
        polyolsGrams: 5,
        marketDeclaration: 'Reviewed exclusive panel',
      );
      await days.startDay(day);
      final rows = [
        evidence(
          await addMeal(
            await addFood('Inclusive fixture', labelIncludingFiber, fiber: 4),
          ),
        ),
        evidence(
          await addMeal(
            await addFood('Exclusive fixture', labelExcludingFiber, fiber: 4),
          ),
        ),
      ];
      for (final row in rows) {
        expect(row.hasPrintedCarbohydrateDeclaration, isTrue);
        expect(row.value(TrackedNutrient.carbohydrates), 12);
        expect(row.value(TrackedNutrient.fiber), 2);
        expect(row.carbohydratesExcludingFiber, 10);
        expect(row.printedPolyolsGrams, 2.5);
        expect(row.printedNetCarbohydrates, isNull);
        expect(row.netCarbohydrateObservation(), isNull);
      }
      expect(FinalVisionNutrition.netForRows(rows), isNull);
      final ledger = await days.readLedger(day);
      expect(ledger.carbohydrates, 24);
      expect(ledger.netCarbohydrates, isNull);

      await days.closeDay(day);
      final closed = (await days.getForDay(day))!;
      expect(closed.finalPrintedLabelNetJson, contains('"netGrams":null'));
      expect((await days.readLedger(day)).netCarbohydrates, isNull);
      final files = await LocalDataLifecycleService(
        db,
      ).exportCsvFiles(from: day, to: day);
      final snapshot = files['BIL-meal-nutrition.csv']!
          .split('\r\n')
          .singleWhere((row) => row.startsWith('"closedDayNutrition",'));
      expect(snapshot, endsWith('"","closedDaySnapshot"'));
    },
  );

  test(
    'a printed v2 net stays distinct from volume-basis fiber-exclusive and polyols',
    () async {
      final label = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Milliliters,
        carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
        declaredCarbohydratesGrams: 8,
        netCarbohydratesGrams: 0,
        polyolsGrams: 4,
      );
      await days.startDay(day);
      final item = await addMeal(
        await addFood('Volume fixture', label),
        quantity: 75,
        grams: false,
      );
      final row = evidence(item);
      expect(row.value(TrackedNutrient.carbohydrates), isNull);
      expect(row.carbohydratesExcludingFiber, 6);
      expect(row.printedPolyolsGrams, 3);
      expect(row.netCarbohydrateObservation(), (
        grams: 0,
        source: MealNetCarbohydrateSource.printedNet,
      ));
      expect((await days.readLedger(day)).netCarbohydrates, 0);

      final wrongOwner = MealFoodEvidence.read(
        item,
        ownerKey: LocalDatabaseScope.keyForOwner('different'),
      );
      expect(wrongOwner.confirmedPrintedLabel, isNull);
      expect(wrongOwner.carbohydratesExcludingFiber, isNull);
      expect(wrongOwner.netCarbohydrates, isNull);
    },
  );

  test(
    'market-only, mismatched and corrupt qualifications fail closed',
    () async {
      final label = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        declaredCarbohydratesGrams: 20,
        marketDeclaration: 'User supplied market without a basis',
      );
      await days.startDay(day);
      final item = await addMeal(
        await addFood('Unqualified fixture', label, fiber: 4),
      );
      expect(evidence(item).hasPrintedCarbohydrateDeclaration, isTrue);
      expect(evidence(item).carbohydratesExcludingFiber, isNull);
      expect(evidence(item).netCarbohydrates, isNull);

      final contrasting = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        carbohydrateBasis: PrintedCarbohydrateBasis.includesFiber,
        declaredCarbohydratesGrams: 20,
      );
      final knownItem = await addMeal(
        await addFood('Known total fixture', contrasting, fiber: 4),
      );
      Future<void> replaceLabel(String source) =>
          (db.update(
            db.mealItems,
          )..where((row) => row.id.equals(knownItem.id))).write(
            MealItemsCompanion(printedLabelNutritionJson: Value(source)),
          );

      final inconsistent = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
        declaredCarbohydratesGrams: 20,
      );
      for (final replacement in [
        inconsistent.encodeForStorage(),
        '{bad json',
      ]) {
        await replaceLabel(replacement);
        final corrupted = (await (db.select(
          db.mealItems,
        )..where((row) => row.id.equals(knownItem.id))).getSingle());
        final row = evidence(corrupted);
        expect(row.value(TrackedNutrient.carbohydrates), 10);
        expect(row.confirmedPrintedLabel, isNull);
        expect(row.netCarbohydrates, isNull);
        expect(row.usesPrintedLabelNetSnapshot, isTrue);
        expect(FinalVisionNutrition.netForRows([row]), isNull);
      }
    },
  );

  test(
    'closed qualified net survives later malformed rows until the day reopens',
    () async {
      final label = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        carbohydrateBasis: PrintedCarbohydrateBasis.includesFiber,
        declaredCarbohydratesGrams: 20,
        netCarbohydratesGrams: 8,
      );
      await days.startDay(day);
      final item = await addMeal(
        await addFood('Freeze fixture', label, fiber: 4),
      );
      expect((await days.readLedger(day)).netCarbohydrates, 4);
      final exporter = LocalDataLifecycleService(db);
      Future<List<String>> exportRows() async {
        final files = await exporter.exportCsvFiles(from: day, to: day);
        return files['BIL-meal-nutrition.csv']!.split('\r\n');
      }

      final openRows = await exportRows();
      await days.closeDay(day);
      final closed = (await days.getForDay(day))!;
      expect(StoredPrintedLabelNutrition.readClosedDayNet(closed, ownerKey), 4);
      final closedRows = await exportRows();
      expect(closedRows.take(openRows.length), openRows);
      await (db.update(
        db.mealItems,
      )..where((row) => row.id.equals(item.id))).write(
        const MealItemsCompanion(printedLabelNutritionJson: Value('corrupt')),
      );
      expect((await days.readLedger(day)).netCarbohydrates, 4);

      final rows = await exportRows();
      expect(
        rows.last,
        allOf(
          startsWith('"closedDayNutrition","2026-11-27",'),
          endsWith('"4.0","closedDaySnapshot"'),
        ),
      );
      expect(
        rows.singleWhere((row) => row.startsWith('"mealItem",')),
        endsWith('"","","","",""'),
      );

      await (db.update(
        db.dailyLogs,
      )..where((row) => row.id.equals(closed.id))).write(
        const DailyLogsCompanion(finalPrintedLabelNetJson: Value(null)),
      );
      expect((await days.readLedger(day)).netCarbohydrates, isNull);
      await days.reopenDay(day);
      expect((await days.readLedger(day)).netCarbohydrates, isNull);
      final reopenedExport = await exporter.exportCsvFiles(from: day, to: day);
      expect(
        reopenedExport['BIL-meal-nutrition.csv'],
        isNot(contains('"closedDayNutrition",')),
      );
    },
  );

  test(
    'a v1 preparation-only label retains normalized legacy calculation',
    () async {
      final foodId = await foods.addFood(
        name: 'Original preparation-only label',
        category: 'custom',
        calories: 120,
        protein: 2,
        carbs: 20,
        fats: 1,
        fiber: 4,
        servingSize: 100,
        servingUnit: 'g',
        printedLabelNutrition: ConfirmedPrintedLabelNutrition(
          printedBasis: ProductLabelBasis.per100Grams,
          preparationState: 'cooked',
        ),
      );
      await days.startDay(day);
      final row = evidence(await addMeal(foodId));
      expect(row.usesPrintedLabelNetSnapshot, isFalse);
      expect(row.netCarbohydrateObservation(allowLegacyDerivation: false), (
        grams: 8,
        source: MealNetCarbohydrateSource.derivedFromTotalAndFiber,
      ));
      expect((await days.readLedger(day)).netCarbohydrates, 8);
      await days.closeDay(day);
      expect((await days.getForDay(day))!.finalPrintedLabelNetJson, isNull);
      expect((await days.readLedger(day)).netCarbohydrates, 8);
    },
  );
}
