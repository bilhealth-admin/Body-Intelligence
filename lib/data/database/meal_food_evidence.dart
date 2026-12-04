import 'vision_estimate_evidence.dart';
import 'unit_food_evidence.dart';
import 'recipe_serving_evidence.dart';
import 'stored_printed_label_nutrition.dart';

import '../../features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import '../../features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'app_database.dart';
import 'nutrient_evidence.dart';

enum MealFoodEvidenceState { legacy, valid, invalid }

enum MealNetCarbohydrateSource {
  visionEstimate,
  printedNet,
  derivedFromTotalAndFiber,
}

/// Validates the complete immutable basis and its compatibility projection.
/// An invalid modern snapshot is unavailable evidence, never a legacy fallback.
final class MealFoodEvidence {
  MealFoodEvidence._(
    this.item,
    this.state,
    this.portion, [
    this.recipe,
    this.unit,
    this.vision,
  ]) : _nutrients = portion?.nutrients;

  factory MealFoodEvidence.read(MealItem item, {String? ownerKey}) {
    final raw = item.foodEvidenceJson;
    if (raw == null) {
      if (item.foodSourceSnapshot == VisionFoodEvidence.source ||
          item.foodSourceSnapshot.startsWith('coach_food_v2:') ||
          item.foodSourceSnapshot.startsWith(UnitFoodEvidence.sourcePrefix) ||
          item.foodSourceSnapshot.startsWith(
            RecipeServingEvidence.sourcePrefix,
          )) {
        return MealFoodEvidence._(item, MealFoodEvidenceState.invalid, null);
      }
      return MealFoodEvidence._(item, MealFoodEvidenceState.legacy, null);
    }
    try {
      if (item.foodSourceSnapshot == VisionFoodEvidence.source) {
        final vision = VisionMealEvidence.decode(raw);
        final valid = vision.matchesMeal(item, expectedOwner: ownerKey);
        return MealFoodEvidence._(
          item,
          valid ? MealFoodEvidenceState.valid : MealFoodEvidenceState.invalid,
          null,
          null,
          null,
          valid ? vision : null,
        );
      }
      if (item.foodSourceSnapshot.startsWith(UnitFoodEvidence.sourcePrefix)) {
        final unit = UnitFoodEvidence.decode(raw);
        final expectedMask = TrackedNutrient.values.fold<int>(
          0,
          (mask, n) => unit.value(foodNutrient(n)) == null
              ? mask
              : mask | NutrientEvidenceMask.bit(n),
        );
        final matches =
            (ownerKey == null || unit.ownerKey == ownerKey) &&
            _near(item.quantity, unit.quantity) &&
            _near(item.servingSizeSnapshot, unit.basisQuantity) &&
            item.servingUnitSnapshot == unit.unit &&
            !item.foodVerifiedSnapshot &&
            item.foodSourceSnapshot == unit.sourceLabel &&
            item.nutrientEvidenceMask == expectedMask &&
            TrackedNutrient.values.every(
              (n) => _near(
                _legacyValue(item, n),
                unit.value(foodNutrient(n)) ?? 0,
              ),
            );
        return MealFoodEvidence._(
          item,
          matches ? MealFoodEvidenceState.valid : MealFoodEvidenceState.invalid,
          null,
          null,
          matches ? unit : null,
        );
      }
      if (item.foodSourceSnapshot.startsWith(
        RecipeServingEvidence.sourcePrefix,
      )) {
        final recipe = RecipeServingEvidence.decode(raw);
        final expectedMask = TrackedNutrient.values.fold<int>(
          0,
          (mask, nutrient) => recipe.value(foodNutrient(nutrient)) == null
              ? mask
              : mask | NutrientEvidenceMask.bit(nutrient),
        );
        final matches =
            (ownerKey == null || recipe.ownerKey == ownerKey) &&
            _near(item.quantity, recipe.servings) &&
            _near(item.servingSizeSnapshot, 1) &&
            item.servingUnitSnapshot == 'serving' &&
            !item.foodVerifiedSnapshot &&
            item.foodSourceSnapshot == recipe.sourceLabel &&
            item.nutrientEvidenceMask == expectedMask &&
            TrackedNutrient.values.every(
              (nutrient) => _near(
                _legacyValue(item, nutrient),
                recipe.value(foodNutrient(nutrient)) ?? 0,
              ),
            );
        return MealFoodEvidence._(
          item,
          matches ? MealFoodEvidenceState.valid : MealFoodEvidenceState.invalid,
          null,
          matches ? recipe : null,
        );
      }
      final portion = CoachFoodPortion.decodeFromStorage(raw);
      final sources = [
        portion.food.source,
        if (portion.quantity.evidence.conversion case final conversion?)
          conversion.source,
      ];
      if (ownerKey != null &&
          sources.any(
            (source) => source.ownerKey != null && source.ownerKey != ownerKey,
          )) {
        return MealFoodEvidence._(item, MealFoodEvidenceState.invalid, null);
      }
      final projected = projection(portion);
      final matches =
          _near(item.quantity, portion.quantity.grams) &&
          _near(item.servingSizeSnapshot, portion.food.basisGrams) &&
          item.servingUnitSnapshot == 'g' &&
          !item.foodVerifiedSnapshot &&
          item.foodSourceSnapshot == sourceLabel(portion) &&
          item.nutrientEvidenceMask == mask(portion) &&
          TrackedNutrient.values.every(
            (nutrient) =>
                _near(_legacyValue(item, nutrient), projected[nutrient] ?? 0),
          );
      return MealFoodEvidence._(
        item,
        matches ? MealFoodEvidenceState.valid : MealFoodEvidenceState.invalid,
        matches ? portion : null,
      );
    } on CoachFoodContractError {
      return MealFoodEvidence._(item, MealFoodEvidenceState.invalid, null);
    } on FormatException {
      return MealFoodEvidence._(item, MealFoodEvidenceState.invalid, null);
    }
  }

  final MealItem item;
  final MealFoodEvidenceState state;
  final CoachFoodPortion? portion;
  final RecipeServingEvidence? recipe;
  final UnitFoodEvidence? unit;
  final VisionMealEvidence? vision;

  late final ConfirmedPrintedLabelNutrition? confirmedPrintedLabel =
      _readConfirmedPrintedLabel();

  double? get directNetCarbohydrates =>
      vision != null ? vision!.netCarbohydrates : printedNetCarbohydrates;

  double? get printedNetCarbohydrates =>
      _scaledPrintedValue(confirmedPrintedLabel?.netCarbohydratesGrams);

  bool get hasPrintedCarbohydrateDeclaration =>
      confirmedPrintedLabel?.hasCarbohydrateDeclaration ?? false;

  /// Closed days with a printed qualification must capture the resulting
  /// amount, including an unknown amount. Corrupt evidence cannot become a
  /// legacy subtraction just because its label no longer decodes.
  bool get usesPrintedLabelNetSnapshot =>
      item.printedLabelNutritionJson != null &&
      (confirmedPrintedLabel == null ||
          hasPrintedCarbohydrateDeclaration ||
          confirmedPrintedLabel!.netCarbohydratesGrams != null);

  double? get carbohydratesExcludingFiber => _scaledPrintedValue(
    confirmedPrintedLabel?.declaredCarbohydratesExcludingFiberGrams(
      fiberGrams: _printedBasisFiber,
    ),
  );

  double? get printedPolyolsGrams =>
      _scaledPrintedValue(confirmedPrintedLabel?.polyolsGrams);

  double? get netCarbohydrates => netCarbohydrateObservation()?.grams;

  /// A declared fiber-exclusive quantity does not state any polyol treatment.
  /// Only the independently printed net, a Vision observation, or the existing
  /// derivation for genuinely legacy/normalized items defines semantic net.
  ({double grams, MealNetCarbohydrateSource source})?
  netCarbohydrateObservation({bool allowLegacyDerivation = true}) {
    if (!isValid) return null;
    if (vision case final estimate?) {
      final net = estimate.netCarbohydrates;
      return net == null
          ? null
          : (grams: net, source: MealNetCarbohydrateSource.visionEstimate);
    }
    if (printedNetCarbohydrates case final net?) {
      return (grams: net, source: MealNetCarbohydrateSource.printedNet);
    }
    if (usesPrintedLabelNetSnapshot || (!allowLegacyDerivation && !isModern)) {
      return null;
    }
    final carbs = value(TrackedNutrient.carbohydrates);
    final fiber = value(TrackedNutrient.fiber);
    if (carbs == null ||
        fiber == null ||
        (!allowLegacyDerivation && fiber > carbs)) {
      return null;
    }
    return (
      grams: (carbs - fiber).clamp(0, double.infinity).toDouble(),
      source: MealNetCarbohydrateSource.derivedFromTotalAndFiber,
    );
  }

  ConfirmedPrintedLabelNutrition? _readConfirmedPrintedLabel() {
    if (!isValid) return null;
    final label = StoredPrintedLabelNutrition.readMeal(item);
    if (label == null || label.declaredCarbohydratesGrams == null) return label;

    final scale = _printedScale;
    if (scale == null) return null;
    final expected = label.normalizedTotalCarbohydratesGrams(
      fiberGrams: _printedBasisFiber,
    );
    final stored = value(TrackedNutrient.carbohydrates);
    final matches = expected == null || stored == null
        ? expected == null && stored == null
        : _near(stored, expected * scale);
    return matches ? label : null;
  }

  double? get _printedScale {
    final scale = item.quantity / item.servingSizeSnapshot;
    return scale.isFinite && scale > 0 ? scale : null;
  }

  double? get _printedBasisFiber {
    if (portion case final basis?) {
      return basis.food.nutrients[FoodNutrient.fiber];
    }
    if (unit case final basis?) return basis.nutrients[FoodNutrient.fiber];
    final scale = _printedScale;
    final fiber = value(TrackedNutrient.fiber);
    return scale == null || fiber == null ? null : fiber / scale;
  }

  double? _scaledPrintedValue(double? printedAmount) {
    final scale = _printedScale;
    if (scale == null || printedAmount == null) return null;
    final amount = printedAmount * scale;
    return amount.isFinite ? amount : null;
  }

  String? get foodName =>
      vision?.food.estimate.name ??
      portion?.food.name ??
      recipe?.name ??
      unit?.name;
  final CoachFoodNutrients? _nutrients;

  bool get isModern => state != MealFoodEvidenceState.legacy;
  bool get isValid => state != MealFoodEvidenceState.invalid;

  double? value(TrackedNutrient nutrient) {
    if (state == MealFoodEvidenceState.invalid) return null;
    if (vision != null) return vision!.value(foodNutrient(nutrient));
    if (recipe != null) return recipe!.value(foodNutrient(nutrient));
    if (unit != null) return unit!.value(foodNutrient(nutrient));
    final modern = portion;
    if (modern != null) return _nutrients![foodNutrient(nutrient)];
    final raw = _legacyValue(item, nutrient);
    return raw.isFinite &&
            raw >= 0 &&
            NutrientEvidenceMask.isKnown(
              mask: item.nutrientEvidenceMask,
              source: item.foodSourceSnapshot,
              nutrient: nutrient,
              value: raw,
            )
        ? raw
        : null;
  }

  double? fullValue(FoodNutrient nutrient) {
    if (state == MealFoodEvidenceState.invalid) return null;
    if (vision != null) return vision!.value(nutrient);
    if (recipe != null) return recipe!.value(nutrient);
    if (unit != null) return unit!.value(nutrient);
    if (portion != null) return _nutrients![nutrient];
    for (final tracked in TrackedNutrient.values) {
      if (foodNutrient(tracked) == nutrient) return value(tracked);
    }
    // Legacy MealItems never captured iron or vitamin C. Today's Food is not
    // evidence for a historical item, even when its current value is nonzero.
    return null;
  }

  Map<TrackedNutrient, double?> get values => Map.unmodifiable({
    for (final nutrient in TrackedNutrient.values) nutrient: value(nutrient),
  });

  static String sourceLabel(CoachFoodPortion portion) =>
      'coach_food_v2:${portion.food.source.kind.wireName}';

  static int mask(CoachFoodPortion portion) => TrackedNutrient.values.fold(
    0,
    (result, nutrient) => portion.nutrients[foodNutrient(nutrient)] == null
        ? result
        : result | NutrientEvidenceMask.bit(nutrient),
  );

  static Map<TrackedNutrient, double?> projection(CoachFoodPortion portion) => {
    for (final nutrient in TrackedNutrient.values)
      nutrient: portion.nutrients[foodNutrient(nutrient)],
  };

  static FoodNutrient foodNutrient(TrackedNutrient nutrient) =>
      switch (nutrient) {
        TrackedNutrient.calories => FoodNutrient.calories,
        TrackedNutrient.protein => FoodNutrient.protein,
        TrackedNutrient.carbohydrates => FoodNutrient.carbohydrates,
        TrackedNutrient.fat => FoodNutrient.fat,
        TrackedNutrient.fiber => FoodNutrient.fiber,
        TrackedNutrient.sodium => FoodNutrient.sodium,
        TrackedNutrient.potassium => FoodNutrient.potassium,
        TrackedNutrient.calcium => FoodNutrient.calcium,
        TrackedNutrient.magnesium => FoodNutrient.magnesium,
        TrackedNutrient.sugar => FoodNutrient.sugar,
        TrackedNutrient.phosphorus => FoodNutrient.phosphorus,
      };

  static double _legacyValue(MealItem item, TrackedNutrient nutrient) =>
      switch (nutrient) {
        TrackedNutrient.calories => item.calories,
        TrackedNutrient.protein => item.protein,
        TrackedNutrient.carbohydrates => item.carbs,
        TrackedNutrient.fat => item.fats,
        TrackedNutrient.fiber => item.fiber,
        TrackedNutrient.sodium => item.sodium,
        TrackedNutrient.potassium => item.potassium,
        TrackedNutrient.calcium => item.calcium,
        TrackedNutrient.magnesium => item.magnesium,
        TrackedNutrient.sugar => item.sugar,
        TrackedNutrient.phosphorus => item.phosphorus,
      };

  static bool _near(double actual, double expected) =>
      actual.isFinite &&
      expected.isFinite &&
      (actual - expected).abs() <= 1e-9 * (1 + expected.abs());
}
