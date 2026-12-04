part of 'released_meal_plan.dart';

enum PlannerPantryUnit { g, kg, ml, l, piece }

/// User-confirmed availability. A missing amount never implies one serving.
final class PlannerPantryEntry {
  const PlannerPantryEntry(this.name, {this.amount, this.unit});

  final String name;
  final double? amount;
  final PlannerPantryUnit? unit;

  String get nameKey => FoodSearchNormalizer.normalize(name);

  double? get compatibleGrams {
    final entered = amount;
    if (entered == null || !entered.isFinite || entered <= 0) return null;
    return switch (unit) {
      PlannerPantryUnit.g => entered,
      PlannerPantryUnit.kg when (entered * 1000).isFinite => entered * 1000,
      _ => null,
    };
  }
}

final class PlannerPantryMatch {
  const PlannerPantryMatch({
    required this.detail,
    required this.servings,
    required this.atHome,
    required this.verifyAmount,
    required this.toBuy,
  });

  final RecipeCatalogDetail detail;
  final int servings;
  final List<PlannerGroceryItem> atHome;
  final List<PlannerGroceryItem> verifyAmount;
  final List<PlannerGroceryItem> toBuy;

  bool get hasEnoughOfEveryIngredient =>
      atHome.isNotEmpty && verifyAmount.isEmpty && toBuy.isEmpty;

  int get overlappingIngredients => atHome.length + verifyAmount.length;

  int get recipeIngredients =>
      atHome.length +
      verifyAmount.length +
      toBuy.where((item) => !atHome.any((have) => have.key == item.key)).length;

  static PlannerPantryMatch review(
    RecipeCatalogDetail detail,
    List<PlannerPantryEntry> confirmed, {
    required int servings,
    required String locale,
  }) {
    final groceries = releasedRecipeGroceries(detail, servings, locale);
    final atHome = <PlannerGroceryItem>[];
    final verifyAmount = <PlannerGroceryItem>[];
    final toBuy = <PlannerGroceryItem>[];
    final aliases = {
      for (final item in groceries)
        item.key: {
          FoodSearchNormalizer.normalize(item.ingredientId!),
          FoodSearchNormalizer.normalize(item.title),
        },
    };
    for (final item in groceries) {
      final typed = confirmed
          .where((entry) => aliases[item.key]!.contains(entry.nameKey))
          .toList(growable: false);
      if (typed.isEmpty) {
        toBuy.add(item);
        continue;
      }
      final ambiguous = typed.any(
        (entry) =>
            aliases.values
                .where((keys) => keys.contains(entry.nameKey))
                .length >
            1,
      );
      if (ambiguous || typed.any((entry) => entry.compatibleGrams == null)) {
        verifyAmount.add(item);
        continue;
      }
      // Repeated lines might describe the same pack. Do not add them together.
      final grams = typed.map((entry) => entry.compatibleGrams!).reduce(max);
      atHome.add(item.withAmount(min(item.amount, grams)));
      if (grams < item.amount) toBuy.add(item.withAmount(item.amount - grams));
    }
    return PlannerPantryMatch(
      detail: detail,
      servings: servings,
      atHome: List.unmodifiable(atHome),
      verifyAmount: List.unmodifiable(verifyAmount),
      toBuy: List.unmodifiable(toBuy),
    );
  }
}

extension ReleasedMealPlanPantry on ReleasedMealPlanCatalog {
  Future<List<PlannerPantryMatch>> matchConfirmedIngredients(
    List<PlannerPantryEntry> entries, {
    required MealPlanPreferences preferences,
    required DietaryPreferences dietary,
    required String locale,
  }) async {
    final confirmed = entries.where((row) => row.nameKey.isNotEmpty).toList();
    if (confirmed.isEmpty) return const [];
    final typed = confirmed.map((row) => row.nameKey).toSet();
    final matchesName = <String, bool>{};
    final shortlist =
        <({RecipeCatalogSummary recipe, int hits, bool canBeComplete})>[];
    for (final row in await repository.loadIndex()) {
      if (!_allowsSummary(row, preferences, dietary)) continue;
      var hits = 0;
      final names = row.dietaryEvidence.ingredientNames;
      for (var index = 0; index < names.length; index += 2) {
        final id = names[index];
        if (matchesName.putIfAbsent(
          id,
          () =>
              typed.contains(FoodSearchNormalizer.normalize(id)) ||
              typed.contains(
                FoodSearchNormalizer.normalize(
                  RecipeContentLocalizer.ingredientName(id, locale),
                ),
              ),
        )) {
          hits++;
        }
      }
      if (hits > 0) {
        shortlist.add((
          recipe: row,
          hits: hits,
          canBeComplete: hits == names.length ~/ 2,
        ));
      }
    }
    shortlist.sort((a, b) {
      if (a.canBeComplete != b.canBeComplete) return a.canBeComplete ? -1 : 1;
      final score = b.hits.compareTo(a.hits);
      if (score != 0) return score;
      final time = a.recipe.totalMinutes.compareTo(b.recipe.totalMinutes);
      return time != 0 ? time : a.recipe.id.compareTo(b.recipe.id);
    });

    final matches = <PlannerPantryMatch>[];
    // The index identifies ingredients. Purchase quantities always come from
    // verified full records and the selected serving count.
    for (final candidate in shortlist) {
      if (!candidate.canBeComplete && matches.length >= 12) break;
      final detail = await repository.loadDetail(candidate.recipe);
      if (!_allowsDetail(detail, preferences, dietary)) continue;
      final match = PlannerPantryMatch.review(
        detail,
        confirmed,
        servings: preferences.servings,
        locale: locale,
      );
      if (match.overlappingIngredients > 0) matches.add(match);
    }
    matches.sort((a, b) {
      if (a.hasEnoughOfEveryIngredient != b.hasEnoughOfEveryIngredient) {
        return a.hasEnoughOfEveryIngredient ? -1 : 1;
      }
      final coverage = (b.overlappingIngredients * a.recipeIngredients)
          .compareTo(a.overlappingIngredients * b.recipeIngredients);
      if (coverage != 0) return coverage;
      final missing = a.toBuy.length.compareTo(b.toBuy.length);
      if (missing != 0) return missing;
      return a.detail.summary.id.compareTo(b.detail.summary.id);
    });
    return List.unmodifiable(matches.take(3));
  }
}
