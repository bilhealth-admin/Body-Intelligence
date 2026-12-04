import 'package:body_intelligence_log/features/meal_planner/domain/meal_plan.dart';
import 'package:body_intelligence_log/features/meal_planner/services/released_meal_plan.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repository = RecipeReleaseRepository();
  final catalog = ReleasedMealPlanCatalog(repository);
  late RecipeCatalogDetail detail;

  setUpAll(() async {
    final summary = (await repository.loadIndex()).firstWhere(
      (row) => row.dietaryEvidence.ingredientNames.contains('onion'),
    );
    detail = await repository.loadDetail(summary);
  });

  test(
    'mass shortage uses verified grams, without double-counting repeated rows',
    () {
      final onion = releasedRecipeGroceries(
        detail,
        3,
        'en',
      ).singleWhere((row) => row.ingredientId == 'onion');
      final result = PlannerPantryMatch.review(
        detail,
        [
          PlannerPantryEntry(
            'onion',
            amount: onion.amount * .6,
            unit: PlannerPantryUnit.g,
          ),
          PlannerPantryEntry(
            'ONION',
            amount: onion.amount * .6 / 1000,
            unit: PlannerPantryUnit.kg,
          ),
        ],
        servings: 3,
        locale: 'en',
      );

      expect(result.atHome.single.amount, closeTo(onion.amount * .6, .00001));
      expect(
        result.toBuy.singleWhere((row) => row.key == onion.key).amount,
        closeTo(onion.amount * .4, .00001),
      );
      expect(result.verifyAmount, isEmpty);
      expect(result.hasEnoughOfEveryIngredient, isFalse);

      final enough = PlannerPantryMatch.review(
        detail,
        [
          for (final ingredient in releasedRecipeGroceries(detail, 3, 'en'))
            PlannerPantryEntry(
              ingredient.title,
              amount: ingredient.amount,
              unit: PlannerPantryUnit.g,
            ),
        ],
        servings: 3,
        locale: 'en',
      );
      expect(enough.hasEnoughOfEveryIngredient, isTrue);
    },
  );

  test(
    'unknown and volume measures remain to review, never assumed missing',
    () {
      for (final entry in [
        const PlannerPantryEntry('onion'),
        const PlannerPantryEntry(
          'onion',
          amount: 100,
          unit: PlannerPantryUnit.ml,
        ),
      ]) {
        final result = PlannerPantryMatch.review(
          detail,
          [entry],
          servings: 2,
          locale: 'en',
        );
        expect(result.atHome, isEmpty);
        expect(result.verifyAmount.single.ingredientId, 'onion');
        expect(
          result.toBuy.map((item) => item.ingredientId),
          isNot(contains('onion')),
        );
      }
    },
  );

  test(
    'finds released Arabic ingredient names and respects saved allergens',
    () async {
      const dietary = DietaryPreferences(allergens: {DietaryAllergen.milk});
      final found = await catalog.matchConfirmedIngredients(
        const [PlannerPantryEntry('بصل')],
        preferences: const MealPlanPreferences(maxMinutes: 45),
        dietary: dietary,
        locale: 'ar',
      );
      expect(found, hasLength(3));
      expect(
        found.map((match) => match.detail.summary.id).toSet(),
        hasLength(3),
      );
      for (final match in found) {
        expect(match.detail.summary.totalMinutes, lessThanOrEqualTo(45));
        expect(match.detail.dietaryEvidence.allergens, isNot(contains('milk')));
        expect(
          match.verifyAmount.map((item) => item.ingredientId),
          contains('onion'),
        );
        expect(match.toBuy, isNotEmpty);
      }
      expect(
        await catalog.matchConfirmedIngredients(
          const [PlannerPantryEntry('غير موجود في الكتالوج قطعا')],
          preferences: const MealPlanPreferences(),
          dietary: dietary,
          locale: 'ar',
        ),
        isEmpty,
      );
    },
  );
}
