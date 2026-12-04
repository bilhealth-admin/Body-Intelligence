import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/recipe_diary_confirmation_page.dart';
import 'package:body_intelligence_log/features/recipe_import/domain/trusted_recipe.dart';
import 'package:body_intelligence_log/features/recipe_import/presentation/trusted_recipe_import_page.dart';
import 'package:body_intelligence_log/features/recipe_import/repositories/trusted_recipe_repository.dart';
import 'package:body_intelligence_log/features/recipe_import/services/trusted_recipe_diary_service.dart';
import 'package:body_intelligence_log/features/recipe_import/services/trusted_recipe_parser.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TrustedRecipeDraft recipe({double? weight, double calories = 400}) =>
    TrustedRecipeParser.parse(
      jsonEncode({
        'name': 'Test lentil pot',
        'servings': 4,
        'prepMinutes': 3,
        'cookMinutes': 20,
        'ingredients': [
          {'name': 'Test lentils', 'quantity': 400, 'unit': 'g'},
        ],
        'steps': ['Cook until tender.'],
        'cookedWeightGrams': ?weight,
        'nutrition': {
          'caloriesKcal': calories,
          'proteinG': 20,
          'carbohydrateG': 55,
          'fatG': 9,
          'fiberG': 0,
          'provenance': {
            'source': 'test fixture',
            'recordId': 'test-pot',
            'verifiedAt': '2026-01-01T00:00:00Z',
          },
        },
      }),
    );

final day = DateTime(2026, 11, 27);
final ownerKey = LocalDatabaseScope.keyForOwner('test-recipe-owner');

void checkPortion(MealItem item, {double grams = 300}) {
  final evidence = MealFoodEvidence.read(item, ownerKey: ownerKey);
  expect(evidence.isValid, isTrue);
  expect(item.quantity, grams);
  expect(item.servingUnitSnapshot, 'g');
  expect(item.servingSizeSnapshot, 1200);
  expect(evidence.portion!.food.basisGrams, 1200);
  expect(evidence.portion!.quantity.grams, grams);
  expect(
    evidence.fullValue(FoodNutrient.calories),
    closeTo(1600 * grams / 1200, .00001),
  );
  expect(
    evidence.fullValue(FoodNutrient.protein),
    closeTo(80 * grams / 1200, .00001),
  );
  expect(evidence.fullValue(FoodNutrient.fiber), 0);
  expect(evidence.fullValue(FoodNutrient.magnesium), isNull);
  expect(
    MealFoodEvidence.read(item, ownerKey: 'somebody-else').isValid,
    isFalse,
  );
}

void main() {
  test(
    'measured yield parser validates its range; old count-only JSON round-trips unchanged',
    () {
      final legacy = recipe();
      expect(legacy.toJson().containsKey('cookedWeightGrams'), isFalse);
      expect(legacy.servingsForGrams(300), isNull);
      expect(recipe(weight: 1200).servingsForGrams(300), 1);
      expect(recipe(weight: 1200).fingerprint, isNot(legacy.fingerprint));
      for (final weight in [0.0, -1.0, 100001.0]) {
        expect(
          () => recipe(weight: weight),
          throwsA(isA<TrustedRecipeParseException>()),
        );
      }
    },
  );

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'cook, review, weigh and log from actual recipe controls on ${platform.name}',
      (tester) async {
        tester.view.physicalSize = const Size(850, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final db = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: 'test-recipe-owner',
        );
        try {
          final recipes = TrustedRecipeRepository(PreferencesRepository(db));
          final foods = FoodRepository(db);
          await foods.addFood(
            name: 'Test lentils',
            category: 'test',
            calories: 400,
            protein: 20,
            carbs: 55,
            fats: 9,
            fiber: 0,
            servingSize: 100,
            servingUnit: 'g',
          );
          final navigator = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(db),
                foodRuntimeSearchAuthorityProvider.overrideWithValue(
                  FoodRuntimeSearchAuthority(foods),
                ),
              ],
              child: MaterialApp(
                navigatorKey: navigator,
                theme: ThemeData(platform: platform),
                locale: const Locale('ar'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: const Scaffold(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          navigator.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const TrustedRecipeImportPage(),
            ),
          );
          await tester.pumpAndSettle();
          for (final field in {
            'recipe-name': 'Test lentil pot',
            'recipe-servings': '٤',
            'recipe-ingredient-name-0': 'Test lentils',
            'recipe-ingredient-quantity-0': '٤٠٠',
            'recipe-method': 'Cook until tender.',
          }.entries) {
            final input = find.byKey(Key(field.key));
            await tester.ensureVisible(input);
            await tester.enterText(input, field.value);
          }
          final gross = find.byKey(const Key('recipe-cooked-weight'));
          final tare = find.byKey(const Key('recipe-vessel-weight'));
          final review = find.byKey(const Key('review-imported-recipe'));
          await tester.ensureVisible(gross);
          await tester.enterText(gross, '٠');
          await tester.ensureVisible(review);
          await tester.tap(review);
          await tester.pumpAndSettle();
          expect(await recipes.load(), isEmpty);
          expect(find.textContaining('اترك الحقلين فارغين'), findsOneWidget);
          await tester.ensureVisible(gross);
          await tester.enterText(
            gross,
            platform == TargetPlatform.iOS ? '١٧٠٠' : '١٢٠٠',
          );
          if (platform == TargetPlatform.iOS) {
            await tester.enterText(tare, '٥٠٠');
          }
          await tester.ensureVisible(review);
          await tester.tap(review);
          await tester.pumpAndSettle();
          final save = find.byKey(const Key('save-reviewed-recipe'));
          await tester.ensureVisible(save);
          await tester.tap(save);
          await tester.pumpAndSettle();
          final loaded = (await recipes.load()).single;
          expect(loaded.recipe.nutrition!.caloriesKcal, 400);
          expect(loaded.recipe.cookedWeightGrams, 1200);
          navigator.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => RecipeDiaryConfirmationPage(
                saved: loaded,
                initialDate: day,
                initialMealType: 'lunch',
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('recipe-use-grams')));
          await tester.pumpAndSettle();
          final grams = find.byKey(const Key('recipe-portion-grams'));
          final confirm = find.byKey(const Key('confirm-recipe-diary-serving'));
          await tester.enterText(grams, '٠');
          await tester.pump();
          expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
          await tester.enterText(grams, '٣٠٠');
          await tester.pump();
          expect(find.textContaining('25.0%'), findsOneWidget);
          expect(find.textContaining('133.3'), findsOneWidget);
          expect(find.textContaining('400.0'), findsOneWidget);
          expect(await db.select(db.mealItems).get(), isEmpty);
          await tester.ensureVisible(confirm);
          await tester.tap(confirm);
          // The second event reaches the same button before a frame swaps it
          // for its busy rendering. The save itself must reject the duplicate.
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          final meal = await db.select(db.meals).getSingle();
          expect(meal.type, 'lunch');
          expect(meal.dayKey, '2026-11-27');
          final item = await db.select(db.mealItems).getSingle();
          expect(item.mealId, meal.id);
          checkPortion(item);
          final revised = navigator.currentState!.push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => RecipeDiaryConfirmationPage(
                saved: loaded,
                initialDate: day,
                initialMealType: 'lunch',
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('recipe-use-grams')));
          await tester.pumpAndSettle();
          await tester.enterText(grams, '٤٥٠');
          await tester.pump();
          expect(find.textContaining('37.5%'), findsOneWidget);
          final page = find.byType(RecipeDiaryConfirmationPage);
          final pageContext = tester.element(page);
          final backTooltip = MaterialLocalizations.of(
            pageContext,
          ).backButtonTooltip;
          expect(backTooltip, 'رجوع');
          final localizedBackButton = find.byTooltip(backTooltip);
          expect(localizedBackButton, findsOneWidget);
          final backButtonWidgets = tester
              .widgetList<Widget>(
                find.ancestor(
                  of: localizedBackButton,
                  matching: find.byType(IconButton),
                ),
              )
              .whereType<IconButton>()
              .where((button) => button.runtimeType == IconButton)
              .toList();
          expect(backButtonWidgets, hasLength(1));
          expect(backButtonWidgets.single.onPressed, isNotNull);
          await tester.tap(localizedBackButton);
          await tester.pumpAndSettle();
          expect(await revised, isNull);
          expect(await db.select(db.mealItems).getSingle(), item);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          await tester.runAsync(db.close);
        }
      },
    );
  }

  test(
    'file-backed diary reopens with original gram basis after a recipe edit',
    () async {
      final temp = await Directory.systemTemp.createTemp('bil-weighed-recipe-');
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/recipe.sqlite');
      AppDatabase open() => AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: 'test-recipe-owner',
      );
      final first = open();
      try {
        final repo = TrustedRecipeRepository(PreferencesRepository(first));
        final saved = await repo.saveReviewed(recipe(weight: 1200));
        final service = TrustedRecipeDiaryService(
          FoodRepository(first),
          MealRepository(first),
        );
        await expectLater(
          service.addWeighedPortion(
            saved: saved,
            date: day,
            mealType: 'lunch',
            grams: 300,
            isCurrent: () => false,
          ),
          throwsA(isA<CoachMealConflict>()),
        );
        expect(await first.select(first.mealItems).get(), isEmpty);
        await service.addWeighedPortion(
          saved: saved,
          date: day,
          mealType: 'lunch',
          grams: 300,
          isCurrent: () => true,
        );
        await repo.replaceReviewed(
          saved.id,
          recipe(weight: 800, calories: 800),
        );
      } finally {
        await first.close();
      }
      final reopened = open();
      try {
        expect(
          (await TrustedRecipeRepository(
            PreferencesRepository(reopened),
          ).load()).single.recipe.cookedWeightGrams,
          800,
        );
        final meals = MealRepository(reopened);
        final old =
            (await meals.watchMealsForDate(day).first).single.items.single;
        checkPortion(old);
        await meals.updateMealItem(id: old.id, quantity: 150);
        checkPortion(await meals.getMealItem(old.id), grams: 150);
      } finally {
        await reopened.close();
      }
    },
  );
}
