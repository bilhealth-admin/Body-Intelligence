import 'dart:convert';

import 'product_label_basis.dart';

enum PrintedCarbohydrateBasis { includesFiber, excludesFiber }

/// Additional facts explicitly reviewed against one printed label column.
/// Identity, owner, revision and immutable projection binding belong to storage.
/// This is not a meal estimate, catalog verification or a derived net formula.
class ConfirmedPrintedLabelNutrition {
  ConfirmedPrintedLabelNutrition({
    required this.printedBasis,
    this.printedServingGrams,
    this.netCarbohydratesGrams,
    this.carbohydrateBasis,
    this.declaredCarbohydratesGrams,
    this.polyolsGrams,
    String? marketDeclaration,
    String? preparationState,
  }) : preparationState = preparationState?.trim().isEmpty == true
           ? null
           : preparationState?.trim(),
       marketDeclaration = marketDeclaration?.trim().isEmpty == true
           ? null
           : marketDeclaration?.trim() {
    if (printedServingGrams != null &&
        printedBasis != ProductLabelBasis.perServing) {
      throw const FormatException(
        'Serving weight requires a per-serving label.',
      );
    }
    // Reuse the existing declared gram/volume/count basis; never infer density.
    printedBasis.storageBasis(printedServingGrams: printedServingGrams);
    final net = netCarbohydratesGrams;
    if (net != null && (!net.isFinite || net < 0 || net > 2000)) {
      throw const FormatException('Invalid printed net carbohydrate.');
    }
    final state = this.preparationState;
    if (state != null &&
        (state.length > 120 ||
            state.codeUnits.any((code) => code < 32 || code == 127))) {
      throw const FormatException('Invalid printed preparation state.');
    }
    if (!_validGrams(declaredCarbohydratesGrams) ||
        !_validGrams(polyolsGrams)) {
      throw const FormatException('Invalid declared carbohydrate or polyols.');
    }
    final market = this.marketDeclaration;
    if (market != null &&
        (market.length > 80 ||
            market.codeUnits.any((code) => code < 32 || code == 127))) {
      throw const FormatException('Invalid printed market declaration.');
    }
    if (net == null && state == null && !hasCarbohydrateDeclaration) {
      throw const FormatException('Printed label facts are absent.');
    }
  }

  static const schema = 'bil.printed-label.nutrition.v1';
  static const carbohydrateSchema = 'bil.printed-label.nutrition.v2';
  static const maximumStorageBytes = 4096;
  final ProductLabelBasis printedBasis;
  final double? printedServingGrams;

  /// Grams on the exact printed basis. null is unknown; zero is known zero.
  /// Independent printed net/available carbohydrate is never total minus fiber.
  final double? netCarbohydratesGrams;
  final String? preparationState;

  final PrintedCarbohydrateBasis? carbohydrateBasis;

  /// The unmodified amount printed on the panel, including an unqualified row.
  final double? declaredCarbohydratesGrams;
  final double? polyolsGrams;

  /// The identified market or label standard as confirmed by the user.
  /// It is provenance and cannot select a carbohydrate convention.
  final String? marketDeclaration;

  bool get hasCarbohydrateDeclaration =>
      carbohydrateBasis != null ||
      declaredCarbohydratesGrams != null ||
      polyolsGrams != null ||
      marketDeclaration != null;

  /// Converts to BIL's fiber-inclusive total for the same printed column.
  double? normalizedTotalCarbohydratesGrams({required double? fiberGrams}) {
    final declared = declaredCarbohydratesGrams;
    if (declared == null) return null;
    return switch (carbohydrateBasis) {
      PrintedCarbohydrateBasis.includesFiber => declared,
      PrintedCarbohydrateBasis.excludesFiber =>
        fiberGrams != null &&
                _validGrams(fiberGrams) &&
                _validGrams(declared + fiberGrams)
            ? declared + fiberGrams
            : null,
      null => null,
    };
  }

  /// Excludes fiber exactly once. The reported polyols are separate evidence.
  double? declaredCarbohydratesExcludingFiberGrams({
    required double? fiberGrams,
  }) {
    final declared = declaredCarbohydratesGrams;
    if (declared == null) return null;
    return switch (carbohydrateBasis) {
      PrintedCarbohydrateBasis.excludesFiber => declared,
      PrintedCarbohydrateBasis.includesFiber =>
        fiberGrams != null && _validGrams(fiberGrams) && fiberGrams <= declared
            ? declared - fiberGrams
            : null,
      null => null,
    };
  }

  static bool _validGrams(double? value) =>
      value == null || (value.isFinite && value >= 0 && value <= 2000);

  double get basisQuantity => printedBasis
      .storageBasis(printedServingGrams: printedServingGrams)
      .amount;
  String get basisUnit =>
      printedBasis.storageBasis(printedServingGrams: printedServingGrams).unit;

  Map<String, Object?> toJson() => {
    'schema': hasCarbohydrateDeclaration ? carbohydrateSchema : schema,
    'printedBasis': printedBasis.name,
    'basisQuantity': basisQuantity,
    'basisUnit': basisUnit,
    if (printedServingGrams != null) 'printedServingGrams': printedServingGrams,
    if (netCarbohydratesGrams != null)
      'netCarbohydratesGrams': netCarbohydratesGrams,
    if (preparationState != null) 'preparationState': preparationState,
    if (carbohydrateBasis != null) 'carbohydrateBasis': carbohydrateBasis!.name,
    if (declaredCarbohydratesGrams != null)
      'declaredCarbohydratesGrams': declaredCarbohydratesGrams,
    if (polyolsGrams != null) 'polyolsGrams': polyolsGrams,
    if (marketDeclaration != null) 'marketDeclaration': marketDeclaration,
  };

  String encodeForStorage() => jsonEncode(toJson());

  static ConfirmedPrintedLabelNutrition decodeFromStorage(String raw) {
    if (utf8.encode(raw).length > maximumStorageBytes) {
      throw const FormatException('Printed label facts exceed storage bound.');
    }
    final data = jsonDecode(raw);
    const required = {'schema', 'printedBasis', 'basisQuantity', 'basisUnit'};
    const allowed = {
      ...required,
      'printedServingGrams',
      'netCarbohydratesGrams',
      'preparationState',
    };
    const carbohydrateFields = {
      'carbohydrateBasis',
      'declaredCarbohydratesGrams',
      'polyolsGrams',
      'marketDeclaration',
    };
    final hasCarbohydrateSchema =
        data is Map && data['schema'] == carbohydrateSchema;
    if (data is! Map ||
        !required.every(data.containsKey) ||
        data.keys.any(
          (key) =>
              !allowed.contains(key) &&
              !(hasCarbohydrateSchema && carbohydrateFields.contains(key)),
        ) ||
        carbohydrateFields.any(
          (key) => data.containsKey(key) && data[key] == null,
        ) ||
        !(hasCarbohydrateSchema || data['schema'] == schema)) {
      throw const FormatException('Invalid printed label facts schema.');
    }
    final basis = ProductLabelBasis.values
        .where((value) => value.name == data['printedBasis'])
        .firstOrNull;
    final rawCarbohydrateBasis = data['carbohydrateBasis'];
    final carbohydrateBasis = PrintedCarbohydrateBasis.values
        .where((basis) => basis.name == rawCarbohydrateBasis)
        .firstOrNull;
    if (basis == null ||
        data['preparationState'] != null &&
            data['preparationState'] is! String ||
        rawCarbohydrateBasis != null && carbohydrateBasis == null ||
        data['marketDeclaration'] != null &&
            data['marketDeclaration'] is! String) {
      throw const FormatException('Invalid printed label basis or state.');
    }
    double? number(String key) {
      final value = data[key];
      if (value == null) return null;
      if (value is! num) {
        throw const FormatException('Invalid printed label number.');
      }
      return value.toDouble();
    }

    final result = ConfirmedPrintedLabelNutrition(
      printedBasis: basis,
      printedServingGrams: number('printedServingGrams'),
      netCarbohydratesGrams: number('netCarbohydratesGrams'),
      carbohydrateBasis: carbohydrateBasis,
      declaredCarbohydratesGrams: number('declaredCarbohydratesGrams'),
      polyolsGrams: number('polyolsGrams'),
      marketDeclaration: data['marketDeclaration'] as String?,
      preparationState: data['preparationState'] as String?,
    );
    if (result.hasCarbohydrateDeclaration != hasCarbohydrateSchema ||
        data['basisQuantity'] is! num ||
        data['basisQuantity'] != result.basisQuantity ||
        data['basisUnit'] != result.basisUnit) {
      throw const FormatException('Printed label basis projection disagrees.');
    }
    return result;
  }
}
