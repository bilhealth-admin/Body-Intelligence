import 'package:body_intelligence_log/features/meal_planner/domain/meal_plan.dart';
import 'package:body_intelligence_log/features/meal_planner/services/released_meal_plan.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repository = RecipeReleaseRepository();
  final catalog = ReleasedMealPlanCatalog(repository);
  test(
    'a dated plan generates only chosen days and round-trips the range',
    () async {
      final schedule = MealPlanSchedule(
        start: DateTime(2026, 12, 29),
        end: DateTime(2027, 1, 8),
        selectedDays: {10, 0, 3},
      );
      final generated = await catalog.generate(
        const MealPlanPreferences(),
        const DietaryPreferences(),
        previousIds: {},
        schedule: schedule,
      );
      final saved = WeeklyMealPlan.decode(generated.plan.encode());
      expect(saved.schedule?.end, DateTime(2027, 1, 8));
      expect(saved.schedule?.duration, 11);
      expect(saved.schedule?.orderedDays, [0, 3, 10]);
      expect(saved.meals.map(saved.dateFor), [
        DateTime(2026, 12, 29),
        DateTime(2027, 1),
        DateTime(2027, 1, 8),
      ]);
      expect(saved.meals.map((meal) => meal.recipeId).toSet(), hasLength(3));
    },
  );

  test(
    'two distinct weeks respect time, budget, vegetarian and milk exclusion; quantities use the actual source batch',
    () async {
      const preferences = MealPlanPreferences(
        diet: MealPlanDiet.vegetarian,
        budget: MealPlanBudget.value,
        maxMinutes: 45,
        servings: 3,
      );
      const dietary = DietaryPreferences(allergens: {DietaryAllergen.milk});
      final first = await catalog.generate(
        preferences,
        dietary,
        previousIds: {},
      );
      final second = await catalog.generate(
        preferences,
        dietary,
        previousIds: first.details.keys.toSet(),
      );
      expect(first.details.keys, hasLength(7));
      expect(second.details.keys, hasLength(7));
      expect(
        first.details.keys.toSet().intersection(second.details.keys.toSet()),
        isEmpty,
      );
      for (final detail in [
        ...first.details.values,
        ...second.details.values,
      ]) {
        expect(detail.summary.totalMinutes, lessThanOrEqualTo(45));
        expect(detail.record['budgetTier'], 'low');
        expect(detail.dietaryEvidence.complete, isTrue);
        expect(detail.dietaryEvidence.dietTags, contains('vegetarian'));
        expect(detail.dietaryEvidence.allergens, isNot(contains('milk')));
      }
      debugPrint(
        'Released recipe weeks with source-backed filters: ${first.details.keys.join(', ')} | ${second.details.keys.join(', ')}',
      );
      final plan = WeeklyMealPlan.decode(first.plan.encode());
      final reopened = await catalog.reopen(plan, dietary);
      expect(reopened.keys.toSet(), first.details.keys.toSet());
      final meal = plan.meals.first;
      final only = WeeklyMealPlan(createdAt: plan.createdAt, meals: [meal]);
      final detail = reopened[meal.recipeId]!;
      final supplied = (detail.record['ingredients'] as List).cast<Map>();
      final expected =
          supplied.fold<double>(
            0,
            (sum, row) => sum + (row['grams'] as num).toDouble(),
          ) *
          3 /
          ((detail.record['serving'] as Map)['count'] as num);
      final grocery = releasedGroceries(only, 3, reopened, 'ar');
      expect(
        grocery.fold<double>(0, (sum, row) => sum + row.amount),
        closeTo(expected, .00001),
      );
      expect(grocery.every((row) => row.grams), isTrue);
      expect(
        releasedGroceries(only, 6, reopened, 'en').map((row) => row.key),
        grocery.map((row) => row.key),
      );
      expect(
        releasedGroceries(only, 6, reopened, 'en').first.amount,
        closeTo(grocery.first.amount * 2, .00001),
      );
      final wrongVersion = WeeklyMealPlan(
        createdAt: plan.createdAt,
        meals: [
          PlannedMeal(
            day: 0,
            recipeId: meal.recipeId,
            releaseFingerprint: 'obsolete',
          ),
        ],
      );
      expect(await catalog.reopen(wrongVersion, dietary), isEmpty);
    },
  );

  test(
    'protein selection comes from each inspected released detail; no fallback relaxes impossible time',
    () async {
      final protein = await catalog.generate(
        const MealPlanPreferences(
          diet: MealPlanDiet.highProtein,
          maxMinutes: 45,
        ),
        const DietaryPreferences(),
        previousIds: {},
      );
      expect(protein.details, hasLength(7));
      expect(
        protein.details.values.every((r) => r.dietaryEvidence.highProtein),
        isTrue,
      );
      final noTime = await catalog.generate(
        const MealPlanPreferences(maxMinutes: 0),
        const DietaryPreferences(),
        previousIds: {},
      );
      expect(noTime.plan.meals, isEmpty);
    },
  );
}
