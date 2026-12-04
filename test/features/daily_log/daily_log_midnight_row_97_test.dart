import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_summary_widgets.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final resume in [false, true]) {
    final transition = resume ? 'while resuming' : 'in the foreground';
    testWidgets('midnight $transition keeps yesterday editable and durable', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var now = DateTime(2026, 12, 31, 23, 59, 50);
      final yesterday = DateTime(2026, 12, 31);
      final today = DateTime(2027, 1, 1);
      final directory = Directory.systemTemp.createTempSync('bil-midnight-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/diary.sqlite');
      final database = AppDatabase.forTesting(NativeDatabase(file));
      late final MealItem savedYesterday;
      late final MealItem unchangedToday;

      try {
        final repository = MealRepository(database);
        final seeded = (await tester.runAsync(() async {
          final foodId = await FoodRepository(database).addFood(
            name: 'Apple',
            category: 'Fruit',
            calories: 100,
            protein: 20,
            carbs: 10,
            fats: 1,
            servingSize: 100,
            servingUnit: 'g',
            isCustom: true,
          );
          final items = <MealItem>[];
          for (final (date, grams) in [(yesterday, 100.0), (today, 80.0)]) {
            final mealId = await repository.createMeal(
              date: date,
              name: 'breakfast',
              type: 'breakfast',
            );
            await repository.addMealItem(
              mealId: mealId,
              foodId: foodId,
              quantity: grams,
              quantityInGrams: true,
            );
            items.add((await repository.getMealItems(mealId)).single);
          }
          return items;
        }))!;
        unchangedToday = seeded.last;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              dailyLogCalendarClockProvider.overrideWithValue(() => now),
              seedCatalogProvider.overrideWith((_) async {}),
              foodsProvider.overrideWithValue(const AsyncData([])),
              userProfileProvider.overrideWithValue(const AsyncData(null)),
              verifiedSubscriptionAccessProvider.overrideWithValue(
                AsyncData(FreePlan.createState()),
              ),
              verifiedSubscriptionStateProvider.overrideWithValue(
                AsyncData(FreePlan.createState()),
              ),
              dailyWaterProvider.overrideWithValue(const AsyncData([])),
              diaryMealNamesProvider.overrideWithValue(
                const AsyncData([null, null, null, null]),
              ),
              nutritionGoalScheduleProvider.overrideWithValue(
                const AsyncData(NutritionGoalSchedule()),
              ),
              for (final key in const [
                'diary.foodInsights',
                'diary.showAllMeals',
                'diary.showFoodTimestamps',
                'diary.useNetCarbs',
                'diary.alwaysShowWater',
              ])
                dailyLogPreferenceProvider(
                  key,
                ).overrideWithValue(const AsyncData(false)),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const DailyLogPage(),
            ),
          ),
        );
        await _drain(tester);
        final page = find.byType(DailyLogPage);
        final container = ProviderScope.containerOf(tester.element(page));
        final navigator = find.byType(DiaryDateNavigator);
        final marker = find.byKey(const Key('daily-log-week-today-dot'));
        const selectionKey = Key('daily-log-selected-date-circle');
        Finder cell(DateTime date) =>
            find.byKey(ValueKey('daily-log-week-${date.toIso8601String()}'));
        Finder markerIn(DateTime date) =>
            find.descendant(of: cell(date), matching: marker);
        final previousDayLabel = MaterialLocalizations.of(
          tester.element(navigator),
        ).formatCompactDate(yesterday);
        final visit = container.read(diaryDateVisitProvider);
        expect(container.read(selectedLogDateProvider), yesterday);
        expect(markerIn(yesterday), findsOneWidget);
        expect(markerIn(today), findsNothing);
        expect(
          find.descendant(of: navigator, matching: find.text('Today')),
          findsOneWidget,
        );

        if (resume) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
        }
        now = DateTime(2027, 1, 1, 0, 0, 2);
        if (resume) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
        } else {
          await tester.pump(const Duration(seconds: 12));
        }
        await _drain(tester);
        expect(markerIn(today), findsOneWidget);
        expect(markerIn(yesterday), findsNothing);
        expect(
          find.descendant(
            of: cell(yesterday),
            matching: find.byKey(selectionKey),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navigator, matching: find.text(previousDayLabel)),
          findsOneWidget,
        );
        expect(container.read(selectedLogDateProvider), yesterday);
        expect(container.read(diaryDateVisitProvider), same(visit));

        final breakfast = find.byKey(const Key('daily-meal-log-breakfast'));
        await tester.ensureVisible(breakfast);
        await tester.tap(breakfast);
        await _drain(tester);
        final row = find.byKey(Key('daily-food-row-${seeded.first.id}'));
        await tester.ensureVisible(row);
        await tester.tap(row);
        await _drain(tester);

        final dialog = find.bySubtype<AlertDialog>();
        await tester.enterText(
          find.descendant(of: dialog, matching: find.byType(TextField)),
          '125.5',
        );
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Update')),
        );
        await _drain(tester);
        expect(dialog, findsNothing);
        expect(container.read(selectedLogDateProvider), yesterday);
        expect(container.read(diaryDateVisitProvider), same(visit));
        savedYesterday = (await tester.runAsync(
          () => repository.getMealItem(seeded.first.id),
        ))!;
        expect(savedYesterday.quantity, 125.5);
        expect(savedYesterday.calories, closeTo(125.5, .0001));
        expect(savedYesterday.revision, seeded.first.revision + 1);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _drain(tester);
        await tester.runAsync(database.close);
      }

      final reopened = AppDatabase.forTesting(NativeDatabase(file));
      try {
        await tester.runAsync(() async {
          final repository = MealRepository(reopened);
          expect(
            (await repository.watchMealsForDate(yesterday).first).single.items,
            [savedYesterday],
          );
          expect(
            (await repository.watchMealsForDate(today).first).single.items,
            [unchangedToday],
          );
          expect(await reopened.select(reopened.mealItems).get(), hasLength(2));
        });
      } finally {
        await tester.runAsync(reopened.close);
      }
    });
  }
}

Future<void> _drain(WidgetTester tester) async {
  for (var frame = 0; frame < 10; frame++) {
    await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 50));
  }
}
