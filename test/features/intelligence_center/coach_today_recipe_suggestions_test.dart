import 'dart:convert';

import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/coach_context_snapshot.dart';
import 'package:body_intelligence_log/features/intelligence_center/presentation/coach_today_recipe_copy.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/coach_today_recipe_suggestions.dart';
import 'package:body_intelligence_log/features/meal_planner/domain/meal_plan.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, num> _remaining(int calories, int protein, int carbs, int fat) => {
  'caloriesKcal': calories,
  'proteinG': protein,
  'carbsG': carbs,
  'fatG': fat,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all production locales have suggestion states and actions', () {
    expect(
      CoachTodayRecipeCopy.localized.keys.toSet(),
      BilLocalePolicy.productionTags,
    );
    for (final locale in BilLocalePolicy.productionTags) {
      expect(
        CoachTodayRecipeCopy.localized[locale],
        hasLength(CoachTodayRecipeLabel.values.length),
      );
      for (final label in CoachTodayRecipeLabel.values) {
        final copy = CoachTodayRecipeCopy.text(label, locale);
        expect(copy, isNotEmpty);
        if (locale != 'en') {
          expect(copy, isNot(CoachTodayRecipeCopy.text(label, 'en')));
        }
      }
    }
  });

  test('only the matching saved week supplies at-home markers', () {
    final stored = jsonEncode({
      'week': 'one',
      'items': [
        'release:red%20lentils:record:dry',
        'release:red%20lentils:record:dry',
        'legacy-onion',
      ],
    });
    expect(coachTodayPantryIngredients('one', stored), {'red lentils'});
    expect(coachTodayPantryIngredients('two', stored), isEmpty);
    expect(coachTodayPantryIngredients(null, stored), isEmpty);
  });

  test('no known allowance yields no suggestions and never guesses', () async {
    final search = CoachTodayRecipeSuggestions(RecipeReleaseRepository());
    for (final remaining in [null, _remaining(0, 20, 30, 10)]) {
      expect(
        await search.find(
          remaining: remaining,
          includeMacros: true,
          dietary: const DietaryPreferences(),
          preferences: const MealPlanPreferences(),
          isCurrent: () => fail('No catalog work with no calorie allowance'),
        ),
        isEmpty,
      );
    }
  });

  test(
    'the same verified catalog reranks after calorie and macro intake',
    () async {
      final repository = RecipeReleaseRepository();
      final search = CoachTodayRecipeSuggestions(repository);
      final before = await search.find(
        remaining: _remaining(650, 45, 60, 22),
        includeMacros: true,
        dietary: const DietaryPreferences(),
        preferences: const MealPlanPreferences(),
      );
      final after = await search.find(
        remaining: _remaining(240, 11, 20, 7),
        includeMacros: true,
        dietary: const DietaryPreferences(),
        preferences: const MealPlanPreferences(),
      );
      expect(before, hasLength(greaterThan(3)));
      expect(after, hasLength(greaterThan(3)));
      expect(after.first.summary.id, isNot(before.first.summary.id));
      for (final candidate in after.take(3)) {
        final detail = await repository.loadDetail(candidate.summary);
        final source = detail.record['nutrition'] as Map;
        expect(
          source['perServing'],
          containsPair('kcal', candidate.nutrition['kcal']),
        );
        expect(
          candidate.nutrition,
          containsPair('kcal', lessThanOrEqualTo(240)),
        );
        expect(
          candidate.nutrition.keys,
          containsAll(['proteinG', 'carbohydrateG', 'fatG']),
        );
      }
    },
  );

  test(
    'checks known allergens, exclusions, preparation time and recipe budget',
    () async {
      final repository = RecipeReleaseRepository();
      final search = CoachTodayRecipeSuggestions(repository);
      const dietary = DietaryPreferences(
        allergens: {DietaryAllergen.milk},
        excludedIngredients: {'rice'},
      );
      final options = await search.find(
        remaining: _remaining(700, 40, 60, 24),
        includeMacros: true,
        dietary: dietary,
        preferences: const MealPlanPreferences(
          budget: MealPlanBudget.value,
          maxMinutes: 20,
        ),
      );
      expect(options, isNotEmpty);
      expect(
        options.map((row) => row.summary.id),
        isNot(contains('egyptian-koshari')),
      );
      for (final option in options.take(3)) {
        final detail = await repository.loadDetail(option.summary);
        expect(detail.dietaryEvidence.complete, isTrue);
        expect(detail.dietaryEvidence.allows(dietary), isTrue);
        expect(detail.record['budgetTier'], 'low');
        expect(option.summary.totalMinutes, lessThanOrEqualTo(20));
      }
    },
  );

  test('retired visits do not receive a partial ranking', () async {
    final search = CoachTodayRecipeSuggestions(RecipeReleaseRepository());
    var calls = 0;
    expect(
      await search.find(
        remaining: _remaining(700, 40, 60, 24),
        includeMacros: true,
        dietary: const DietaryPreferences(),
        preferences: const MealPlanPreferences(),
        isCurrent: () => calls++ < 4,
      ),
      isEmpty,
    );
    expect(calls, 5);
  });

  test(
    'Free suggestions use known calories independently of all macros',
    () async {
      const day = '2026-09-09';
      final snapshot = CoachContextSnapshot(
        generatedAt: DateTime.parse(day),
        diaryDayKey: day,
        profile: const {},
        weights: const [],
        nutritionDays: const [
          CoachNutritionDay(
            day: day,
            meals: [],
            calories: 400,
            protein: 0,
            carbs: 0,
            fat: 0,
            sodium: 0,
            knownTotals: {'caloriesKcal'},
          ),
        ],
        waterHistory: const [],
        computedHealth: const {
          'dailyTargets': {'caloriesKcal': 1050},
        },
      );
      final remaining = coachTodayRecipeRemaining(
        snapshot,
        day,
        includeMacros: false,
      );
      expect(remaining, {'caloriesKcal': 650});
      expect(
        coachTodayRecipeRemaining(snapshot, day, includeMacros: true),
        isNull,
      );
      final search = CoachTodayRecipeSuggestions(RecipeReleaseRepository());
      final known = await search.find(
        remaining: remaining,
        includeMacros: false,
        dietary: const DietaryPreferences(),
        preferences: const MealPlanPreferences(),
      );
      final hidden = await search.find(
        remaining: _remaining(650, 180, 0, 0),
        includeMacros: false,
        dietary: const DietaryPreferences(),
        preferences: const MealPlanPreferences(diet: MealPlanDiet.highProtein),
      );
      expect(known, hasLength(greaterThan(3)));
      expect(
        hidden.map((entry) => entry.summary.id),
        known.map((entry) => entry.summary.id),
      );
      expect(
        hidden.every((entry) => entry.nutrition.keys.single == 'kcal'),
        isTrue,
      );
    },
  );
}
