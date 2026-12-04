import 'dart:convert';

import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/daily_exercise_notes_codec.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

ProgressHistoryDocument _csv(String rows) =>
    ProgressHistoryCsv.decode(utf8.encode(rows));

AppDatabase _open() {
  final db = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: 'regression-owner',
  );
  addTearDown(db.close);
  return db;
}

void main() {
  test(
    'meal summary respects occupied slots, search, evidence and batch undo',
    () async {
      final db = _open();
      final date = DateTime(2026, 1, 6, 12);
      final food = await db
          .into(db.foods)
          .insert(
            FoodsCompanion.insert(
              name: 'Existing lunch',
              calories: 120,
              protein: 6,
              carbs: 20,
              fats: 4,
            ),
          );
      final lunch = await db
          .into(db.meals)
          .insert(
            MealsCompanion.insert(
              date: date,
              dayKey: '2026-01-06',
              type: const Value('lunch'),
            ),
          );
      await db
          .into(db.mealItems)
          .insert(MealItemsCompanion.insert(mealId: lunch, foodId: food));

      final transfer = ProgressHistoryTransfer(db, isCurrent: () => true);
      final document = _csv(
        'Date,Meal,Calories,Protein (g),Fat (g),Saturated Fat,Sodium (mg)\n'
        '2026-01-06,Breakfast,200.5,0,,1.1,75\n'
        '2026-01-06,Lunch,720,40,30,3,700\n'
        '2026-01-07,Breakfast,1000000001,0,,1,0\n',
      );
      final preview = await transfer.preview(document);
      expect(preview.rows.map((row) => row.outcome), [
        ProgressHistoryOutcome.insert,
        ProgressHistoryOutcome.conflict,
        ProgressHistoryOutcome.invalid,
      ]);
      expect(await db.select(db.mealItems).get(), hasLength(1));
      expect((await transfer.commit(preview)).imported, 1);

      final summary = (await db.select(db.mealItems).get()).singleWhere(
        (item) => item.mealId != lunch,
      );
      final evidence = MealFoodEvidence.read(
        summary,
        ownerKey: LocalDatabaseScope.keyForOwner('regression-owner'),
      );
      expect(evidence.isValid, isTrue);
      expect(evidence.fullValue(FoodNutrient.calories), 200.5);
      expect(evidence.fullValue(FoodNutrient.protein), 0);
      expect(evidence.fullValue(FoodNutrient.fat), isNull);
      expect(evidence.fullValue(FoodNutrient.sodium), 75);
      expect(evidence.fullValue(FoodNutrient.saturatedFat), 1.1);
      expect((await FoodRepository(db).getFoods()).map((food) => food.name), [
        'Existing lunch',
      ]);

      final repeat = await transfer.preview(document);
      expect(repeat.rows.first.outcome, ProgressHistoryOutcome.duplicate);
      expect((await transfer.commit(repeat)).imported, 0);
      final pending = (await transfer.pendingUndo())!;
      expect(await transfer.undo(pending.id), (removed: 1, kept: 0));
      final items = await db.select(db.mealItems).get();
      expect(
        items.singleWhere((item) => item.id == summary.id).deletedAt,
        isNotNull,
      );
      expect(
        items.singleWhere((item) => item.mealId == lunch).deletedAt,
        isNull,
      );
    },
  );

  test(
    'workout import detects matching days and restores exact manual notes',
    () async {
      final db = _open();
      const manual = '  keep the note  \r\n';
      await db
          .into(db.dailyLogs)
          .insert(
            DailyLogsCompanion.insert(
              date: DateTime(2026, 1, 6, 12),
              dayKey: '2026-01-06',
              exerciseNotes: const Value(manual),
            ),
          );
      var connectedDays = <String>{'2026-01-07'};
      final transfer = ProgressHistoryTransfer(
        db,
        isCurrent: () => true,
        readConnectedWorkoutDays: (days) async =>
            days.intersection(connectedDays),
      );
      final document = _csv(
        'Date,Exercise,Exercise Calories,Exercise Minutes,Sets,Reps Per Set,Pounds\n'
        '2026-01-06,Walking,0,25,,,\n'
        '2026-01-06,Deadlift,,,3,5,220\n'
        '2026-01-07,Walking,110,30,,,\n',
      );
      final initial = await transfer.preview(document);
      expect(initial.rows.map((row) => row.outcome), [
        ProgressHistoryOutcome.insert,
        ProgressHistoryOutcome.insert,
        ProgressHistoryOutcome.conflict,
      ]);
      connectedDays = {'2026-01-06', '2026-01-07'};
      await expectLater(
        transfer.commit(initial),
        throwsA(isA<ProgressHistoryPreviewChanged>()),
      );
      connectedDays = {'2026-01-07'};
      expect(
        (await transfer.commit(await transfer.preview(document))).imported,
        2,
      );

      Future<DailyLog> day() => (db.select(
        db.dailyLogs,
      )..where((row) => row.dayKey.equals('2026-01-06'))).getSingle();
      final notes = (await day()).exerciseNotes!;
      expect(notes, startsWith(manual));
      final entries = DailyExerciseNotesCodec.decode(notes).entries;
      expect(entries.map((entry) => entry.displayName), [
        'Walking',
        'Deadlift',
      ]);
      expect(entries.every((entry) => entry.recordedAt == null), isTrue);
      expect(entries.first.importedDetails, {
        'durationMinutes': 25.0,
        'energyKcal': 0.0,
      });
      expect(entries.last.importedDetails!['sets'], 3.0);
      expect(
        entries.last.importedDetails!['weightKg'],
        closeTo(99.7903214, 0.000001),
      );
      expect(
        (await transfer.preview(
          document,
        )).count(ProgressHistoryOutcome.duplicate),
        2,
      );

      final receipt = (await transfer.pendingUndo())!;
      expect(await transfer.undo(receipt.id), (removed: 2, kept: 0));
      expect((await day()).exerciseNotes, manual);
    },
  );
}
