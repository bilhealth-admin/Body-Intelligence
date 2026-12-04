part of 'meal_repository.dart';

extension ServingNutritionPreview on MealRepository {
  /// The saved portion calculation applied to the food being reviewed.
  /// Missing evidence stays absent, including for a food with numeric zeros.
  Map<TrackedNutrient, double> previewServingNutrition({
    required Food food,
    required double quantity,
    required bool quantityInGrams,
    DocumentedFoodCountSelection? documentedCount,
  }) {
    _validateQuantity(quantity);
    final portion = _mealFoodPortionValues(
      food,
      quantity,
      quantityInGrams: quantityInGrams,
      documentedCount: documentedCount,
    );
    final quantities = {
      TrackedNutrient.calories: portion.calories.value,
      TrackedNutrient.carbohydrates: portion.carbs.value,
      TrackedNutrient.fat: portion.fats.value,
      TrackedNutrient.protein: portion.protein.value,
      TrackedNutrient.fiber: portion.fiber.value,
      TrackedNutrient.sugar: portion.sugar.value,
      TrackedNutrient.sodium: portion.sodium.value,
      TrackedNutrient.potassium: portion.potassium.value,
      TrackedNutrient.calcium: portion.calcium.value,
      TrackedNutrient.magnesium: portion.magnesium.value,
      TrackedNutrient.phosphorus: portion.phosphorus.value,
    };
    final mask = portion.nutrientEvidenceMask.value;
    final hasExplicitEvidence = portion.foodEvidenceJson.value != null;
    return Map.unmodifiable({
      for (final MapEntry(key: nutrient, value: amount) in quantities.entries)
        if (amount.isFinite &&
            amount >= 0 &&
            (hasExplicitEvidence
                ? NutrientEvidenceMask.contains(mask, nutrient)
                : NutrientEvidenceMask.isKnown(
                    mask: mask,
                    source: portion.foodSourceSnapshot.value,
                    nutrient: nutrient,
                    value: amount,
                  )))
          nutrient: amount,
    });
  }
}

extension _MealFoodPortionWrites on MealRepository {
  MealItemsCompanion _mealFoodPortionValues(
    Food food,
    double quantity, {
    required bool quantityInGrams,
    DocumentedFoodCountSelection? documentedCount,
  }) {
    final basis = FoodBasisEvidence.read(food, ownerKey: _coachOwnerKey);
    if (!basis.isValid) {
      throw const CoachMealConflict(CoachMealConflictReason.invalidEvidence);
    }
    final printedLabel = StoredPrintedLabelNutrition.readFood(food);
    if (documentedCount case final reviewed?) {
      final serving = reviewed.serving;
      final measure = serving.measure;
      final documentedCup =
          measure.unit == 'cup' &&
          food.servingSize == 100 &&
          isDocumentedUsdaCupReference(measure.id) &&
          measure.id.startsWith('${food.uuid}:cup:');
      final documentedPiece =
          measure.unit == 'item' &&
          measure.id.startsWith('${food.uuid}:portion:');
      final documentedCatalogServing =
          measure.unit == 'serving' &&
          food.servingSize == 100 &&
          food.source == mobileCatalogFoodSource &&
          isDocumentedMobileServingReference(measure.id) &&
          measure.id.startsWith('mobile:${food.uuid}:portion:');
      if (!quantityInGrams ||
          food.isCustom ||
          food.uuid != serving.foodId ||
          food.name != serving.foodName ||
          food.source != serving.foodSource ||
          food.servingUnit != 'g' ||
          measure.amount != 1 ||
          !(documentedCup || documentedPiece || documentedCatalogServing)) {
        throw const CoachMealConflict(CoachMealConflictReason.invalidEvidence);
      }
      final conversion = CoachFoodQuantityConversion(
        inputAmount: reviewed.count,
        // Keep the existing count wire format. The source reference
        // identifies the exact cup or piece so older clients can read grams.
        inputUnit: 'item',
        gramsPerUnit: measure.grams,
        source: CoachFoodSourceEvidence(
          kind: CoachFoodSourceKind.reference,
          ref: measure.id,
          revision: serving.catalogVersion,
        ),
      );
      final snapshot =
          basis.snapshot ??
          CatalogNutrientEvidence(
            food,
            CoachFoodNutrients({
              for (final n in FoodNutrient.values) n: basis.value(n),
            }),
            null,
          ).snapshot!;
      final description = documentedCup
          ? 'User confirmed a cup with its documented catalog weight.'
          : 'User selected a count with a documented catalog serving weight.';
      return _coachFoodValues(
        CoachFoodPortion(
          food: snapshot,
          quantity: CoachFoodQuantity(
            grams: quantity,
            evidence: CoachFoodQuantityEvidence(
              kind: CoachFoodQuantityKind.userDeclared,
              description: CatalogNutrientEvidence.hasUsdaSugarDiscrepancy(food)
                  ? '$description USDA reports sugar above total carbohydrate, '
                        'so sugar is unknown for this meal.'
                  : description,
              conversion: conversion,
            ),
          ),
        ),
      );
    }
    if (basis.vision case final vision?) {
      if (quantityInGrams != (vision.basisUnit == 'g')) {
        throw const FormatException(
          'Photo portion requires its own source basis.',
        );
      }
      final portion = VisionMealEvidence(food: vision, quantity: quantity);
      double v(FoodNutrient n) => portion.value(n) ?? 0;
      return MealItemsCompanion(
        quantity: Value(quantity),
        calories: Value(v(FoodNutrient.calories)),
        protein: Value(v(FoodNutrient.protein)),
        carbs: Value(v(FoodNutrient.carbohydrates)),
        fats: Value(v(FoodNutrient.fat)),
        fiber: Value(v(FoodNutrient.fiber)),
        sugar: Value(v(FoodNutrient.sugar)),
        sodium: Value(v(FoodNutrient.sodium)),
        potassium: Value(v(FoodNutrient.potassium)),
        calcium: Value(v(FoodNutrient.calcium)),
        magnesium: Value(v(FoodNutrient.magnesium)),
        phosphorus: Value(v(FoodNutrient.phosphorus)),
        nutrientEvidenceMask: Value(portion.mask),
        foodSourceSnapshot: const Value(VisionFoodEvidence.source),
        foodVerifiedSnapshot: const Value(false),
        servingSizeSnapshot: Value(vision.basisQuantity),
        servingUnitSnapshot: Value(vision.basisUnit),
        foodEvidenceJson: Value(portion.encode()),
      );
    }
    if (basis.catalog != null && basis.snapshot == null) {
      if (quantityInGrams) {
        throw StateError(
          'A volume/count basis requires an explicit conversion before grams.',
        );
      }
      final unit = UnitFoodEvidence(
        identity: food.uuid,
        name: food.name,
        source: food.source,
        ownerKey: _coachOwnerKey,
        basisQuantity: food.servingSize,
        unit: food.servingUnit,
        quantity: quantity,
        nutrients: basis.catalog!.nutrients,
      );
      double v(FoodNutrient n) => unit.value(n) ?? 0;
      return MealItemsCompanion(
        quantity: Value(quantity),
        calories: Value(v(FoodNutrient.calories)),
        protein: Value(v(FoodNutrient.protein)),
        carbs: Value(v(FoodNutrient.carbohydrates)),
        fats: Value(v(FoodNutrient.fat)),
        fiber: Value(v(FoodNutrient.fiber)),
        sugar: Value(v(FoodNutrient.sugar)),
        sodium: Value(v(FoodNutrient.sodium)),
        potassium: Value(v(FoodNutrient.potassium)),
        calcium: Value(v(FoodNutrient.calcium)),
        magnesium: Value(v(FoodNutrient.magnesium)),
        phosphorus: Value(v(FoodNutrient.phosphorus)),
        nutrientEvidenceMask: Value(
          TrackedNutrient.values.fold<int>(
            0,
            (mask, n) => unit.value(MealFoodEvidence.foodNutrient(n)) == null
                ? mask
                : mask | NutrientEvidenceMask.bit(n),
          ),
        ),
        foodSourceSnapshot: Value(unit.sourceLabel),
        foodVerifiedSnapshot: const Value(false),
        servingSizeSnapshot: Value(unit.basisQuantity),
        servingUnitSnapshot: Value(unit.unit),
        foodEvidenceJson: Value(unit.encodeForStorage()),
        printedLabelNutritionJson: Value(printedLabel?.encodeForStorage()),
      );
    }
    if (basis.snapshot case final snapshot?) {
      // A validated modern Food has an explicit gram basis. Keep its full
      // immutable provenance even when it is selected outside AI Coach.
      final portion = _coachFoodValues(
        CoachFoodPortion(
          food: snapshot,
          quantity: CoachFoodQuantity(
            grams: quantityInGrams || !basis.isCatalog
                ? quantity
                : quantity * snapshot.basisGrams / food.servingSize,
            evidence: CoachFoodQuantityEvidence(
              kind: CoachFoodQuantityKind.userDeclared,
              description: 'User selected this food and its quantity in grams.',
            ),
          ),
        ),
      );
      return portion.copyWith(
        printedLabelNutritionJson: Value(printedLabel?.encodeForStorage()),
      );
    }
    final adapted = _foodAdapter.adapt(food);
    final portion = quantityInGrams
        ? _nutritionEngine.calculate(food: adapted, grams: quantity)
        : _nutritionEngine.calculateServingUnits(
            food: adapted,
            amount: quantity,
            unit: food.servingUnit,
          );
    double value(FoodNutrient nutrient) => portion.valueOrZero(nutrient);
    return MealItemsCompanion(
      quantity: Value(quantity),
      calories: Value(value(FoodNutrient.calories)),
      protein: Value(value(FoodNutrient.protein)),
      carbs: Value(value(FoodNutrient.carbohydrates)),
      fats: Value(value(FoodNutrient.fat)),
      fiber: Value(value(FoodNutrient.fiber)),
      sugar: Value(value(FoodNutrient.sugar)),
      sodium: Value(value(FoodNutrient.sodium)),
      potassium: Value(value(FoodNutrient.potassium)),
      calcium: Value(value(FoodNutrient.calcium)),
      magnesium: Value(value(FoodNutrient.magnesium)),
      phosphorus: Value(value(FoodNutrient.phosphorus)),
      nutrientEvidenceMask: Value(portion.nutrientEvidenceMask),
      foodSourceSnapshot: Value(food.source),
      foodVerifiedSnapshot: Value(food.verified),
      servingSizeSnapshot: Value(
        quantityInGrams ? adapted.serving.grams : food.servingSize,
      ),
      servingUnitSnapshot: Value(quantityInGrams ? 'g' : food.servingUnit),
    );
  }

  Future<void> _verifyAddedFoodEvidence(int itemId) async {
    final item = await _mealItem(itemId);
    if (!MealFoodEvidence.read(item, ownerKey: _coachOwnerKey).isValid) {
      throw const CoachMealConflict(
        CoachMealConflictReason.readbackUnavailable,
      );
    }
  }
}
