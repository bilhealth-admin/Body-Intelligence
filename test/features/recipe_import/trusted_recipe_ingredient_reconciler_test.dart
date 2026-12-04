import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/recipe_import/domain/trusted_recipe.dart';
import 'package:body_intelligence_log/features/recipe_import/services/trusted_recipe_ingredient_reconciler.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_nutrition_calculator.dart';
import 'package:body_intelligence_log/features/recipe_import/services/trusted_recipe_diary_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'case 84 preserves the raw ingredient basis and applies cooked yield once',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final foods = FoodRepository(database);
      final authority = FoodRuntimeSearchAuthority(
        foods,
        catalogResolver: () async => UsdaCoreCatalogRepository.open(
          'assets/catalogs/bil_food_core.sqlite',
        ),
      );
      final rawBreast = (await authority.findExact('usda:171077'))!;
      final roastedBreast = (await authority.findExact('usda:171477'))!;
      expect(rawBreast.calories, 120);
      expect(roastedBreast.calories, 165);
      final reconciler = TrustedRecipeIngredientReconciler(
        authority,
        localeTag: 'ar',
      );
      TrustedRecipeDraft draft(
        String source, {
        String ingredient = 'صدر الدجاج النيئ',
        TrustedRecipeNutrition? nutrition,
      }) => TrustedRecipeDraft(
        name: 'دجاج بالفرن',
        servings: 2,
        cookedWeightGrams: 160,
        prepMinutes: 10,
        cookMinutes: 20,
        ingredients: [
          TrustedRecipeIngredient(
            name: ingredient,
            quantity: 180,
            unit: 'g',
            sourceRecordId: source,
          ),
        ],
        steps: const ['اشوِ الدجاج.'],
        sourceUrl: null,
        nutrition: nutrition,
      );

      final incorrect = draft(roastedBreast.uuid);
      final rejected = await reconciler.reconcile(incorrect);
      expect(rejected.single.status, IngredientMatchStatus.preparationMismatch);
      expect(rejected.single.food, isNull);
      expect(RecipeNutritionCalculator.calculate(incorrect, rejected), isNull);
      final inverse = await reconciler.reconcile(
        draft(rawBreast.uuid, ingredient: 'صدر دجاج مشوي'),
      );
      expect(inverse.single.status, IngredientMatchStatus.preparationMismatch);

      final correct = draft(rawBreast.uuid);
      final accepted = await reconciler.reconcile(correct);
      expect(accepted.single.foodId, rawBreast.id);
      final nutrition = RecipeNutritionCalculator.calculate(correct, accepted)!;
      expect(nutrition.caloriesKcal, closeTo(108, 1e-8));
      expect(nutrition.proteinG, closeTo(20.25, 1e-8));
      final meals = MealRepository(database);
      await TrustedRecipeDiaryService(foods, meals).addWeighedRecipe(
        recipe: draft(rawBreast.uuid, nutrition: nutrition),
        date: DateTime(2026, 11, 27),
        mealType: 'lunch',
        grams: 40,
        isCurrent: () => true,
      );
      final logged = await database.select(database.mealItems).getSingle();
      expect(logged.servingSizeSnapshot, 160);
      expect(logged.quantity, 40);
      expect(logged.calories, closeTo(54, 1e-8));
      expect(logged.protein, closeTo(10.125, 1e-8));
      expect(logged.foodEvidenceJson, isNotNull);
    },
  );

  test('only one normalized exact local food becomes an exact match', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final foods = FoodRepository(database);
    await foods.addFood(
      name: 'Brown rice',
      category: 'grain',
      calories: 100,
      protein: 2,
      carbs: 22,
      fats: 1,
      servingSize: 100,
      servingUnit: 'g',
    );
    final authority = FoodRuntimeSearchAuthority(
      foods,
      catalogResolver: () async => null,
    );
    final reconciler = TrustedRecipeIngredientReconciler(authority);
    const recipe = TrustedRecipeDraft(
      name: 'Bowl',
      servings: 1,
      prepMinutes: 1,
      cookMinutes: 1,
      ingredients: [
        TrustedRecipeIngredient(
          name: ' brown  rice ',
          quantity: 100,
          unit: 'g',
        ),
      ],
      steps: ['Cook.'],
      sourceUrl: null,
    );
    final result = await reconciler.reconcile(recipe);
    expect(result.single.status, IngredientMatchStatus.exact);
    expect(result.single.foodName, 'Brown rice');
    final pasted = await reconciler.reconcile(
      recipe,
      requireExplicitSources: {0},
    );
    expect(pasted.single.status, IngredientMatchStatus.missing);
    expect(pasted.single.food, isNull);
  });

  test('reviewed Arabic alias resolves one exact recipe ingredient', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final foods = FoodRepository(database);
    final id = await foods.addFood(
      name: 'Yogurt',
      category: 'dairy',
      calories: 59,
      protein: 10,
      carbs: 4,
      fats: 0,
      servingSize: 100,
      servingUnit: 'g',
    );
    final authority = FoodRuntimeSearchAuthority(
      foods,
      catalogResolver: () async => null,
    );
    final result =
        await TrustedRecipeIngredientReconciler(
          authority,
          localeTag: 'ar',
        ).reconcile(
          const TrustedRecipeDraft(
            name: 'Breakfast bowl',
            servings: 1,
            prepMinutes: 1,
            cookMinutes: 1,
            ingredients: [
              TrustedRecipeIngredient(name: 'زبادي', quantity: 100, unit: 'g'),
            ],
            steps: ['Mix.'],
            sourceUrl: null,
          ),
        );
    expect(result.single.status, IngredientMatchStatus.exact);
    expect(result.single.foodId, id);
  });

  test('multiple normalized exact foods remain ambiguous', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final foods = FoodRepository(database);
    for (var index = 0; index < 2; index++) {
      await foods.addFood(
        name: 'Chickpeas',
        category: 'legume-$index',
        calories: 164,
        protein: 8.9,
        carbs: 27.4,
        fats: 2.6,
        servingSize: 100,
        servingUnit: 'g',
      );
    }
    final authority = FoodRuntimeSearchAuthority(
      foods,
      catalogResolver: () async => null,
    );
    final result = await TrustedRecipeIngredientReconciler(authority).reconcile(
      const TrustedRecipeDraft(
        name: 'Bowl',
        servings: 1,
        prepMinutes: 1,
        cookMinutes: 1,
        ingredients: [
          TrustedRecipeIngredient(name: 'chickpeas', quantity: 100, unit: 'g'),
        ],
        steps: ['Mix.'],
        sourceUrl: null,
      ),
    );
    expect(result.single.status, IngredientMatchStatus.ambiguous);
    expect(result.single.foodId, isNull);
  });

  test('an ingredient with no local authority match remains missing', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final authority = FoodRuntimeSearchAuthority(
      FoodRepository(database),
      catalogResolver: () async => null,
    );
    final result = await TrustedRecipeIngredientReconciler(authority).reconcile(
      const TrustedRecipeDraft(
        name: 'Unknown bowl',
        servings: 1,
        prepMinutes: 1,
        cookMinutes: 1,
        ingredients: [
          TrustedRecipeIngredient(
            name: 'unlisted ingredient',
            quantity: 1,
            unit: 'piece',
          ),
        ],
        steps: ['Review.'],
        sourceUrl: null,
      ),
    );
    expect(result.single.status, IngredientMatchStatus.missing);
    expect(result.single.foodId, isNull);
  });
}
