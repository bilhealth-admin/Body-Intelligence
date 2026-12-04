import 'dart:convert';
import 'dart:math' as math;

import '../../meal_planner/domain/meal_plan.dart';
import '../../nutrition/domain/dietary_preferences.dart';
import '../../recipe_import/domain/recipe_ingredient_evidence.dart';
import '../../smart_plan/services/bil_smart_plan_catalog.dart';
import '../../wellness/repositories/recipe_release_repository.dart';
import '../domain/coach_context_snapshot.dart';

final class CoachTodayRecipeSuggestion {
  const CoachTodayRecipeSuggestion({
    required this.summary,
    required this.nutrition,
    required this.ingredientsAtHome,
  });

  final RecipeCatalogSummary summary;
  final Map<String, double> nutrition;
  final Set<String> ingredientsAtHome;
}

/// Planner markers are scoped to the exact stored week. They show ingredient
/// availability, not quantity or evidence that a serving can be made.
Set<String> coachTodayPantryIngredients(String? week, String? storedPantry) {
  if (week == null || storedPantry == null) return const {};
  final data = jsonDecode(storedPantry);
  if (data is! Map || data['week'] != week || data['items'] is! List) {
    return const {};
  }
  return Set.unmodifiable({
    for (final item in (data['items'] as List).whereType<String>())
      if (item.startsWith('release:') && item.split(':').length == 4)
        Uri.decodeComponent(item.split(':')[1]),
  });
}

Map<String, num>? coachTodayRecipeRemaining(
  CoachContextSnapshot snapshot,
  String day, {
  required bool includeMacros,
}) {
  if (snapshot.diaryDayKey != day) return null;
  if (includeMacros) {
    return snapshot.nutritionRemainingForDiaryDay(DateTime.parse(day));
  }
  final consumed = snapshot.nutritionDays
      .where((entry) => entry.day == day)
      .firstOrNull
      ?.knownCalories;
  final dailyTargets = snapshot.computedHealth['dailyTargets'];
  final goal = dailyTargets is Map ? dailyTargets['caloriesKcal'] : null;
  if (consumed == null || goal is! num || !goal.isFinite || goal < 0) {
    return null;
  }
  return {'caloriesKcal': math.max(0, goal - consumed)};
}

/// Use the verified release details and the existing SmartPlan diet and
/// nutrition checks. No model call or diary write belongs in this selection.
final class CoachTodayRecipeSuggestions {
  const CoachTodayRecipeSuggestions(this.repository);

  final RecipeReleaseRepository repository;

  Future<List<CoachTodayRecipeSuggestion>> find({
    required Map<String, num>? remaining,
    required DietaryPreferences dietary,
    required MealPlanPreferences preferences,
    required bool includeMacros,
    Set<String> atHome = const {},
    bool Function()? isCurrent,
  }) async {
    final calories = remaining?['caloriesKcal'];
    if (remaining == null ||
        calories == null ||
        !calories.isFinite ||
        calories <= 0) {
      return const [];
    }
    const planner = BilSmartPlanCatalog();
    final style = !includeMacros && preferences.diet == MealPlanDiet.highProtein
        ? null
        : preferences.diet;
    final ranked = <({CoachTodayRecipeSuggestion suggestion, double fit})>[];
    for (final summary in await repository.loadIndex()) {
      if (isCurrent?.call() == false) return const [];
      if (summary.totalMinutes > preferences.maxMinutes ||
          !summary.isCompatibleWith(dietary)) {
        continue;
      }
      final detail = await repository.loadDetail(summary);
      if (!planner.allowsRecipeDetail(detail, dietary, style: style) ||
          (preferences.budget == MealPlanBudget.value &&
              detail.record['budgetTier'] != 'low')) {
        continue;
      }
      final facts = includeMacros
          ? planner.sourcedNutrition(detail)
          : _verifiedRecipeCalories(detail);
      final energy = facts?['kcal'];
      if (facts == null || energy == null || energy <= 0 || energy > calories) {
        continue;
      }
      final ingredients = (detail.record['ingredients'] as List)
          .whereType<Map>()
          .map((item) => item['itemId'])
          .whereType<String>()
          .toSet();
      final home = Set<String>.unmodifiable(ingredients.where(atHome.contains));
      final suggestion = CoachTodayRecipeSuggestion(
        summary: summary,
        nutrition: facts,
        ingredientsAtHome: home,
      );
      // A known pantry match can narrow a close comparison. Missing markers
      // are not proof that an ingredient is absent or that its amount suffices.
      final pantryFit = home.length / math.max(ingredients.length, 1);
      ranked.add((
        suggestion: suggestion,
        fit: _fit(facts, remaining) - .15 * pantryFit,
      ));
    }
    ranked.sort((a, b) {
      final fit = a.fit.compareTo(b.fit);
      if (fit != 0) return fit;
      final left = a.suggestion;
      final right = b.suggestion;
      final availability = right.ingredientsAtHome.length.compareTo(
        left.ingredientsAtHome.length,
      );
      return availability != 0
          ? availability
          : left.summary.id.compareTo(right.summary.id);
    });
    return List.unmodifiable(ranked.map((row) => row.suggestion));
  }

  static Map<String, double>? _verifiedRecipeCalories(
    RecipeCatalogDetail detail,
  ) {
    if (RecipeIngredientEvidence.recordNeedsReview(detail.record)) return null;
    final nutrition = detail.record['nutrition'];
    if (nutrition is! Map ||
        nutrition['sourceRefs'] is! List ||
        (nutrition['sourceRefs'] as List).isEmpty) {
      return null;
    }
    final serving = nutrition['perServing'];
    final calories = serving is Map ? serving['kcal'] : null;
    return calories is num && calories.isFinite && calories > 0
        ? Map<String, double>.unmodifiable({'kcal': calories.toDouble()})
        : null;
  }

  static double _fit(Map<String, double> facts, Map<String, num> remaining) {
    double distance(String fact, String remainder, double scale) {
      final goal = remaining[remainder];
      final value = facts[fact];
      if (value == null || goal == null || !goal.isFinite || goal < 0) return 0;
      final delta = value - goal;
      return delta.abs() * (delta > 0 ? 2 : 1) / math.max(scale, goal);
    }

    return distance('kcal', 'caloriesKcal', 100) +
        distance('proteinG', 'proteinG', 10) +
        distance('carbohydrateG', 'carbsG', 15) +
        distance('fatG', 'fatG', 8);
  }
}
