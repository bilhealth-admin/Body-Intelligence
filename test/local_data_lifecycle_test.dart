import 'dart:convert';

import 'package:body_intelligence_log/app/analytics/bil_local_launch_qa_store.dart';
import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/repositories/challenge_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/user_profile_repository.dart';
import 'package:body_intelligence_log/features/analytics/nutrition_analytics_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_nutrition_evidence.dart';
import 'package:body_intelligence_log/features/intelligence_center/app_commands/coach_meal_read_parser.dart';
import 'package:body_intelligence_log/features/intelligence_center/app_commands/coach_message_nutrition_reader.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;

  setUp(() => database = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<void> addMeasurement() => database
      .into(database.bodyMeasurementEntries)
      .insert(
        BodyMeasurementEntriesCompanion.insert(
          dayKey: '2026-11-27',
          waistCm: const Value(82.5),
        ),
      );

  test(
    'export includes every durable local collection and schema metadata',
    () async {
      await UserProfileRepository(database).save(
        gender: 'female',
        age: 32,
        height: 165,
        currentWeight: 70,
        targetWeight: 65,
        activityLevel: 'light',
        exercises: true,
      );
      await FoodRepository(database).addFood(
        name: 'Export food',
        category: 'custom',
        calories: 100,
        protein: 5,
        carbs: 15,
        fats: 2,
        servingSize: 1,
        servingUnit: 'serving',
      );
      await ChallengeRepository(
        database,
      ).start(type: 'water', title: 'Export challenge', targetDays: 7);
      await addMeasurement();

      final json =
          jsonDecode(
                await LocalDataLifecycleService(
                  database,
                ).exportJson(displayUnits: 'imperial'),
              )
              as Map<String, dynamic>;
      expect(json['format'], 'BIL local export v3');
      expect(json['schemaVersion'], database.schemaVersion);
      expect(json['selectedDisplayUnits'], 'imperial');
      expect(json['profile'], isNotNull);
      final measurement = (json['bodyMeasurements'] as List).single as Map;
      expect(measurement['dayKey'], '2026-11-27');
      expect(measurement['waistCm'], 82.5);
      for (final key in const [
        'goals',
        'planSettings',
        'weights',
        'dailyLogs',
        'foods',
        'favorites',
        'recentFoods',
        'meals',
        'mealItems',
        'waterEntries',
        'lifeContext',
        'decisionMemory',
        'decisionOutcomeTransitions',
        'personalExperiments',
        'challenges',
        'preferences',
      ]) {
        expect(json, contains(key));
      }
    },
  );

  test('CSV export exposes the three promised evidence datasets', () async {
    final files = await LocalDataLifecycleService(database).exportCsvFiles();
    expect(files.keys, {
      'BIL-progress.csv',
      'BIL-meal-nutrition.csv',
      'BIL-exercise.csv',
    });
    for (final entry in files.entries) {
      expect(entry.value, isNotEmpty, reason: entry.key);
      expect(entry.value, contains('recordType'), reason: entry.key);
    }
  });

  test('the personal export excludes the separate local QA trace', () async {
    final preferences = PreferencesRepository(database);
    final qaStore = BilLocalLaunchQaStore(preferences);
    expect(await qaStore.read(), isNull);
    await qaStore.replace(const [], isCurrent: () => true);
    await preferences.set('fixture.display.preference', 'fixture-value');

    final export =
        jsonDecode(
              await LocalDataLifecycleService(
                database,
              ).exportJson(displayUnits: 'metric'),
            )
            as Map<String, dynamic>;
    final exportedPreferences = (export['preferences'] as List).cast<Map>();

    expect(exportedPreferences.map((row) => row['key']), [
      'fixture.display.preference',
    ]);
    expect(await qaStore.read(), isEmpty);
  });

  test(
    'CSV export uses documented schema and inclusive local date range',
    () async {
      await WeightRepository(
        database,
      ).addWeight(80, date: DateTime(2026, 8, 1, 8), note: 'outside-range');
      await WeightRepository(
        database,
      ).addWeight(79, date: DateTime(2026, 8, 10, 21), note: 'inside-range');
      await DailyLogRepository(database).save(
        date: DateTime(2026, 8, 10, 23),
        steps: 7500,
        exerciseNotes: 'Evening walk',
      );

      final files = await LocalDataLifecycleService(
        database,
      ).exportCsvFiles(from: DateTime(2026, 8, 10), to: DateTime(2026, 8, 10));

      expect(
        files['BIL-progress.csv']!.split('\r\n').first,
        '"recordType","date","weightKg","measurementContext","note"',
      );
      expect(files['BIL-progress.csv'], contains('inside-range'));
      expect(files['BIL-progress.csv'], isNot(contains('outside-range')));
      expect(files['BIL-exercise.csv'], contains('Evening walk'));
      expect(files['BIL-exercise.csv'], contains('7500'));
    },
  );

  test('export date range rejects reversed dates', () {
    expect(
      () => LocalExportDateRange(
        from: DateTime(2026, 8, 11),
        to: DateTime(2026, 8, 10),
      ),
      throwsArgumentError,
    );
  });

  test('clear all removes user data across new and inherited tables', () async {
    await UserProfileRepository(database).save(
      gender: 'male',
      age: 40,
      height: 180,
      currentWeight: 90,
      targetWeight: 85,
      activityLevel: 'moderate',
      exercises: true,
    );
    await FoodRepository(database).addFood(
      name: 'Delete food',
      category: 'custom',
      calories: 100,
      protein: 5,
      carbs: 15,
      fats: 2,
      servingSize: 1,
      servingUnit: 'serving',
    );
    await ChallengeRepository(
      database,
    ).start(type: 'protein', title: 'Delete challenge', targetDays: 7);
    await addMeasurement();

    await LocalDataLifecycleService(database).clearAll();

    expect(await database.select(database.userProfile).get(), isEmpty);
    expect(await database.select(database.foods).get(), isEmpty);
    expect(await database.select(database.challenges).get(), isEmpty);
    expect(
      await database.select(database.bodyMeasurementEntries).get(),
      isEmpty,
    );
    expect(await database.select(database.planSettings).get(), isEmpty);
    expect(await database.select(database.personalExperiments).get(), isEmpty);
    expect(
      await database.select(database.decisionOutcomeTransitions).get(),
      isEmpty,
    );
  });

  test(
    'portable meal export keeps calendar, identity, and unknown values',
    () async {
      const uuid = '975c089a-d08e-452d-8078-ffdc8637ee4d';
      final mealId = await database
          .into(database.meals)
          .insert(
            MealsCompanion.insert(
              uuid: const Value(uuid),
              date: DateTime.utc(2026, 11, 26, 12, 30),
              dayKey: '2026-11-27',
              type: const Value('lunch'),
              name: const Value('private manual title'),
            ),
          );
      final foodId = await database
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
      Future<void> saveItem({
        required double calories,
        required double protein,
        double? carbohydrates,
        required double fat,
        DateTime? deletedAt,
      }) async {
        await database
            .into(database.mealItems)
            .insert(
              MealItemsCompanion.insert(
                mealId: mealId,
                foodId: foodId,
                calories: Value(calories),
                protein: Value(protein),
                carbs: Value(carbohydrates ?? 0),
                fats: Value(fat),
                deletedAt: Value(deletedAt),
                nutrientEvidenceMask: Value(
                  NutrientEvidenceMask.fromValues(
                    calories: calories,
                    protein: protein,
                    carbohydrates: carbohydrates,
                    fat: fat,
                  ),
                ),
              ),
            );
      }

      await saveItem(calories: 120, protein: 5, carbohydrates: 8, fat: 0);
      await saveItem(calories: 80, protein: 3, fat: 0);
      await saveItem(
        calories: 900,
        protein: 50,
        fat: 9,
        deletedAt: DateTime(2026, 11, 28),
      );

      final lifecycle = LocalDataLifecycleService(database);
      final day = DateTime(2026, 11, 27);
      final rows = (await lifecycle.exportPortableMealSummariesCsv(
        from: day,
        to: day,
      )).split('\r\n');
      expect(rows, [
        '"summarySchema","mealUuid","dayKey","mealDateUtc","mealType",'
            '"itemCount","caloriesKcal","proteinG","carbohydratesG","fatG"',
        '"bil-meal-summary-v1","$uuid","2026-11-27","2026-11-26T12:30:00.000Z",'
            '"lunch","2","200.0","8.0","","0.0"',
      ]);
      expect(
        await lifecycle.exportPortableMealSummariesCsv(),
        rows.join('\r\n'),
      );
      expect(
        (await lifecycle.exportPortableMealSummariesCsv(
          to: DateTime(2026, 11, 26),
        )).split('\r\n'),
        [rows.first],
      );
      expect(
        (await lifecycle.exportCsvFiles()).keys,
        unorderedEquals([
          'BIL-progress.csv',
          'BIL-meal-nutrition.csv',
          'BIL-exercise.csv',
        ]),
      );
    },
  );

  test(
    'diary, coach, paid analytics and private export keep label facts distinct',
    () async {
      final day = DateTime(2026, 11, 27);
      final repo = MealRepository(database);
      for (final label in [
        ConfirmedPrintedLabelNutrition(
          printedBasis: ProductLabelBasis.per100Grams,
          carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
          declaredCarbohydratesGrams: 20,
          polyolsGrams: 4,
          marketDeclaration: 'Printed market A',
        ),
        ConfirmedPrintedLabelNutrition(
          printedBasis: ProductLabelBasis.per100Grams,
          carbohydrateBasis: PrintedCarbohydrateBasis.includesFiber,
          declaredCarbohydratesGrams: 23,
          polyolsGrams: 0,
          netCarbohydratesGrams: 16,
        ),
      ]) {
        final foodId = await FoodRepository(database).addFood(
          name: 'Reviewed label ${label.carbohydrateBasis!.name}',
          category: 'custom',
          calories: 180,
          protein: 2,
          carbs: label.normalizedTotalCarbohydratesGrams(fiberGrams: 3)!,
          fiber: 3,
          fats: 2,
          servingSize: 100,
          servingUnit: 'g',
          printedLabelNutrition: label,
        );
        await repo.addReviewedFoodAtomically(
          date: day,
          mealType: 'lunch',
          foodId: foodId,
          quantity: 50,
          quantityInGrams: true,
        );
      }

      final meals = await repo.watchMealsForDate(day).first;
      final diary = DailyLogNutritionEvidence.forMeals(meals);
      expect(diary.total(TrackedNutrient.carbohydrates), 23);
      expect(diary.netCarbs, isNull);

      final analytics = NutritionAnalyticsTotals.fromMeals(meals);
      expect(analytics.carbs, 23);
      expect(analytics.labelCarbohydrates!.withoutFiber.value, 20);
      expect(analytics.labelCarbohydrates!.withoutFiber.complete, isTrue);
      expect(analytics.labelCarbohydrates!.polyols.value, 2);
      expect(analytics.labelCarbohydrates!.polyols.complete, isTrue);
      expect(analytics.labelCarbohydrates!.net.value, 8);
      expect(analytics.labelCarbohydrates!.net.complete, isFalse);

      final coach =
          await CoachMessageNutritionReader(
            database,
            clock: () => DateTime.utc(2026, 11, 27, 12),
          ).readMeals(
            CoachMealReadRequest([CoachMealReadColumnRequest(day, 'lunch')]),
            checkAccess: () {},
          );
      final net = coach!.columns.single.metrics.singleWhere(
        (metric) => metric.id == 'netCarbohydrates',
      );
      expect(net.knownSubtotal, 8);
      expect(net.completeValue, isNull);
      expect(net.missingItems, 1);

      final lifecycle = LocalDataLifecycleService(database);
      final exported = await lifecycle.exportCsvFiles(from: day, to: day);
      final rows = exported['BIL-meal-nutrition.csv']!.split('\r\n');
      expect(
        rows.first,
        endsWith(
          '"carbohydrateBasis","carbohydratesExcludingFiberG","printedPolyolsG",'
          '"netCarbohydratesG","netCarbohydrateSource"',
        ),
      );
      expect(rows, contains(endsWith('"excludesFiber","10.0","2.0","",""')));
      expect(
        rows,
        contains(endsWith('"includesFiber","10.0","0.0","8.0","printedNet"')),
      );
      expect(rows.any((row) => row.contains('Printed market A')), isTrue);
      expect(
        await lifecycle.exportPortableMealSummariesCsv(),
        isNot(contains('printedPolyolsG')),
      );
    },
  );
}
