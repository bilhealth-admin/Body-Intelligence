import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final language in ['en', 'ar']) {
    testWidgets('Food Log applies meal and alphabetical options in $language', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      try {
        final repository = FoodRepository(database);
        final breakfast = await tester.runAsync(() async {
          final date = DateTime(2026, 11, 20);
          final ids = <int>[];
          for (final (name, arabic, mealType) in [
            ('Grapes', 'عنب', 'breakfast'),
            ('Peach', 'خوخ', 'breakfast'),
            ('Cherry', 'كرز', 'lunch'),
          ]) {
            final food = await repository.addFood(
              name: name,
              arabicName: arabic,
              category: 'food',
              isCustom: false,
              servingSize: 100,
              servingUnit: 'g',
              calories: 100,
              protein: 10,
              carbs: 10,
              fats: 2,
            );
            ids.add(food);
            await database
                .into(database.recentFoods)
                .insert(
                  RecentFoodsCompanion.insert(
                    foodId: Value(food),
                    useCount: const Value(4),
                  ),
                );
            final meal = await database
                .into(database.meals)
                .insert(
                  MealsCompanion.insert(
                    date: date,
                    dayKey: '2026-11-20',
                    type: Value(mealType),
                  ),
                );
            await database
                .into(database.mealItems)
                .insert(MealItemsCompanion.insert(mealId: meal, foodId: food));
          }
          return ids;
        });
        final [first, second, lunchOnly] = breakfast!;
        final allFoods = (await tester.runAsync(repository.getFoods))!;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              foodsProvider.overrideWithValue(AsyncData(allFoods)),
              selectedLogDateProvider.overrideWith(
                (ref) => DateTime(2026, 11, 22),
              ),
            ],
            child: MaterialApp(
              locale: Locale(language),
              theme: ThemeData(splashFactory: InkRipple.splashFactory),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(language == 'ar' ? 2 : 1),
                ),
                child: child!,
              ),
              home: const FoodLogPage(initialMealType: 'breakfast'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final sheet = find.byKey(const Key('food-log-popular-sheet'));
        final verticalScroll = find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        );
        final pageScroll = find
            .descendant(
              of: find.byKey(const Key('food-log-reference-page')),
              matching: verticalScroll,
            )
            .first;
        final sheetScroll = find
            .descendant(of: sheet, matching: verticalScroll)
            .first;
        Finder tile(int id) => find.byKey(Key('food-log-food-$id'));
        final options = find.byKey(const Key('food-log-popular-options'));
        final currentMeal = find.byKey(
          const Key('food-log-popular-current-meal'),
        );
        final descending = find.byKey(
          const Key('food-log-popular-sort-reverseAlphabetical'),
        );

        Future<void> showOptions() async {
          await tester.scrollUntilVisible(
            options.hitTestable(),
            100,
            scrollable: pageScroll,
          );
          expect(options.hitTestable(), findsOneWidget);
          await tester.tap(options.hitTestable());
          await tester.pumpAndSettle();
          expect(sheet, findsOneWidget);
        }

        Future<void> applyOptions() async {
          await tester.tap(find.byKey(const Key('food-log-popular-apply')));
          await tester.pump();
          final loading = find.byKey(const Key('food-log-popular-loading'));
          for (var frame = 0; frame < 60; frame++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump(const Duration(milliseconds: 50));
            if (sheet.evaluate().isEmpty && loading.evaluate().isEmpty) break;
          }
          expect(sheet, findsNothing);
          expect(loading, findsNothing);
          await tester.pumpAndSettle();
        }

        await showOptions();
        expect(
          find.descendant(
            of: sheet,
            matching: find.text(language == 'ar' ? 'كل الوجبات' : 'All meals'),
          ),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          currentMeal.hitTestable(),
          100,
          scrollable: sheetScroll,
        );
        expect(currentMeal.hitTestable(), findsOneWidget);
        await tester.tap(currentMeal.hitTestable());
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          descending.hitTestable(),
          130,
          scrollable: sheetScroll,
        );
        await tester.pumpAndSettle();
        expect(descending.hitTestable(), findsOneWidget);
        await tester.tap(descending.hitTestable());
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: descending,
            matching: find.byIcon(Icons.check_rounded),
          ),
          findsOneWidget,
        );
        await applyOptions();

        final topId = language == 'ar' ? first : second;
        final bottomId = language == 'ar' ? second : first;
        await tester.scrollUntilVisible(
          tile(bottomId),
          80,
          scrollable: pageScroll,
        );
        expect(tile(topId), findsOneWidget);
        expect(
          tester.getTopLeft(tile(topId)).dy,
          lessThan(tester.getTopLeft(tile(bottomId)).dy),
        );
        expect(tile(lunchOnly), findsNothing);
        final target = tester.widget<DropdownButton<String>>(
          find.byKey(const Key('food-log-select-meal')),
        );
        expect(target.value, 'breakfast');
        tester.state<ScrollableState>(pageScroll).position.jumpTo(0);
        await tester.pumpAndSettle();
        await showOptions();
        await tester.tap(find.byKey(const Key('food-log-popular-all-meals')));
        await tester.pumpAndSettle();
        await applyOptions();

        // Browsing a food previously logged at lunch must still target the
        // selected breakfast and diary date. The plus uses its default serving.
        final add = find.byKey(Key('food-log-add-$lunchOnly'));
        await tester.scrollUntilVisible(add, 115, scrollable: pageScroll);
        await tester.tap(add.hitTestable());
        await tester.pumpAndSettle();
        final quantity = find.byKey(
          const Key('food-log-serving-quantity-field'),
        );
        expect(quantity, findsNothing);
        expect(find.byKey(Key('food-log-saved-$lunchOnly')), findsOneWidget);
        expect(
          find.byKey(const Key('food-log-inline-confirmation')),
          findsOneWidget,
        );

        // Tapping the row deliberately opens the editable serving review.
        final review = find.byKey(Key('food-log-review-$lunchOnly'));
        await tester.ensureVisible(review);
        await tester.tap(review.hitTestable());
        await tester.pumpAndSettle();
        final confirm = find.byKey(const Key('food-log-serving-confirm'));
        expect(quantity, findsOneWidget);
        await tester.enterText(quantity, language == 'ar' ? '٥٠' : '50');
        await tester.ensureVisible(confirm);
        await tester.tap(confirm.hitTestable());
        await tester.pumpAndSettle();

        final saved = await tester.runAsync(() async {
          final entries = await database.select(database.mealItems).get();
          final meals = await database.select(database.meals).get();
          final meal = meals.singleWhere((meal) => meal.dayKey == '2026-11-22');
          final selected = entries
              .where((entry) => entry.mealId == meal.id)
              .toList();
          return (
            meal.type,
            selected.map((entry) => entry.foodId).toList(),
            selected.map((entry) => entry.quantity).toList()..sort(),
            entries.length,
          );
        });
        expect(saved?.$1, 'breakfast');
        expect(saved?.$2, [lunchOnly, lunchOnly]);
        expect(saved?.$3, [50.0, 100.0]);
        expect(saved?.$4, 5);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        // Drift schedules the last query-stream detach for the next turn.
        await tester.pump(const Duration(milliseconds: 1));
        await tester.runAsync(database.close);
      }
    });
  }
}
