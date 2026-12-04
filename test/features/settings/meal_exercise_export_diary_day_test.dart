import 'dart:convert';

import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final selected in [DateTime(2026, 3, 8), DateTime(2026, 11, 1)]) {
    test(
      'meal/exercise export honors stored diary day ${dayKeyFor(selected)}',
      () async {
        final database = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: 'civil-export-fixture',
        );
        addTearDown(database.close);
        final next = DateTime(selected.year, selected.month, selected.day + 1);
        final recordedLater = DateTime.utc(next.year, next.month, next.day, 12);
        final recordedInside = DateTime(
          selected.year,
          selected.month,
          selected.day,
          12,
        );
        final selectedKey = dayKeyFor(selected);
        final adjacentKey = dayKeyFor(next);
        const notes = 'تمرين, "هادئ"\nسطر ثان';

        Future<void> saveMeal({
          required DateTime diaryDate,
          required DateTime recordedAt,
          required String name,
        }) async {
          final food = await FoodRepository(database).addFood(
            name: '$name food',
            category: 'custom',
            servingSize: 100,
            servingUnit: 'g',
            calories: 0,
            protein: 5,
            carbs: 0,
            carbsKnown: false,
            fats: 0,
          );
          final repository = MealRepository(database);
          final meal = await repository.createMeal(
            date: diaryDate,
            name: name,
            type: 'lunch',
          );
          await repository.addMealItem(
            mealId: meal,
            foodId: food,
            quantity: 100,
            quantityInGrams: true,
          );
          // Imported/travel/backdated rows may retain an event timestamp that
          // differs from their explicit stored diary assignment.
          await (database.update(database.meals)
                ..where((row) => row.id.equals(meal)))
              .write(MealsCompanion(date: Value(recordedAt)));
        }

        await saveMeal(
          diaryDate: selected,
          recordedAt: recordedLater,
          name: 'included diary meal',
        );
        await saveMeal(
          diaryDate: next,
          recordedAt: recordedInside,
          name: 'excluded adjacent meal',
        );
        await database
            .into(database.dailyLogs)
            .insert(
              DailyLogsCompanion.insert(
                date: recordedLater,
                dayKey: selectedKey,
                exerciseNotes: const Value(notes),
              ),
            );
        await database
            .into(database.dailyLogs)
            .insert(
              DailyLogsCompanion.insert(
                date: recordedInside,
                dayKey: adjacentKey,
                exerciseNotes: const Value('excluded adjacent exercise'),
              ),
            );
        // Weight export intentionally retains its existing timestamp contract.
        await database
            .into(database.weightEntries)
            .insert(
              WeightEntriesCompanion.insert(
                date: Value(recordedInside),
                dayKey: Value(adjacentKey),
                weight: 80,
                note: const Value('included timestamp weight'),
              ),
            );
        await database
            .into(database.weightEntries)
            .insert(
              WeightEntriesCompanion.insert(
                date: Value(recordedLater),
                dayKey: Value(selectedKey),
                weight: 81,
                note: const Value('excluded timestamp weight'),
              ),
            );

        final lifecycle = LocalDataLifecycleService(database);
        final files = await lifecycle.exportCsvFiles(
          from: selected,
          to: selected,
        );
        final mealCsv = files['BIL-meal-nutrition.csv']!;
        expect(mealCsv, contains('included diary meal'));
        expect(mealCsv, isNot(contains('excluded adjacent meal')));
        expect(mealCsv, contains(recordedLater.toIso8601String()));
        final exerciseCsv = files['BIL-exercise.csv']!;
        expect(
          exerciseCsv.split('\r\n').first,
          '"recordType","date","exerciseNotes","steps"',
        );
        expect(exerciseCsv, contains(recordedLater.toIso8601String()));
        final decodedExercise = ProgressHistoryCsv.decode(
          utf8.encode(exerciseCsv),
        );
        expect(decodedExercise.rows, hasLength(1));
        expect(decodedExercise.rows.single.value?.note, notes);
        expect(exerciseCsv, isNot(contains('excluded adjacent exercise')));
        expect(
          files['BIL-progress.csv'],
          contains('included timestamp weight'),
        );
        expect(
          files['BIL-progress.csv'],
          isNot(contains('excluded timestamp weight')),
        );

        // The existing versioned meal-summary transfer already uses diary keys.
        final summaries = ProgressHistoryCsv.decode(
          utf8.encode(
            await lifecycle.exportPortableMealSummariesCsv(
              from: selected,
              to: selected,
            ),
          ),
        );
        expect(summaries.rows, hasLength(1));
        final summary = summaries.rows.single.value!;
        expect(summary.dayKey, selectedKey);
        expect(summary.values['energyKcal'], 0);
        expect(summary.values['proteinG'], 5);
        expect(summary.values.containsKey('carbohydrateG'), isFalse);
        expect(summary.values['fatG'], 0);
      },
    );
  }
}
