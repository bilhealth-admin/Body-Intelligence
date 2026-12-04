import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_nutrition_glass.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/saved_meal_confirmation.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final focused in [false, true]) {
    testWidgets('account switches retire an edited serving, focused=$focused', (
      tester,
    ) async {
      final first = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
        localOwnerId: 'serving-owner-a',
      );
      final second = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
        localOwnerId: 'serving-owner-b',
      );
      addTearDown(first.close);
      addTearDown(second.close);

      Future<int> addPrivateFood(AppDatabase database, String name) async {
        final foods = FoodRepository(database);
        final id = await foods.addFood(
          name: name,
          category: 'fruit',
          calories: 52,
          protein: 0,
          carbs: 14,
          fats: 0,
          servingSize: 100,
          servingUnit: 'g',
        );
        for (var count = 0; count < 4; count++) {
          await foods.recordRecent(id);
        }
        return id;
      }

      final firstId = await addPrivateFood(first, 'Family apple A');
      final secondId = await addPrivateFood(second, 'Family pear B');
      expect(firstId, secondId, reason: 'Owner databases can reuse row IDs');
      final foodForOwner = <AppDatabase, Food>{
        first: await (first.select(
          first.foods,
        )..where((row) => row.id.equals(firstId))).getSingle(),
        second: await (second.select(
          second.foods,
        )..where((row) => row.id.equals(secondId))).getSingle(),
      };
      final owner = StateProvider<AppDatabase>((_) => first);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => ref.watch(owner)),
          foodRuntimeSearchAuthorityProvider.overrideWith(
            (ref) => _OwnerSearchAuthority(
              ref.watch(foodRepositoryProvider),
              foodForOwner[ref.watch(databaseProvider)]!,
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: focused
                ? const DailyLogPage(
                    initialMealType: 'lunch',
                    focusMealEntry: true,
                  )
                : const FoodLogPage(initialMealType: 'lunch'),
          ),
        ),
      );
      try {
        await tester.pumpAndSettle();
        final search = find.byKey(
          Key(focused ? 'daily-meal-food-search-bar' : 'food-log-search'),
        );
        final serving = find.byKey(
          Key(
            focused
                ? 'daily-log-serving-amount-field'
                : 'food-log-serving-quantity-field',
          ),
        );
        final review = find.byKey(Key('food-log-review-$firstId'));
        final confirm = find.byKey(
          Key(
            focused ? 'daily-log-save-meal-action' : 'food-log-serving-confirm',
          ),
        );

        Future<void> editServing(String name, String amount) async {
          if (focused) {
            await tester.ensureVisible(search);
            await tester.tap(search);
            await tester.pumpAndSettle();
          }
          await tester.enterText(
            focused ? find.byType(SearchBar).last : search,
            name,
          );
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pumpAndSettle();
          final row = focused
              ? find.descendant(
                  of: find.byKey(const Key('daily-meal-search-results')),
                  matching: find.text(name),
                )
              : review;
          await tester.ensureVisible(row);
          await tester.tap(row);
          await tester.pumpAndSettle();
          await tester.ensureVisible(serving);
          await tester.enterText(serving, amount);
        }

        await editServing('Family apple A', '120');
        await tester.ensureVisible(confirm);
        final confirmFromPreviousOwner = tester
            .widget<FilledButton>(confirm)
            .onPressed!;

        container.read(owner.notifier).state = second;
        await tester.pumpAndSettle();
        expect(serving, findsNothing);
        expect(tester.widget<SearchBar>(search).controller!.text, isEmpty);
        expect(find.text('Family apple A'), findsNothing);
        if (!focused) expect(find.text('Family pear B'), findsOneWidget);
        confirmFromPreviousOwner();
        await tester.pumpAndSettle();
        expect(await first.select(first.mealItems).get(), isEmpty);
        expect(await second.select(second.mealItems).get(), isEmpty);

        await editServing('Family pear B', '135');
        container.read(owner.notifier).state = first;
        await tester.pumpAndSettle();
        expect(serving, findsNothing);
        expect(find.text('Family pear B'), findsNothing);
        expect(await first.select(first.mealItems).get(), isEmpty);
        expect(await second.select(second.mealItems).get(), isEmpty);

        await editServing('Family apple A', '100');
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        final item = await first.select(first.mealItems).getSingle();
        expect(item.foodId, firstId);
        expect(item.quantity, 100);
        expect((await first.select(first.meals).getSingle()).type, 'lunch');
        expect(await second.select(second.mealItems).get(), isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      }
    });
  }

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      'invalid serving stays editable and saves once after correction '
      '${locale.languageCode}',
      (tester) async {
        final paid = locale.languageCode == 'en';
        final database = AppDatabase.forTesting(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
          localOwnerId: 'serving-validation-owner',
        );
        addTearDown(database.close);
        final foods = FoodRepository(database);
        final foodId = await foods.addFood(
          name: 'Validation apple',
          category: 'fruit',
          calories: 52,
          protein: 0,
          proteinKnown: false,
          carbs: 14,
          fats: 0,
          servingSize: 100,
          servingUnit: 'g',
        );
        final previousFoodId = await foods.addFood(
          name: 'Recent pear',
          category: 'fruit',
          calories: 57,
          protein: .4,
          carbs: 15,
          fats: .1,
          servingSize: 100,
          servingUnit: 'g',
        );
        for (final (index, id) in [previousFoodId, foodId].indexed) {
          await database
              .into(database.recentFoods)
              .insert(
                RecentFoodsCompanion.insert(
                  foodId: Value(id),
                  lastUsedAt: Value(DateTime(2026, 1, 2 - index)),
                ),
              );
        }
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              premiumNutritionValueVisibilityProvider.overrideWith(
                (_) => (
                  checking: false,
                  unavailable: false,
                  valuesVisible: paid,
                  verifiedFreeDenied: !paid,
                ),
              ),
            ],
            child: MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const FoodLogPage(initialMealType: 'lunch'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final row = find.byKey(Key('food-log-food-$foodId'));
        final previousRow = find.byKey(Key('food-log-food-$previousFoodId'));
        final review = find.byKey(Key('food-log-review-$foodId'));
        Finder insideRow(Finder matching) =>
            find.descendant(of: row, matching: matching);
        final check = insideRow(find.byKey(Key('food-log-saved-$foodId')));
        expect(
          tester.getTopLeft(previousRow).dy,
          lessThan(tester.getTopLeft(row).dy),
        );
        await tester.ensureVisible(review);
        await tester.tap(review);
        await tester.pumpAndSettle();
        if (locale.languageCode == 'ar') {
          expect(find.text('الوجبة'), findsOneWidget);
        }
        final field = find.byKey(const Key('food-log-serving-quantity-field'));
        final receipt = find.byType(SavedMealConfirmationCard);
        final confirm = find.byKey(const Key('food-log-serving-confirm'));
        final calories = find.byKey(const Key('serving-preview-calories'));
        expect(calories, findsOneWidget);
        final initialPreview = tester.widget<Text>(calories).data;
        await tester.enterText(field, '50');
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(calories).data, isNot(initialPreview));
        if (locale.languageCode == 'en') {
          expect(tester.widget<Text>(calories).data, '26 kcal');
        }
        expect(await database.select(database.mealItems).get(), isEmpty);
        for (final invalid in ['', '0', '-1', 'NaN', 'Infinity', '100001']) {
          await tester.enterText(field, invalid);
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          expect(
            field,
            findsOneWidget,
            reason: 'Invalid quantity $invalid must not dismiss the dialog',
          );
          expect(
            find.byKey(const Key('food-log-serving-error')),
            findsOneWidget,
          );
          expect(await database.select(database.mealItems).get(), isEmpty);
          expect(receipt, findsNothing);
          expect(calories, findsNothing);
        }
        await tester.enterText(
          field,
          locale.languageCode == 'ar' ? '١٠٠٫٠' : '100,0',
        );
        await tester.tap(confirm);
        for (
          var i = 0;
          i < 40 && (check.evaluate().isEmpty || field.evaluate().isNotEmpty);
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(check, findsOneWidget);
        expect(field, findsNothing);
        final rows = await database.select(database.mealItems).get();
        expect(rows, hasLength(1));
        expect(rows.single.quantity, 100);
        expect(rows.single.foodId, foodId);
        final meal = (await database.select(database.meals).get()).single;
        expect(meal.type, 'lunch');
        expect(rows.single.mealId, meal.id);
        final evidence = MealFoodEvidence.read(rows.single);
        expect(evidence.value(TrackedNutrient.calories), 52);
        expect(evidence.value(TrackedNutrient.carbohydrates), 14);
        expect(evidence.value(TrackedNutrient.protein), isNull);
        expect(evidence.value(TrackedNutrient.fat), 0);

        expect(receipt, findsNothing);
        expect(
          tester.getTopLeft(previousRow).dy,
          lessThan(tester.getTopLeft(row).dy),
        );
        expect(find.byKey(Key('food-log-saved-$previousFoodId')), findsNothing);
        final strings = AppLocalizations.of(tester.element(row));
        final confirmation = tester.widget<Semantics>(check).properties;
        expect(confirmation.liveRegion, isTrue);
        expect(confirmation.label, strings.text('Added to diary'));
        expect(find.text(strings.text('Added to diary')), findsNothing);
        final portion = locale.languageCode == 'ar' ? '100 جم' : '100 g';
        final subtitle =
            '${strings.number(52)} ${strings.text('kcal')} · $portion';
        expect(insideRow(find.text(subtitle)), findsOneWidget);
        for (final (tone, label, grams) in [
          ('carbs', 'Carbs', 14),
          ('fat', 'Fat', 0),
        ]) {
          final chip = insideRow(
            find.byKey(Key('food-log-inline-macro-$tone')),
          );
          expect(chip, paid ? findsOneWidget : findsNothing);
          if (paid) {
            expect(
              find.descendant(
                of: chip,
                matching: find.text(
                  '${strings.text(label)} ${strings.number(grams)} g',
                ),
              ),
              findsOneWidget,
            );
          }
        }
        expect(
          insideRow(find.byKey(const Key('food-log-inline-macro-protein'))),
          findsNothing,
        );
        expect(find.byType(SnackBar), findsNothing);
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();
        expect(check, findsNothing);
        expect(receipt, findsNothing);
        expect(await database.select(database.mealItems).get(), hasLength(1));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );
  }
}

final class _OwnerSearchAuthority extends FoodRuntimeSearchAuthority {
  _OwnerSearchAuthority(super.repository, this.food)
    : super(catalogResolver: () async => null);

  final Food food;

  @override
  Stream<FoodRuntimeSearchResult> searchResultsProgressively(
    String query, {
    int limit = 50,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) => Stream.value(
    FoodRuntimeSearchResult(
      foods: food.name.toLowerCase().contains(query.toLowerCase())
          ? [food]
          : [],
      source: FoodRuntimeSearchSource.localOnly,
    ),
  );
}
