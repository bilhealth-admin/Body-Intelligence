import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _drain(WidgetTester tester) async {
  for (var frame = 0; frame < 10; frame++) {
    await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets(
    'DailyLog saves comma and Arabic quantities, rejects invalid grouping, and discards an old-date edit',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final database = AppDatabase.forTesting(NativeDatabase.memory());
      try {
        final day = DateTime(2026, 11, 20);
        final nextDay = DateTime(2026, 11, 21);
        final meals = MealRepository(database);
        final seeded = (await tester.runAsync(() async {
          final foodId = await FoodRepository(database).addFood(
            name: 'Local diary fixture apple',
            category: 'Fruit',
            calories: 52,
            protein: 0.3,
            carbs: 14,
            fats: 0.2,
            servingSize: 100,
            servingUnit: 'g',
            isCustom: true,
          );
          final mealId = await meals.createMeal(
            date: day,
            name: 'breakfast',
            type: 'breakfast',
          );
          await meals.addMealItem(
            mealId: mealId,
            foodId: foodId,
            quantity: 100,
            quantityInGrams: true,
          );
          return (
            food: await database.select(database.foods).getSingle(),
            item: await database.select(database.mealItems).getSingle(),
          );
        }))!;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              selectedLogDateProvider.overrideWith((ref) => day),
              seedCatalogProvider.overrideWith((ref) async {}),
              foodsProvider.overrideWithValue(AsyncData([seeded.food])),
              userProfileProvider.overrideWithValue(const AsyncData(null)),
              verifiedSubscriptionAccessProvider.overrideWithValue(
                AsyncData(FreePlan.createState()),
              ),
              verifiedSubscriptionStateProvider.overrideWithValue(
                AsyncData(FreePlan.createState()),
              ),
              dailyWaterProvider.overrideWithValue(const AsyncData([])),
              selectedDailyLogProvider.overrideWithValue(const AsyncData(null)),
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
              theme: ThemeData(splashFactory: InkRipple.splashFactory),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const DailyLogPage(
                initialMealType: 'breakfast',
                focusMealEntry: true,
              ),
            ),
          ),
        );
        await _drain(tester);

        final page = find.byType(DailyLogPage);
        final container = ProviderScope.containerOf(tester.element(page));
        final repository = container.read(mealRepositoryProvider);
        final row = find.byKey(Key('daily-food-row-${seeded.item.id}'));
        final dialog = find.bySubtype<AlertDialog>();
        final field = find.descendant(
          of: dialog,
          matching: find.byType(TextField),
        );
        final confirm = find.descendant(
          of: dialog,
          matching: find.text('Update'),
        );

        Future<void> enterQuantity(String amount) async {
          expect(row, findsOneWidget);
          await tester.ensureVisible(row);
          await tester.tap(row);
          await _drain(tester);
          expect(field, findsOneWidget);
          await tester.enterText(field, amount);
          await tester.pump();
        }

        Future<void> confirmQuantity() async {
          expect(confirm, findsOneWidget);
          await tester.tap(confirm);
          await _drain(tester);
          expect(dialog, findsNothing);
          expect(page, findsOneWidget);
        }

        Future<MealItem> storedItem() async => (await tester.runAsync(
          () => database.select(database.mealItems).getSingle(),
        ))!;

        expect(seeded.item.quantity, 100);
        await enterQuantity('125,5');
        await confirmQuantity();
        final westernSaved = await storedItem();
        expect(westernSaved.id, seeded.item.id);
        expect(westernSaved.quantity, 125.5);
        expect(container.read(selectedLogDateProvider), day);

        await enterQuantity('١٣٠٫٥');
        await confirmQuantity();
        final saved = await storedItem();
        expect(saved.id, seeded.item.id);
        expect(saved.quantity, 130.5);

        await enterQuantity('١٬٢');
        await confirmQuantity();
        expect(await storedItem(), saved);

        await enterQuantity('١٧٥');
        container.read(selectedLogDateProvider.notifier).state = nextDay;
        await _drain(tester);
        expect(container.read(selectedLogDateProvider), nextDay);
        expect(container.read(mealRepositoryProvider), same(repository));
        expect(dialog, findsOneWidget);
        await confirmQuantity();

        expect(await storedItem(), saved);
        expect(container.read(selectedLogDateProvider), nextDay);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _drain(tester);
        await tester.runAsync(database.close);
        await tester.pump();
      }
    },
  );
}
