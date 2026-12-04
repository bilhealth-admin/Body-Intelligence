import 'dart:convert';
import '../../nutrition/domain/unified_food.dart';

import 'package:crypto/crypto.dart';

/// The catalog measure accepted for one ingredient. Its grams are a saved
/// recipe quantity, never a conversion rule for unreviewed ingredients.
typedef ReviewedRecipeCup = ({
  String portionId,
  String catalogVersion,
  String definition,
  double cups,
  double gramsPerCup,
});

extension ReviewedRecipeCupValue on ReviewedRecipeCup {
  double get grams => cups * gramsPerCup;

  Map<String, Object?> toJson() => {
    'portionId': portionId,
    'catalogVersion': catalogVersion,
    'definition': definition,
    'cups': cups,
    'gramsPerCup': gramsPerCup,
  };
}

final class TrustedRecipeIngredient {
  const TrustedRecipeIngredient({
    required this.name,
    required this.quantity,
    required this.unit,
    this.sourceRecordId,
    this.reviewedCup,
  });

  final String name;
  final double quantity;
  final String unit;
  final String? sourceRecordId;
  final ReviewedRecipeCup? reviewedCup;

  Map<String, Object?> toJson() => {
    'name': name,
    'quantity': quantity,
    'unit': unit,
    if (sourceRecordId != null) 'sourceRecordId': sourceRecordId,
    if (reviewedCup != null) 'reviewedCup': reviewedCup!.toJson(),
  };
}

final class RecipeNutritionProvenance {
  const RecipeNutritionProvenance({
    required this.source,
    required this.recordId,
    required this.verifiedAt,
  });

  final String source;
  final String recordId;
  final DateTime verifiedAt;

  Map<String, Object?> toJson() => {
    'source': source,
    'recordId': recordId,
    'verifiedAt': verifiedAt.toUtc().toIso8601String(),
  };
}

final class TrustedRecipeNutrition {
  const TrustedRecipeNutrition({
    required this.caloriesKcal,
    required this.proteinG,
    required this.carbohydrateG,
    required this.fatG,
    required this.provenance,
    this.fiberG,
    this.sugarG,
    this.sodiumMg,
    this.potassiumMg,
    this.calciumMg,
    this.magnesiumMg,
    this.phosphorusMg,
    this.ironMg,
    this.vitaminCMg,
    this.additionalNutrients = const {},
  });

  final double caloriesKcal;
  final double proteinG;
  final double carbohydrateG;
  final double fatG;
  final Map<FoodNutrient, double?> additionalNutrients;
  final RecipeNutritionProvenance provenance;
  final double? fiberG,
      sugarG,
      sodiumMg,
      potassiumMg,
      calciumMg,
      magnesiumMg,
      phosphorusMg,
      ironMg,
      vitaminCMg;

  Map<String, Object?> toJson() => {
    'caloriesKcal': caloriesKcal,
    'proteinG': proteinG,
    'carbohydrateG': carbohydrateG,
    'fatG': fatG,
    'provenance': provenance.toJson(),
    if (fiberG != null) 'fiberG': fiberG,
    if (sugarG != null) 'sugarG': sugarG,
    if (sodiumMg != null) 'sodiumMg': sodiumMg,
    if (potassiumMg != null) 'potassiumMg': potassiumMg,
    if (calciumMg != null) 'calciumMg': calciumMg,
    if (magnesiumMg != null) 'magnesiumMg': magnesiumMg,
    if (phosphorusMg != null) 'phosphorusMg': phosphorusMg,
    if (ironMg != null) 'ironMg': ironMg,
    if (vitaminCMg != null) 'vitaminCMg': vitaminCMg,
    if (additionalNutrients.isNotEmpty)
      'additionalNutrients': {
        for (final entry in additionalNutrients.entries)
          entry.key.name: entry.value,
      },
  };
}

final class TrustedRecipeDraft {
  const TrustedRecipeDraft({
    required this.name,
    required this.servings,
    required this.prepMinutes,
    required this.cookMinutes,
    required this.ingredients,
    required this.steps,
    required this.sourceUrl,
    this.nutrition,
    this.cookedWeightGrams,
  });

  final String name;
  final int servings;
  final int prepMinutes;
  final int cookMinutes;
  final List<TrustedRecipeIngredient> ingredients;
  final List<String> steps;
  final Uri? sourceUrl;
  final TrustedRecipeNutrition? nutrition;

  /// Measured net weight of the entire cooked recipe, excluding its vessel.
  final double? cookedWeightGrams;

  double? servingsForGrams(double grams) {
    final weight = cookedWeightGrams;
    if (weight == null || !grams.isFinite || grams <= 0) return null;
    return grams / weight * servings;
  }

  int get totalMinutes => prepMinutes + cookMinutes;

  Map<String, Object?> toJson() => {
    'name': name,
    'servings': servings,
    if (cookedWeightGrams != null) 'cookedWeightGrams': cookedWeightGrams,
    'prepMinutes': prepMinutes,
    'cookMinutes': cookMinutes,
    'ingredients': ingredients.map((item) => item.toJson()).toList(),
    'steps': steps,
    if (sourceUrl != null) 'sourceUrl': sourceUrl.toString(),
    if (nutrition != null) 'nutrition': nutrition!.toJson(),
  };

  String get fingerprint {
    final canonical = jsonEncode({
      'name': name.trim().toLowerCase(),
      'servings': servings,
      if (cookedWeightGrams != null) 'cookedWeightGrams': cookedWeightGrams,
      'ingredients': [
        for (final item in ingredients)
          [
            item.name.trim().toLowerCase(),
            item.quantity,
            item.unit,
            item.sourceRecordId,
          ],
      ],
      'steps': steps.map((step) => step.trim().toLowerCase()).toList(),
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }
}

final class SavedTrustedRecipe {
  const SavedTrustedRecipe({
    required this.id,
    required this.savedAt,
    required this.recipe,
    this.importedAt,
  });

  final String id;
  final DateTime savedAt;
  final TrustedRecipeDraft recipe;

  /// When the user selected a recipe from a public page for review.
  final DateTime? importedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (importedAt case final date?)
      'importedAt': date.toUtc().toIso8601String(),
    'recipe': recipe.toJson(),
  };
}
