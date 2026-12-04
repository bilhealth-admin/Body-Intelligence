import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/food_report_draft.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'serving review saves only the chosen foods into the selected meal and days',
    (tester) async {
      tester.view.physicalSize = const Size(600, 1050);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final database = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
        localOwnerId: 'serving-paired-test-owner',
      );
      addTearDown(database.close);
      final date = DateTime(2026, 12, 3);
      final foods = FoodRepository(database);
      final meals = MealRepository(database);

      Future<int> food(String name, double serving) => foods.addFood(
        name: name,
        category: 'Pair test',
        servingSize: serving,
        servingUnit: 'g',
        calories: 110,
        protein: 5,
        carbs: 10,
        fats: 2,
      );

      final ids = (await tester.runAsync(() async {
        final first = await food('Selected food', 100);
        final pair = await food('Frequently paired food', 60);
        final other = await food('Unselected pairing', 70);
        for (final day in [DateTime(2026, 12, 1), DateTime(2026, 12, 2)]) {
          for (final id in [first, pair, other]) {
            await meals.addReviewedFoodAtomically(
              date: day,
              mealType: 'breakfast',
              foodId: id,
              quantity: 100,
              quantityInGrams: true,
            );
          }
        }
        return (
          first: first,
          pair: pair,
          other: other,
          rows: await foods.getFoods(),
        );
      }))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            foodsProvider.overrideWithValue(AsyncData(ids.rows)),
            foodLogPopularFoodsProvider.overrideWithValue(
              const AsyncData(<Food>[]),
            ),
            selectedLogDateProvider.overrideWith((ref) => date),
          ],
          child: const MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: FoodLogPage(initialMealType: 'breakfast'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final entry = find.byKey(Key('food-log-review-${ids.first}'));
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      final pair = find.byKey(ValueKey('food-log-serving-pair-${ids.pair}'));
      final unselected = find.byKey(
        ValueKey('food-log-serving-pair-${ids.other}'),
      );
      expect(tester.widget<CheckboxListTile>(pair).value, isFalse);
      expect(tester.widget<CheckboxListTile>(unselected).value, isFalse);
      final draft = foodReportDraft(
        ids.rows.singleWhere((f) => f.id == ids.first),
      );
      expect(draft.scheme, 'mailto');
      expect(draft.path, 'support@bilhealth.com');
      expect(draft.queryParameters['body'], contains('Food: Selected food'));
      expect(
        draft.queryParameters['body'],
        isNot(contains('serving-paired-test-owner')),
      );
      final report = find.byKey(const Key('food-log-report-food'));
      await tester.ensureVisible(report);
      await tester.tap(report);
      await tester.pumpAndSettle();
      expect(find.text('Open mail draft'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel').last);
      await tester.pumpAndSettle();
      expect(find.text('Open mail draft'), findsNothing);
      final destinationMeal = find.byKey(const Key('food-serving-meal-picker'));
      await tester.ensureVisible(destinationMeal);
      await tester.tap(destinationMeal);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lunch').last);
      await tester.pumpAndSettle();
      final extraDay = find.byKey(const Key('food-serving-day-2'));
      await tester.ensureVisible(extraDay);
      await tester.tap(extraDay);
      await tester.pumpAndSettle();
      await tester.ensureVisible(pair);
      await tester.tap(pair);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(pair).value, isTrue);
      expect(
        (await tester.runAsync(() => meals.watchMealsForDate(date).first))!,
        isEmpty,
      );

      final confirm = find.byKey(const Key('food-log-serving-confirm'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      for (final day in [date, DateTime(2026, 12, 5)]) {
        final saved = (await tester.runAsync(
          () => meals.watchMealsForDate(day).first,
        ))!.single;
        expect(saved.meal.type, 'lunch');
        expect(saved.items.map((item) => (item.foodId, item.quantity)), [
          (ids.first, 100),
          (ids.pair, 60),
        ]);
      }
      expect(
        (await tester.runAsync(
          () => meals.watchMealsForDate(DateTime(2026, 12, 4)).first,
        ))!,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
