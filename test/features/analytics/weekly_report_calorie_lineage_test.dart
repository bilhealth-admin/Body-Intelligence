import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_engine.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_provider.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_nutrition_snapshot_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'report hydration window follows stored diary days rather than event dates',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final end = DateTime(2026, 8, 11);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          weeklyReportClockProvider.overrideWithValue(() => end),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final water = WaterRepository(db);
      await water.add(
        occurredAt: DateTime(2026, 8, 13, 1),
        diaryDate: DateTime(2026, 8, 5),
        amountMl: 350,
      );
      await water.add(
        occurredAt: end,
        diaryDate: DateTime(2026, 8, 4),
        amountMl: 1000,
      );
      final subscription = container.listen(weeklyReportProvider, (_, _) {});
      addTearDown(subscription.close);
      final report = await container.read(weeklyReportProvider.future);
      expect(report.totalWaterMl, 350);
      expect(
        report.days.singleWhere((day) => day.dayKey == '2026-08-05').waterMl,
        350,
      );
    },
  );

  test('average excludes partial days and includes a recorded zero', () {
    WeeklyNutritionObservation row(String day, double? calories) =>
        WeeklyNutritionObservation(
          dayKey: day,
          calories: calories,
          proteinG: 0,
          sodiumMg: 0,
        );
    final report = const WeeklyReportEngine().build(
      asOf: DateTime(2026, 8, 11),
      water: const [],
      weights: const [],
      mealCount: 4,
      nutrition: [
        row('2026-08-11', 100),
        row('2026-08-11', null),
        row('2026-08-10', 0),
        row('2026-08-09', 200),
      ],
    );
    expect(report.days.last.recordedCalories, isNull);
    expect(report.days.last.foodsWithCalories, 1);
    expect(report.days.last.foodCount, 2);
    expect(report.recordedCalorieTotal, isNull);
    expect(report.completeCalorieDays, 2);
    expect(report.averageRecordedCalories, 100);
    expect(report.foodDays, 3);
  });

  for (final calendar in [false, true]) {
    test(
      '${calendar ? 'calendar year' : 'weekly'} report follows saved food, edits, deletion, undo and progress import',
      () async {
        const owner = 'report-fixture-owner';
        final db = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: owner,
        );
        await LocalDataAccountBoundary(db).bindAuthenticatedOwner(owner);
        final end = DateTime(2026, 8, 11);
        final previous = DateTime(2026, 8, 10);
        final provider = calendar
            ? calendarReportProvider((
                period: CalendarReportPeriod.year,
                selected: end,
                current: end,
              ))
            : weeklyReportProvider;
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            weeklyReportClockProvider.overrideWithValue(() => end),
          ],
        );
        final events = StreamController<WeeklyReportSnapshot>.broadcast();
        final subscription = container.listen(provider, (_, next) {
          if (next.hasError) {
            events.addError(next.error!, next.stackTrace);
          } else if (next.asData case final data?) {
            events.add(data.value);
          }
        });
        addTearDown(() async {
          subscription.close();
          container.dispose();
          await events.close();
          await db.close();
        });
        Future<WeeklyReportSnapshot> until(
          bool Function(WeeklyReportSnapshot) matches,
        ) async {
          final current = container.read(provider).asData?.value;
          if (current != null && matches(current)) return current;
          return events.stream
              .firstWhere(matches)
              .timeout(const Duration(seconds: 9));
        }

        final initial = await container.read(provider.future);
        expect(initial.recordedCalorieTotal, isNull);
        expect(
          initial.days.first.dayKey,
          calendar ? '2026-01-01' : '2026-08-05',
        );
        expect(initial.days.last.dayKey, '2026-08-11');
        expect(initial.days.length, calendar ? 223 : 7);
        final repo = MealRepository(db);
        final meal = await repo.createMeal(
          date: end,
          name: 'Lunch',
          type: 'lunch',
        );
        final food = await FoodRepository(db).addFood(
          name: 'Test food',
          category: 'Other',
          calories: 100,
          protein: 1,
          carbs: 1,
          fats: 1,
          servingSize: 100,
          servingUnit: 'g',
        );
        await repo.addMealItem(mealId: meal, foodId: food, quantity: 100);
        final saved = await until((r) => r.recordedCalorieTotal == 100);
        expect(saved.averageRecordedCalories, 100);
        expect(saved.days.last.foodEntries.single.foodName, 'Test food');
        expect(saved.days.last.foodEntries.single.calorieSource, 'Food diary');
        final item = (await db.select(db.mealItems).get()).single;
        await repo.updateMealItem(id: item.id, quantity: 200);
        await until((r) => r.recordedCalorieTotal == 200);

        await repo.addQuickMacroEntry(
          date: previous,
          mealType: 'breakfast',
          calories: 0,
          protein: 10,
          carbohydrates: 0,
          fat: 0,
          caloriesKnown: false,
          proteinKnown: true,
          carbohydratesKnown: false,
          fatKnown: false,
        );
        final partial = await until((r) => r.foodDays == 2);
        expect(partial.recordedCalorieTotal, isNull);
        expect(partial.averageRecordedCalories, 200);
        expect(partial.completeCalorieDays, 1);
        expect(
          partial.days
              .where((d) => d.dayKey == '2026-08-10')
              .single
              .foodsWithCalories,
          0,
        );
        final transfer = ProgressHistoryTransfer(db, isCurrent: () => true);
        final preview = await transfer.preview(
          ProgressHistoryCsv.decode(
            utf8.encode(
              'recordType,date,weightKg,measurementContext,note\r\nweight,2026-08-09,77,morning,\r\n',
            ),
          ),
        );
        expect((await transfer.commit(preview)).imported, 1);
        final imported = await until((r) => r.latestWeightKg == 77);
        expect(imported.trackedDays, 3);
        expect(imported.longestLoggingStreak, 3);
        expect(imported.completeCalorieDays, 1);
        await repo.deleteMealItem(item.id);
        final remaining = await until((r) => r.foodDays == 1);
        expect(remaining.averageRecordedCalories, isNull);
        expect(remaining.mealCount, 1);
        await repo.restoreMealItem(item.id);
        expect(
          (await until((r) => r.foodDays == 2)).averageRecordedCalories,
          200,
        );
        await repo.deleteMealItem(item.id);
        await until((r) => r.foodDays == 1);
        final missingItem = (await db.select(db.mealItems).get()).singleWhere(
          (row) => row.id != item.id,
        );
        await repo.deleteMealItem(missingItem.id);
        final deleted = await until((r) => r.foodDays == 0);
        expect(deleted.trackedDays, 1);
        expect(deleted.allTimeMealCount, 0);
        expect(deleted.recordedCalorieTotal, isNull);

        final origin = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: owner,
        );
        addTearDown(origin.close);
        await LocalDataAccountBoundary(origin).bindAuthenticatedOwner(owner);
        final originFood = await FoodRepository(origin).addFood(
          name: 'Imported saved food',
          category: 'Other',
          calories: 75,
          protein: 1,
          carbs: 1,
          fats: 1,
          servingSize: 100,
          servingUnit: 'g',
        );
        final originMeals = MealRepository(origin);
        final originMeal = await originMeals.createMeal(
          date: end,
          name: 'Dinner',
          type: 'dinner',
        );
        await originMeals.addMealItem(
          mealId: originMeal,
          foodId: originFood,
          quantity: 200,
        );
        final sourceCodec = CloudNutritionSnapshotCodec(
          origin,
          ownerId: owner,
          ownerIsCurrent: () => true,
        );
        final targetCodec = CloudNutritionSnapshotCodec(
          db,
          ownerId: owner,
          ownerIsCurrent: () => true,
        );
        final snapshots = await sourceCodec.capture(scopes: {'nutrition'});
        for (final row in snapshots.where((r) => r.type == 'food')) {
          await targetCodec.apply(row);
        }
        final mealSnapshot = snapshots.singleWhere((r) => r.type == 'meal');
        await targetCodec.apply(mealSnapshot);
        final restored = await until((r) => r.recordedCalorieTotal == 150);
        expect(
          restored.days.last.foodEntries.single.foodName,
          'Imported saved food',
        );
        expect(restored.foodDays, 1);
        expect(restored.trackedDays, 2);
        expect(restored.latestWeightKg, 77);
      },
    );
  }
}
