part of 'food_repository.dart';

extension _FoodRepositoryCatalogMaterialization on FoodRepository {
  Future<Food> _materializeUnifiedFood(
    UnifiedFood food, {
    required bool volumeBasis,
  }) async {
    final basisUnit = volumeBasis ? BarcodeVolumePortions.basis.unit : 'g';
    final basisAmount = volumeBasis ? food.serving.amount : food.serving.grams;
    if (!basisAmount.isFinite || basisAmount <= 0) {
      throw StateError('Catalog food ${food.id} has no valid gram basis');
    }
    final byUuid = await (_database.select(
      _database.foods,
    )..where((row) => row.uuid.equals(food.id))).getSingleOrNull();
    if (byUuid != null && (byUuid.isCustom || byUuid.deletedAt != null)) {
      throw StateError('The catalog identifier collides with a local record');
    }
    final barcode = food.barcode?.trim();
    final knownBarcode = FoodSearchNormalizer.normalizeBarcode(
      byUuid?.barcode ?? '',
    );
    final incomingBarcode = FoodSearchNormalizer.normalizeBarcode(
      barcode ?? '',
    );
    if (knownBarcode.isNotEmpty &&
        incomingBarcode.isNotEmpty &&
        knownBarcode != incomingBarcode) {
      throw StateError('The catalog identifier belongs to a different barcode');
    }
    Food? byBarcode;
    if (!volumeBasis &&
        byUuid == null &&
        barcode != null &&
        barcode.isNotEmpty) {
      // A GTIN refers to the product package. An owner label or another
      // data source may have different nutritional evidence for that package.
      final matching =
          await (_database.select(_database.foods)
                ..where(
                  (row) =>
                      row.barcode.equals(barcode) &
                      row.isCustom.equals(false) &
                      row.deletedAt.isNull(),
                )
                ..limit(2))
              .get();
      if (matching.length == 1) {
        final cached = matching.single;
        final compatibleSource =
            cached.source == food.sourceLabel ||
            (!cached.verified && cached.source == 'local');
        if (_legacyLocalId.hasMatch(cached.uuid) &&
            compatibleSource &&
            cached.servingUnit == 'g' &&
            (cached.servingSize - basisAmount).abs() < 0.0001) {
          byBarcode = cached;
        }
      }
    }
    final existing = byUuid ?? byBarcode;
    final incoming = {
      for (final nutrient in FoodNutrient.values)
        nutrient: food.knownValue(nutrient),
    };
    if (existing != null) {
      final previous = FoodBasisEvidence.read(existing);
      if (previous.isModern && previous.isValid && !previous.isCatalog) {
        throw StateError('The catalog identifier collides with a saved basis');
      }
      final sameBasis =
          (existing.servingSize - basisAmount).abs() <=
              1e-9 * (1 + basisAmount) &&
          existing.servingUnit.toLowerCase() == basisUnit;
      // Missing values can be completed only within the same attributed basis.
      // The older values describe a different serving after a basis change.
      final canRetain =
          previous.isValid &&
          sameBasis &&
          existing.source == food.sourceLabel &&
          existing.verified == food.verified;
      final resolved = {
        for (final nutrient in FoodNutrient.values)
          nutrient:
              incoming[nutrient] ??
              (canRetain ? _retainedCatalogValue(previous, nutrient) : null),
      };
      double stored(FoodNutrient nutrient) => resolved[nutrient] ?? 0;

      final mask = NutrientEvidenceMask.fromValues(
        calories: resolved[FoodNutrient.calories],
        protein: resolved[FoodNutrient.protein],
        carbohydrates: resolved[FoodNutrient.carbohydrates],
        fat: resolved[FoodNutrient.fat],
        fiber: resolved[FoodNutrient.fiber],
        sugar: resolved[FoodNutrient.sugar],
        sodium: resolved[FoodNutrient.sodium],
        potassium: resolved[FoodNutrient.potassium],
        calcium: resolved[FoodNutrient.calcium],
        magnesium: resolved[FoodNutrient.magnesium],
        phosphorus: resolved[FoodNutrient.phosphorus],
      );
      final arabicName = _optional(food.arabicName);
      final nextBarcode = _optional(barcode) ?? existing.barcode;
      final changed =
          !canRetain ||
          existing.nutrientEvidenceMask != mask ||
          existing.name != food.name ||
          existing.arabicName != arabicName ||
          existing.barcode != nextBarcode ||
          FoodNutrient.values.any(
            (nutrient) => nutrient.index <= FoodNutrient.vitaminC.index
                ? stored(nutrient) !=
                      CatalogNutrientEvidence.rawValue(existing, nutrient)
                : resolved[nutrient] != previous.value(nutrient),
          );
      if (!changed) {
        return _withMaterializedEvidence(
          existing,
          resolved,
          useExactBasis: volumeBasis,
        );
      }

      await (_database.update(
        _database.foods,
      )..where((row) => row.id.equals(existing.id))).write(
        FoodsCompanion(
          name: Value(food.name),
          arabicName: Value(arabicName),
          barcode: Value(nextBarcode),
          category: Value(food.category ?? existing.category),
          keywords: Value(food.keywords.join(',')),
          servingSize: Value(basisAmount),
          servingUnit: Value(basisUnit),
          calories: Value(stored(FoodNutrient.calories)),
          protein: Value(stored(FoodNutrient.protein)),
          carbs: Value(stored(FoodNutrient.carbohydrates)),
          fats: Value(stored(FoodNutrient.fat)),
          fiber: Value(stored(FoodNutrient.fiber)),
          sugar: Value(stored(FoodNutrient.sugar)),
          sodium: Value(stored(FoodNutrient.sodium)),
          potassium: Value(stored(FoodNutrient.potassium)),
          calcium: Value(stored(FoodNutrient.calcium)),
          magnesium: Value(stored(FoodNutrient.magnesium)),
          phosphorus: Value(stored(FoodNutrient.phosphorus)),
          iron: Value(stored(FoodNutrient.iron)),
          vitaminC: Value(stored(FoodNutrient.vitaminC)),
          nutrientEvidenceMask: Value(mask),
          foodEvidenceJson: const Value(null),
          source: Value(food.sourceLabel),
          verified: Value(food.verified),
          updatedAt: Value(DateTime.now()),
        ),
      );

      final saved = await (_database.select(
        _database.foods,
      )..where((row) => row.id.equals(existing.id))).getSingle();
      return _withMaterializedEvidence(
        saved,
        resolved,
        useExactBasis: volumeBasis || previous.isModern || !canRetain,
      );
    }

    final id = await addFood(
      uuid: food.id,
      name: food.name,
      arabicName: food.arabicName,
      category: food.category ?? 'food',
      keywords: food.keywords.join(','),
      barcode: barcode,
      servingSize: basisAmount,
      servingUnit: basisUnit,
      calories: food.knownValue(FoodNutrient.calories) ?? 0,
      protein: food.knownValue(FoodNutrient.protein) ?? 0,
      carbs: food.knownValue(FoodNutrient.carbohydrates) ?? 0,
      fats: food.knownValue(FoodNutrient.fat) ?? 0,
      fiber: food.knownValue(FoodNutrient.fiber),
      sugar: food.knownValue(FoodNutrient.sugar),
      sodium: food.knownValue(FoodNutrient.sodium),
      potassium: food.knownValue(FoodNutrient.potassium),
      calcium: food.knownValue(FoodNutrient.calcium),
      magnesium: food.knownValue(FoodNutrient.magnesium),
      phosphorus: food.knownValue(FoodNutrient.phosphorus),
      iron: food.knownValue(FoodNutrient.iron) ?? 0,
      vitaminC: food.knownValue(FoodNutrient.vitaminC) ?? 0,
      source: food.sourceLabel,
      isCustom: false,
      verified: food.verified,
      caloriesKnown: food.knownValue(FoodNutrient.calories) != null,
      proteinKnown: food.knownValue(FoodNutrient.protein) != null,
      carbsKnown: food.knownValue(FoodNutrient.carbohydrates) != null,
      fatsKnown: food.knownValue(FoodNutrient.fat) != null,
    );

    final saved = await (_database.select(
      _database.foods,
    )..where((row) => row.id.equals(id))).getSingle();
    return _withMaterializedEvidence(
      saved,
      incoming,
      useExactBasis: volumeBasis,
    );
  }

  Future<Food> _withMaterializedEvidence(
    Food row,
    Map<FoodNutrient, double?> values, {
    bool useExactBasis = false,
  }) async {
    final hasOptionalNutrient = FoodNutrient.values
        .where((n) => n.index > FoodNutrient.vitaminC.index)
        .any((n) => values[n] != null);
    const core = {
      TrackedNutrient.calories,
      TrackedNutrient.protein,
      TrackedNutrient.carbohydrates,
      TrackedNutrient.fat,
    };
    final hasUnknownCore = core.any(
      (n) => !NutrientEvidenceMask.contains(row.nutrientEvidenceMask, n),
    );
    if (!useExactBasis && !hasOptionalNutrient && !hasUnknownCore) return row;
    await _writeCatalogEvidence(row, values);
    return (_database.select(
      _database.foods,
    )..where((r) => r.id.equals(row.id))).getSingle();
  }

  // The supported provider IDs are scoped (for example usda: and off:).
  // Preserve compatibility only for locally generated legacy barcode rows.
  static final _legacyLocalId = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  double? _retainedCatalogValue(
    FoodBasisEvidence evidence,
    FoodNutrient nutrient,
  ) {
    final core = switch (nutrient) {
      FoodNutrient.calories => TrackedNutrient.calories,
      FoodNutrient.protein => TrackedNutrient.protein,
      FoodNutrient.carbohydrates => TrackedNutrient.carbohydrates,
      FoodNutrient.fat => TrackedNutrient.fat,
      _ => null,
    };
    final value = evidence.value(nutrient);
    if (evidence.isModern || core == null || value == null) return value;
    final row = evidence.row;
    return NutrientEvidenceMask.coreIsKnown(
          mask: row.nutrientEvidenceMask,
          source: row.source,
          nutrient: core,
          value: value,
        )
        ? value
        : null;
  }
}
