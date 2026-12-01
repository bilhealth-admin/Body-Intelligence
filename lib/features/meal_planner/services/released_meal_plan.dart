import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../nutrition/domain/dietary_preferences.dart';
import '../../recipe_import/domain/recipe_ingredient_evidence.dart';
import '../../wellness/domain/recipe_content_localizer.dart';
import '../../wellness/repositories/recipe_release_repository.dart';
import '../domain/meal_plan.dart';
import 'meal_plan_engine.dart';

final releasedMealPlanCatalogProvider = Provider(
  (ref) => ReleasedMealPlanCatalog(RecipeReleaseRepository()),
);

/// The seven original identities are read by the legacy planner engine.
class ReleasedMealPlanCatalog {
  ReleasedMealPlanCatalog(this.repository);
  final RecipeReleaseRepository repository;

  Future<({WeeklyMealPlan plan, Map<String, RecipeCatalogDetail> details})>
  generate(
    MealPlanPreferences preferences,
    DietaryPreferences dietary, {
    required Set<String> previousIds,
  }) async {
    final index = await repository.loadIndex();
    final now = DateTime.now();
    final candidates =
        index.where((row) => _allowsSummary(row, preferences, dietary)).toList()
          ..shuffle(Random(now.microsecondsSinceEpoch));
    final selected = <String, RecipeCatalogDetail>{};
    for (final row in [
      ...candidates.where((row) => !previousIds.contains(row.id)),
      ...candidates.where((row) => previousIds.contains(row.id)),
    ]) {
      final detail = await repository.loadDetail(row);
      if (!_allowsDetail(detail, preferences, dietary)) continue;
      selected[row.id] = detail;
      if (selected.length == 7) break;
    }
    final accepted = selected.values.toList(growable: false);
    return (
      plan: WeeklyMealPlan(
        createdAt: now,
        meals: [
          if (accepted.isNotEmpty)
            for (var day = 0; day < 7; day++)
              PlannedMeal(
                day: day,
                recipeId: accepted[day % accepted.length].summary.id,
                releaseFingerprint:
                    accepted[day % accepted.length].summary.fingerprint,
              ),
        ],
      ),
      details: selected,
    );
  }

  Future<RecipeCatalogDetail?> findAlternative(
    MealPlanPreferences preferences,
    DietaryPreferences dietary, {
    required PlannedMeal replaced,
    required Set<String> excludedIds,
  }) async {
    final index = await repository.loadIndex();
    final existing = index
        .where((row) => row.id == replaced.recipeId)
        .firstOrNull;
    final legacyType = recipeById(replaced.recipeId)?.meal.toLowerCase();
    final mealTypes =
        existing?.mealTypes ??
        (legacyType == null ? const <String>[] : [legacyType]);
    for (final row in index) {
      if (excludedIds.contains(row.id) ||
          (mealTypes.isNotEmpty && !row.mealTypes.any(mealTypes.contains)) ||
          !_allowsSummary(row, preferences, dietary)) {
        continue;
      }
      final detail = await repository.loadDetail(row);
      if (_allowsDetail(detail, preferences, dietary)) return detail;
    }
    return null;
  }

  bool _allowsSummary(
    RecipeCatalogSummary row,
    MealPlanPreferences preferences,
    DietaryPreferences dietary,
  ) =>
      row.totalMinutes <= preferences.maxMinutes &&
      row.isCompatibleWith(dietary) &&
      (preferences.diet != MealPlanDiet.vegetarian ||
          row.dietaryEvidence.dietTags.contains('vegetarian'));

  bool _allowsDetail(
    RecipeCatalogDetail detail,
    MealPlanPreferences preferences,
    DietaryPreferences dietary,
  ) {
    final evidence = detail.dietaryEvidence;
    return !RecipeIngredientEvidence.recordNeedsReview(detail.record) &&
        evidence.allows(dietary) &&
        (preferences.diet != MealPlanDiet.vegetarian ||
            evidence.dietTags.contains('vegetarian')) &&
        (preferences.diet != MealPlanDiet.highProtein ||
            evidence.highProtein) &&
        (preferences.budget != MealPlanBudget.value ||
            detail.record['budgetTier'] == 'low');
  }

  Future<Map<String, RecipeCatalogDetail>> reopen(
    WeeklyMealPlan? plan,
    DietaryPreferences dietary,
  ) async {
    final versions = {
      for (final meal in plan?.meals ?? const <PlannedMeal>[])
        if (meal.releaseFingerprint != null)
          meal.recipeId: meal.releaseFingerprint,
    };
    if (versions.isEmpty) return const {};
    final details = <String, RecipeCatalogDetail>{};
    for (final summary in await repository.loadIndex()) {
      if (versions[summary.id] != summary.fingerprint ||
          !summary.isCompatibleWith(dietary)) {
        continue;
      }
      final detail = await repository.loadDetail(summary);
      if (detail.dietaryEvidence.allows(dietary)) details[summary.id] = detail;
    }
    return details;
  }
}

enum PlannerGroceryStatus { needed, purchased, atHome }

enum PlannerGrocerySection {
  produce,
  grains,
  legumes,
  dairy,
  meatFish,
  other;

  // Use the source ingredient identity, so changing the display language
  // never moves the item. Unknown foods stay in Other.
  static final _matchers = <PlannerGrocerySection, RegExp>{
    produce: RegExp(
      r'\b(green beans|bell pepper|sweet pepper|edible podded peas|vegetables?|fruit|salad|artichoke|avocado|blueberries|broccoli|cabbage|carrot|celery|corn|cucumber|eggplant|figs|grape leaves|kale|leek|lemon|lime|mint|mushrooms?|okra|onion|parsley|peas|plantain|potato|spinach|squash|tomato(es)?|zucchini)\b',
    ),
    grains: RegExp(
      r'\b(barley|bread|bulgur|couscous|dough|flatbread|grain|hominy|oats?|pasta|pie crust|quinoa|rice|tortilla|wheat|wraps?)\b',
    ),
    legumes: RegExp(
      r'\b(beans|chickpeas|edamame|lentils|nuts|peanut|pigeon peas|seeds|split peas|tahini|tofu|walnuts)\b',
    ),
    dairy: RegExp(r'\b(cheese|eggs?|milk|yogurt)\b'),
    meatFish: RegExp(
      r'\b(anchovy|beef|carp|chicken|cod|fish|lamb|salmon|shrimp|snapper|trout|tuna|turkey)\b',
    ),
  };
  static PlannerGrocerySection forIngredient(String id) {
    final name = id.toLowerCase().replaceAll('-', ' ').split(' (').first;
    if (const {
      'corn tortilla',
      'split peas',
      'pigeon peas',
      'squash seeds',
      'tomato sauce',
    }.contains(name)) {
      return switch (name) {
        'corn tortilla' => grains,
        'tomato sauce' => other,
        _ => legumes,
      };
    }
    for (final entry in _matchers.entries) {
      if (entry.value.hasMatch(name)) return entry.key;
    }
    return other;
  }
}

class PlannerGroceryItem {
  const PlannerGroceryItem(
    this.key,
    this.title,
    this.amount, {
    this.grams = false,
    this.ingredientId,
  });
  final String key, title;
  final double amount;
  final bool grams;
  final String? ingredientId;
  PlannerGrocerySection get section =>
      PlannerGrocerySection.forIngredient(ingredientId ?? key);
}

List<PlannerGroceryItem> releasedGroceries(
  WeeklyMealPlan plan,
  int people,
  Map<String, RecipeCatalogDetail> details,
  String locale,
) {
  final items = <String, PlannerGroceryItem>{};
  for (final meal in plan.meals) {
    final detail = details[meal.recipeId];
    if (detail == null) continue;
    final baseServings = (detail.record['serving'] as Map)['count'] as num;
    for (final item in (detail.record['ingredients'] as List).cast<Map>()) {
      final id = item['itemId'] as String;
      final key = _ingredientKey(id, item);
      final grams = (item['grams'] as num).toDouble() * people / baseServings;
      items[key] = PlannerGroceryItem(
        key,
        RecipeContentLocalizer.ingredientName(id, locale),
        (items[key]?.amount ?? 0) + grams,
        grams: true,
        ingredientId: id,
      );
    }
  }
  return items.values.toList();
}

String _ingredientKey(String id, Map row) =>
    'release:${Uri.encodeComponent(id)}:${Uri.encodeComponent(row['recordId'] as String)}:${Uri.encodeComponent((row['sourcePreparation'] as String?) ?? '')}';
