import 'dart:convert';

import 'package:body_intelligence_log/features/recipe_import/services/trusted_recipe_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'pasted ingredients parse explicit Arabic and English measures only',
    () {
      final rows = TrustedRecipeParser.pasteIngredientLines(
        '  • 150g chicken\n'
        '١/٢ كوب أرز\n'
        '1 1/2 tbsp sesame oil\n'
        '١٫٥ ملعقة صغيرة كمون\n'
        '2 eggs\n'
        'salt to taste\n'
        '1,000 g flour\n'
        '1/0 cup water',
        availableRows: 8,
      );
      expect(rows.take(4).map((row) => (row.name, row.quantity, row.unit)), [
        ('chicken', 150, 'g'),
        ('أرز', .5, 'cup'),
        ('sesame oil', 1.5, 'tbsp'),
        ('كمون', 1.5, 'tsp'),
      ]);
      expect(rows.first.original, '  • 150g chicken');
      expect(
        rows.skip(4).every((row) => row.quantity == null && row.unit == null),
        isTrue,
      );
      expect(rows[4].name, '2 eggs');
      expect(rows[6].original, '1,000 g flour');
    },
  );

  test('paste respects both the available rows and the recipe limit', () {
    expect(
      TrustedRecipeParser.pasteIngredientLines('  \n\t ', availableRows: 0),
      isEmpty,
    );
    expect(
      () => TrustedRecipeParser.pasteIngredientLines(
        '100 g rice\n\n1 tsp oil',
        availableRows: 1,
      ),
      throwsA(
        isA<TrustedRecipeParseException>().having(
          (error) => error.code,
          'code',
          'too_many_pasted_ingredients',
        ),
      ),
    );
    expect(
      () => TrustedRecipeParser.pasteIngredientLines(
        List.filled(101, '1 tsp oil').join('\n'),
        availableRows: 101,
      ),
      throwsA(isA<TrustedRecipeParseException>()),
    );
  });

  Map<String, Object?> validRecipe() => {
    'name': 'Lentil bowl',
    'servings': 2,
    'prepMinutes': 10,
    'cookMinutes': 25,
    'sourceUrl': 'https://example.test/recipes/lentil-bowl',
    'ingredients': [
      {'name': 'Lentils', 'quantity': 200, 'unit': 'g'},
      {'name': 'Water', 'quantity': 2, 'unit': 'cup'},
    ],
    'steps': ['Rinse the lentils.', 'Cook until tender.'],
  };

  test('parses strict quantities units servings steps and times', () {
    final recipe = TrustedRecipeParser.parse(jsonEncode(validRecipe()));
    expect(recipe.name, 'Lentil bowl');
    expect(recipe.servings, 2);
    expect(recipe.totalMinutes, 35);
    expect(recipe.ingredients, hasLength(2));
    expect(recipe.steps, hasLength(2));
    expect(recipe.nutrition, isNull);
  });

  test('does not fetch a URL in local mode', () {
    expect(
      () => TrustedRecipeParser.parse('https://example.test/recipe'),
      throwsA(
        isA<TrustedRecipeParseException>().having(
          (error) => error.code,
          'code',
          'url_fetch_disabled',
        ),
      ),
    );
  });

  test('rejects unsupported or missing ingredient units', () {
    final raw = validRecipe();
    raw['ingredients'] = [
      {'name': 'Lentils', 'quantity': 1, 'unit': 'handful'},
    ];
    expect(
      () => TrustedRecipeParser.parse(jsonEncode(raw)),
      throwsA(
        isA<TrustedRecipeParseException>().having(
          (error) => error.code,
          'code',
          'unsupported_ingredient_unit',
        ),
      ),
    );
  });

  test('rejects nutrition without complete provenance', () {
    final raw = validRecipe();
    raw['nutrition'] = {
      'caloriesKcal': 400,
      'proteinG': 20,
      'carbohydrateG': 60,
      'fatG': 10,
    };
    expect(
      () => TrustedRecipeParser.parse(jsonEncode(raw)),
      throwsA(
        isA<TrustedRecipeParseException>().having(
          (error) => error.code,
          'code',
          'nutrition_provenance_required',
        ),
      ),
    );
  });

  test('accepts nutrition with source record and verification time', () {
    final raw = validRecipe();
    raw['nutrition'] = {
      'caloriesKcal': 400,
      'proteinG': 20,
      'carbohydrateG': 60,
      'fatG': 10,
      'provenance': {
        'source': 'USDA FoodData Central',
        'recordId': 'fdc-123',
        'verifiedAt': DateTime.now().toUtc().toIso8601String(),
      },
    };
    final recipe = TrustedRecipeParser.parse(jsonEncode(raw));
    expect(recipe.nutrition?.provenance.recordId, 'fdc-123');
  });
}
