import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../support/dart_library_source.dart';

void main() {
  test(
    'R2 preserves comparable nutrients, Arabic display, and food identity',
    () {
      final repository = File(
        'lib/features/nutrition/repositories/usda_core_catalog_repository.dart',
      ).readAsStringSync();
      final materializer = readDartLibrarySource(
        'lib/data/repositories/food_repository.dart',
      );
      final authority = readDartLibrarySource(
        'lib/features/nutrition/services/food_runtime_search_authority.dart',
      );
      final foodPage = readDartLibrarySource(
        'lib/features/nutrition/food_page.dart',
      );

      expect(repository, contains('arabicName: _assistance.arabicNameFor'));
      expect(repository, contains('FoodNutrient.sodium'));
      expect(repository, contains('FoodNutrient.potassium'));
      expect(repository, contains('FoodNutrient.fiber'));
      expect(materializer, contains('final existing = byUuid ?? byBarcode;'));
      expect(materializer, contains('previous.isValid &&'));
      expect(materializer, contains('sameBasis &&'));
      expect(materializer, contains('existing.source == food.sourceLabel'));
      expect(materializer, contains('existing.verified == food.verified'));
      expect(
        materializer,
        contains(
          RegExp(
            r'incoming\[nutrient\]\s*\?\?\s*\(canRetain\s*\?\s*_retainedCatalogValue\(previous, nutrient\)\s*:\s*null\)',
          ),
        ),
      );
      expect(
        materializer,
        contains('calories: resolved[FoodNutrient.calories]'),
      );
      expect(materializer, contains('protein: resolved[FoodNutrient.protein]'));
      expect(materializer, contains('nutrientEvidenceMask: Value(mask)'));
      expect(authority, contains('_mergeCommunity'));
      expect(
        authority,
        contains('bool _sameFoodIdentity(Food a, Food b) => a.uuid == b.uuid;'),
      );
      expect(
        foodPage,
        contains("final arabic = Localizations.localeOf(context)"),
      );
      expect(foodPage, contains('value: food.fiber'));
      expect(foodPage, contains('value: food.sodium'));
      expect(foodPage, contains('value: food.potassium'));
      expect(foodPage, contains('_localizedNutrientNumber'));
      expect(foodPage, contains("FoodNutrient.fiber => 'Fiber'"));
      expect(foodPage, contains("FoodNutrient.sodium => 'Sodium'"));
      expect(foodPage, contains("FoodNutrient.potassium => 'Potassium'"));
    },
  );
}
