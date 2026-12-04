import 'dart:convert';

import '../../nutrition/domain/serving_measure.dart';
import '../domain/trusted_recipe.dart';
import '../../nutrition/domain/unified_food.dart';
import '../../nutrition/services/food_search_normalizer.dart';

final class TrustedRecipeParseException implements Exception {
  const TrustedRecipeParseException(this.code);
  final String code;
  @override
  String toString() => code;
}

typedef PastedRecipeIngredient = ({
  String original,
  String name,
  double? quantity,
  String? unit,
});

abstract final class TrustedRecipeParser {
  static const ingredientLimit = 100;
  static const allowedUnits = <String>{
    'g',
    'kg',
    'mg',
    'ml',
    'l',
    'tsp',
    'tbsp',
    'cup',
    'piece',
    'slice',
    'oz',
  };

  static const _pastedUnits = {
    'gram': 'g',
    'grams': 'g',
    'غ': 'g',
    'غم': 'g',
    'جم': 'g',
    'غرام': 'g',
    'جرام': 'g',
    'غرامات': 'g',
    'جرامات': 'g',
    'kilogram': 'kg',
    'kilograms': 'kg',
    'كغ': 'kg',
    'كيلوغرام': 'kg',
    'milligram': 'mg',
    'milligrams': 'mg',
    'ملغ': 'mg',
    'مليغرام': 'mg',
    'milliliter': 'ml',
    'milliliters': 'ml',
    'millilitre': 'ml',
    'millilitres': 'ml',
    'مل': 'ml',
    'مليلتر': 'ml',
    'ملليلتر': 'ml',
    'liter': 'l',
    'liters': 'l',
    'litre': 'l',
    'litres': 'l',
    'لتر': 'l',
    'teaspoon': 'tsp',
    'teaspoons': 'tsp',
    'ملعقة صغيرة': 'tsp',
    'ملاعق صغيرة': 'tsp',
    'tablespoon': 'tbsp',
    'tablespoons': 'tbsp',
    'ملعقة كبيرة': 'tbsp',
    'ملاعق كبيرة': 'tbsp',
    'cups': 'cup',
    'كوب': 'cup',
    'أكواب': 'cup',
    'pieces': 'piece',
    'قطعة': 'piece',
    'قطع': 'piece',
    'slices': 'slice',
    'شريحة': 'slice',
    'شرائح': 'slice',
    'ounce': 'oz',
    'ounces': 'oz',
    'أونصة': 'oz',
    'اونصة': 'oz',
  };
  static final _pastedLine = RegExp(
    r'^((?:[0-9٠-٩۰-۹]+[ \t]+)?[0-9٠-٩۰-۹]+[ \t]*[/⁄][ \t]*[0-9٠-٩۰-۹]+'
    r'|[0-9٠-٩۰-۹]*[½¼¾]|[0-9٠-٩۰-۹]+(?:[.,٫][0-9٠-٩۰-۹]+)?)'
    r'[ \t]*(\p{L}.*)$',
    unicode: true,
  );
  static final _editorDigits = RegExp(r'[٠-٩۰-۹]');

  /// Read an explicitly measured line. Preserve ambiguous lines for the user
  /// to fill in, including brands whose names start with a number.
  static List<PastedRecipeIngredient> pasteIngredientLines(
    String input, {
    required int availableRows,
  }) {
    final rows = <PastedRecipeIngredient>[];
    for (final raw in const LineSplitter().convert(input)) {
      if (raw.trim().isEmpty) continue;
      if (rows.length >= availableRows || rows.length >= ingredientLimit) {
        throw const TrustedRecipeParseException('too_many_pasted_ingredients');
      }
      final line = raw.trim().replaceFirst(RegExp(r'^[-•*]\s+'), '');
      final match = _pastedLine.firstMatch(line);
      if (match != null) {
        final amount = _pastedIngredientAmount(match[1]!);
        var remainder = match[2]!;
        final tokens = RegExp(
          r'^(\S+)(?:\s+(\S+))?\s+(.+)$',
        ).firstMatch(remainder);
        if (amount != null && tokens != null) {
          final first = tokens[1]!.toLowerCase();
          final second = tokens[2];
          final combined = second == null
              ? null
              : _pastedUnits['$first ${second.toLowerCase()}'];
          final unit =
              combined ??
              (allowedUnits.contains(first) ? first : _pastedUnits[first]);
          if (unit != null) {
            remainder = combined == null && second != null
                ? '$second ${tokens[3]!}'
                : tokens[3]!;
            rows.add((
              original: raw,
              name: remainder,
              quantity: amount,
              unit: unit,
            ));
            continue;
          }
        }
      }
      rows.add((original: raw, name: line, quantity: null, unit: null));
    }
    return List.unmodifiable(rows);
  }

  static double? _pastedIngredientAmount(String raw) {
    final normalized = raw
        .replaceAllMapped(
          _editorDigits,
          (match) => FoodSearchNormalizer.normalizeBarcode(match[0]!),
        )
        .replaceAll('٫', '.')
        .replaceAll('⁄', '/');
    // A comma followed by exactly three digits could be a grouping mark.
    if (RegExp(r',\d{3}$').hasMatch(normalized)) return null;
    final fraction = RegExp(
      r'^(?:(\d+) +)?(\d+) */ *(\d+)$',
    ).firstMatch(normalized);
    final last = normalized[normalized.length - 1];
    final unicode = const {'½': .5, '¼': .25, '¾': .75}[last];
    final amount = fraction != null
        ? (double.tryParse(fraction[1] ?? '0') ?? double.nan) +
              double.parse(fraction[2]!) / double.parse(fraction[3]!)
        : unicode != null
        ? (double.tryParse(normalized.substring(0, normalized.length - 1)) ??
                  0) +
              unicode
        : double.tryParse(normalized.replaceAll(',', '.'));
    return amount != null && amount.isFinite && amount > 0 && amount <= 100000
        ? amount
        : null;
  }

  static TrustedRecipeDraft parse(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) throw const TrustedRecipeParseException('empty');
    final uri = Uri.tryParse(trimmed);
    if (!trimmed.startsWith('{') &&
        uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http')) {
      throw const TrustedRecipeParseException('url_fetch_disabled');
    }
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const TrustedRecipeParseException('invalid_json');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const TrustedRecipeParseException('root_object_required');
    }
    const required = {
      'name',
      'servings',
      'prepMinutes',
      'cookMinutes',
      'ingredients',
      'steps',
    };
    const allowedRoot = {
      ...required,
      'sourceUrl',
      'nutrition',
      'cookedWeightGrams',
    };
    if (!decoded.keys.toSet().containsAll(required)) {
      throw const TrustedRecipeParseException('missing_required_field');
    }
    if (decoded.keys.any((key) => !allowedRoot.contains(key))) {
      throw const TrustedRecipeParseException('unknown_field');
    }
    final name = _text(decoded['name'], max: 120, code: 'invalid_name');
    final servings = _integer(
      decoded['servings'],
      min: 1,
      max: 100,
      code: 'invalid_servings',
    );
    final prep = _integer(
      decoded['prepMinutes'],
      min: 0,
      max: 1440,
      code: 'invalid_prep_time',
    );
    final cook = _integer(
      decoded['cookMinutes'],
      min: 0,
      max: 2880,
      code: 'invalid_cook_time',
    );
    final rawIngredients = decoded['ingredients'];
    if (rawIngredients is! List ||
        rawIngredients.isEmpty ||
        rawIngredients.length > ingredientLimit) {
      throw const TrustedRecipeParseException('invalid_ingredients');
    }
    final ingredients = <TrustedRecipeIngredient>[];
    for (final raw in rawIngredients) {
      if (raw is! Map<String, dynamic>) {
        throw const TrustedRecipeParseException('invalid_ingredient');
      }
      if (raw.keys.toSet().difference(const {
            'name',
            'quantity',
            'unit',
            'sourceRecordId',
            'reviewedCup',
          }).isNotEmpty ||
          !raw.keys.toSet().containsAll(const {'name', 'quantity', 'unit'})) {
        throw const TrustedRecipeParseException('invalid_ingredient');
      }
      final ingredientName = _text(
        raw['name'],
        max: 120,
        code: 'invalid_ingredient_name',
      );
      final quantity = raw['quantity'];
      if (quantity is! num ||
          !quantity.toDouble().isFinite ||
          quantity <= 0 ||
          quantity > 100000) {
        throw const TrustedRecipeParseException('invalid_ingredient_quantity');
      }
      final unit = _text(
        raw['unit'],
        max: 12,
        code: 'invalid_ingredient_unit',
      ).toLowerCase();
      if (!allowedUnits.contains(unit)) {
        throw const TrustedRecipeParseException('unsupported_ingredient_unit');
      }
      final sourceRecordId = raw['sourceRecordId'] == null
          ? null
          : _sourceRecordId(raw['sourceRecordId']);
      ingredients.add(
        TrustedRecipeIngredient(
          name: ingredientName,
          quantity: quantity.toDouble(),
          unit: unit,
          sourceRecordId: sourceRecordId,
          reviewedCup: raw['reviewedCup'] == null
              ? null
              : _reviewedCup(
                  raw['reviewedCup'],
                  sourceRecordId: sourceRecordId,
                  ingredientQuantity: quantity.toDouble(),
                  ingredientUnit: unit,
                ),
        ),
      );
    }
    final rawSteps = decoded['steps'];
    if (rawSteps is! List || rawSteps.isEmpty || rawSteps.length > 100) {
      throw const TrustedRecipeParseException('invalid_steps');
    }
    final steps = [
      for (final step in rawSteps) _text(step, max: 1000, code: 'invalid_step'),
    ];
    Uri? sourceUrl;
    if (decoded['sourceUrl'] != null) {
      sourceUrl = Uri.tryParse(
        _text(decoded['sourceUrl'], max: 2048, code: 'invalid_source_url'),
      );
      if (sourceUrl == null ||
          (sourceUrl.scheme != 'https' && sourceUrl.scheme != 'http') ||
          sourceUrl.host.isEmpty) {
        throw const TrustedRecipeParseException('invalid_source_url');
      }
    }
    final nutrition = decoded['nutrition'] == null
        ? null
        : _nutrition(decoded['nutrition']);
    final weight = decoded['cookedWeightGrams'];
    if (decoded.containsKey('cookedWeightGrams') &&
        (weight is! num ||
            !weight.isFinite ||
            weight < .001 ||
            weight > 100000)) {
      throw const TrustedRecipeParseException('invalid_cooked_weight');
    }
    return TrustedRecipeDraft(
      name: name,
      servings: servings,
      cookedWeightGrams: (weight as num?)?.toDouble(),
      prepMinutes: prep,
      cookMinutes: cook,
      ingredients: List.unmodifiable(ingredients),
      steps: List.unmodifiable(steps),
      sourceUrl: sourceUrl,
      nutrition: nutrition,
    );
  }

  static String _sourceRecordId(Object? value) {
    final result = _text(value, max: 200, code: 'invalid_ingredient');
    if (!RegExp(r'^usda:\d+$').hasMatch(result) &&
        !RegExp(r'^local:[A-Za-z0-9:_-]{1,160}$').hasMatch(result)) {
      throw const TrustedRecipeParseException('invalid_ingredient');
    }
    return result;
  }

  static ReviewedRecipeCup _reviewedCup(
    Object? raw, {
    required String? sourceRecordId,
    required double ingredientQuantity,
    required String ingredientUnit,
  }) {
    const error = TrustedRecipeParseException('invalid_reviewed_recipe_cup');
    const fields = {
      'portionId',
      'catalogVersion',
      'definition',
      'cups',
      'gramsPerCup',
    };
    if (raw is! Map<String, dynamic> ||
        raw.length != fields.length ||
        !raw.keys.toSet().containsAll(fields)) {
      throw error;
    }
    final portionId = raw['portionId'];
    final version = raw['catalogVersion'];
    final definition = raw['definition'];
    final cups = raw['cups'];
    final gramsPerCup = raw['gramsPerCup'];
    if (sourceRecordId == null ||
        portionId is! String ||
        !isDocumentedUsdaCupReference(portionId) ||
        !portionId.startsWith('$sourceRecordId:cup:') ||
        version is! String ||
        !RegExp(r'^[A-Za-z0-9._-]{1,80}$').hasMatch(version) ||
        definition is! String ||
        !RegExp(r'^cup(?: \(\d+(?:\.\d+)? fl oz\))?$').hasMatch(definition) ||
        cups is! num ||
        !cups.isFinite ||
        cups <= 0 ||
        gramsPerCup is! num ||
        !gramsPerCup.isFinite ||
        gramsPerCup < .001 ||
        gramsPerCup > 100000 ||
        ingredientUnit != 'g' ||
        ingredientQuantity != cups.toDouble() * gramsPerCup.toDouble()) {
      throw error;
    }
    return (
      portionId: portionId,
      catalogVersion: version,
      definition: definition,
      cups: cups.toDouble(),
      gramsPerCup: gramsPerCup.toDouble(),
    );
  }

  static TrustedRecipeNutrition _nutrition(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const TrustedRecipeParseException('invalid_nutrition');
    }
    final provenance = raw['provenance'];
    if (provenance is! Map<String, dynamic>) {
      throw const TrustedRecipeParseException('nutrition_provenance_required');
    }
    const nutritionKeys = {
      'caloriesKcal',
      'proteinG',
      'carbohydrateG',
      'fatG',
      'provenance',
    };
    const optionalKeys = {
      'fiberG',
      'sugarG',
      'sodiumMg',
      'potassiumMg',
      'calciumMg',
      'magnesiumMg',
      'phosphorusMg',
      'ironMg',
      'vitaminCMg',
      'additionalNutrients',
    };
    if (!raw.keys.toSet().containsAll(nutritionKeys) ||
        raw.keys.any(
          (key) => !nutritionKeys.contains(key) && !optionalKeys.contains(key),
        )) {
      throw const TrustedRecipeParseException('invalid_nutrition');
    }
    const provenanceKeys = {'source', 'recordId', 'verifiedAt'};
    if (provenance.length != provenanceKeys.length ||
        provenance.keys.any((key) => !provenanceKeys.contains(key))) {
      throw const TrustedRecipeParseException('nutrition_provenance_required');
    }
    double nutrient(String key) {
      final value = raw[key];
      if (value is! num ||
          !value.toDouble().isFinite ||
          value < 0 ||
          value > 100000) {
        throw TrustedRecipeParseException('invalid_nutrition_$key');
      }
      return value.toDouble();
    }

    final source = _text(
      provenance['source'],
      max: 200,
      code: 'invalid_nutrition_source',
    );
    final additional = <FoodNutrient, double?>{};
    final rawAdditional = raw['additionalNutrients'];
    if (rawAdditional != null) {
      if (rawAdditional is! Map) {
        throw const TrustedRecipeParseException('invalid_additional_nutrients');
      }
      final supported = {
        for (final n in FoodNutrient.values.where(
          (n) => n.index > FoodNutrient.vitaminC.index,
        ))
          n.name: n,
      };
      for (final entry in rawAdditional.entries) {
        final n = supported[entry.key];
        final amount = entry.value;
        if (n == null ||
            (amount != null &&
                (amount is! num ||
                    !amount.isFinite ||
                    amount < 0 ||
                    amount > 10000000))) {
          throw const TrustedRecipeParseException(
            'invalid_additional_nutrients',
          );
        }
        additional[n] = (amount as num?)?.toDouble();
      }
    }
    final recordId = _text(
      provenance['recordId'],
      max: 200,
      code: 'invalid_nutrition_record',
    );
    final verifiedAt = DateTime.tryParse(
      _text(provenance['verifiedAt'], max: 80, code: 'invalid_nutrition_date'),
    );
    if (verifiedAt == null ||
        verifiedAt.isAfter(
          DateTime.now().toUtc().add(const Duration(minutes: 5)),
        )) {
      throw const TrustedRecipeParseException('invalid_nutrition_date');
    }
    return TrustedRecipeNutrition(
      caloriesKcal: nutrient('caloriesKcal'),
      proteinG: nutrient('proteinG'),
      carbohydrateG: nutrient('carbohydrateG'),
      fatG: nutrient('fatG'),
      fiberG: raw['fiberG'] == null ? null : nutrient('fiberG'),
      sugarG: raw['sugarG'] == null ? null : nutrient('sugarG'),
      sodiumMg: raw['sodiumMg'] == null ? null : nutrient('sodiumMg'),
      potassiumMg: raw['potassiumMg'] == null ? null : nutrient('potassiumMg'),
      calciumMg: raw['calciumMg'] == null ? null : nutrient('calciumMg'),
      magnesiumMg: raw['magnesiumMg'] == null ? null : nutrient('magnesiumMg'),
      phosphorusMg: raw['phosphorusMg'] == null
          ? null
          : nutrient('phosphorusMg'),
      ironMg: raw['ironMg'] == null ? null : nutrient('ironMg'),
      vitaminCMg: raw['vitaminCMg'] == null ? null : nutrient('vitaminCMg'),
      additionalNutrients: additional,
      provenance: RecipeNutritionProvenance(
        source: source,
        recordId: recordId,
        verifiedAt: verifiedAt.toUtc(),
      ),
    );
  }

  static String _text(Object? value, {required int max, required String code}) {
    if (value is! String || value.trim().isEmpty || value.trim().length > max) {
      throw TrustedRecipeParseException(code);
    }
    return value.trim();
  }

  static int _integer(
    Object? value, {
    required int min,
    required int max,
    required String code,
  }) {
    if (value is! int || value < min || value > max) {
      throw TrustedRecipeParseException(code);
    }
    return value;
  }
}
