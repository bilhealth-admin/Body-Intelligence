import 'dart:convert';

import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'known zero and unknown net remain distinct after storage roundtrip',
    () {
      final zero = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        netCarbohydratesGrams: 0,
        preparationState: 'cooked',
      );
      final unknown = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        preparationState: 'cooked',
      );
      expect(
        ConfirmedPrintedLabelNutrition.decodeFromStorage(
          zero.encodeForStorage(),
        ).netCarbohydratesGrams,
        0,
      );
      expect(
        ConfirmedPrintedLabelNutrition.decodeFromStorage(
          unknown.encodeForStorage(),
        ).netCarbohydratesGrams,
        isNull,
      );
      expect(zero.toJson()['netCarbohydratesGrams'], 0);
      expect(unknown.toJson().containsKey('netCarbohydratesGrams'), isFalse);
    },
  );

  test(
    'exact selected label basis survives without a volume density or inferred serving weight',
    () {
      for (final (basis, grams, amount, unit) in [
        (ProductLabelBasis.per100Grams, null, 100.0, 'g'),
        (ProductLabelBasis.per100Milliliters, null, 100.0, 'ml'),
        (ProductLabelBasis.perServing, null, 1.0, 'serving'),
        (ProductLabelBasis.perServing, 170.0, 170.0, 'g'),
      ]) {
        final value = ConfirmedPrintedLabelNutrition(
          printedBasis: basis,
          printedServingGrams: grams,
          netCarbohydratesGrams: 7.5,
          preparationState: 'as prepared',
        );
        final reopened = ConfirmedPrintedLabelNutrition.decodeFromStorage(
          value.encodeForStorage(),
        );
        expect((reopened.basisQuantity, reopened.basisUnit), (amount, unit));
        expect(reopened.printedServingGrams, grams);
        expect(reopened.netCarbohydratesGrams, 7.5);
        expect(reopened.preparationState, 'as prepared');
      }
    },
  );

  test('old printed net retains its exact v1 storage shape', () {
    final value = ConfirmedPrintedLabelNutrition(
      printedBasis: ProductLabelBasis.perServing,
      netCarbohydratesGrams: 3.5,
    );
    expect(value.toJson().keys.toSet(), {
      'schema',
      'printedBasis',
      'basisQuantity',
      'basisUnit',
      'netCarbohydratesGrams',
    });
    expect(value.toJson()['schema'], ConfirmedPrintedLabelNutrition.schema);
    expect(value.hasCarbohydrateDeclaration, isFalse);
  });

  test(
    'declared market and panel basis normalize fiber once and retain polyols',
    () {
      for (final (basis, printed) in [
        (PrintedCarbohydrateBasis.includesFiber, 23.0),
        (PrintedCarbohydrateBasis.excludesFiber, 20.0),
      ]) {
        final original = ConfirmedPrintedLabelNutrition(
          printedBasis: ProductLabelBasis.per100Milliliters,
          carbohydrateBasis: basis,
          declaredCarbohydratesGrams: printed,
          polyolsGrams: 4,
          marketDeclaration: '  Market printed on this panel  ',
          netCarbohydratesGrams: 16,
        );
        final saved = original.encodeForStorage();
        final restored = ConfirmedPrintedLabelNutrition.decodeFromStorage(
          saved,
        );
        expect(restored.encodeForStorage(), saved);
        expect(
          restored.toJson()['schema'],
          ConfirmedPrintedLabelNutrition.carbohydrateSchema,
        );
        expect(restored.basisUnit, 'ml');
        expect(restored.carbohydrateBasis, basis);
        expect(restored.declaredCarbohydratesGrams, printed);
        expect(restored.marketDeclaration, 'Market printed on this panel');
        expect(restored.normalizedTotalCarbohydratesGrams(fiberGrams: 3), 23);
        expect(
          restored.declaredCarbohydratesExcludingFiberGrams(fiberGrams: 3),
          20,
        );
        expect(restored.polyolsGrams, 4);
        expect(restored.netCarbohydratesGrams, 16);
      }
    },
  );

  test('unqualified, missing and zero evidence are distinct', () {
    final unqualified = ConfirmedPrintedLabelNutrition(
      printedBasis: ProductLabelBasis.per100Grams,
      declaredCarbohydratesGrams: 8,
      marketDeclaration: 'EU reference',
    );
    expect(
      unqualified.normalizedTotalCarbohydratesGrams(fiberGrams: 3),
      isNull,
    );
    expect(
      unqualified.declaredCarbohydratesExcludingFiberGrams(fiberGrams: 3),
      isNull,
    );
    expect(unqualified.polyolsGrams, isNull);

    final available = ConfirmedPrintedLabelNutrition(
      printedBasis: ProductLabelBasis.perServing,
      carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
      declaredCarbohydratesGrams: 0,
      polyolsGrams: 0,
    );
    expect(
      available.normalizedTotalCarbohydratesGrams(fiberGrams: null),
      isNull,
    );
    expect(available.normalizedTotalCarbohydratesGrams(fiberGrams: 0), 0);
    expect(
      available.declaredCarbohydratesExcludingFiberGrams(fiberGrams: null),
      0,
    );
    expect(available.toJson()['polyolsGrams'], 0);
  });

  test(
    'v2 validates new fields while rejecting attempts to attach them to v1',
    () {
      final v1 = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.perServing,
        preparationState: 'cooked',
      ).toJson();
      final v2 = {
        ...v1,
        'schema': ConfirmedPrintedLabelNutrition.carbohydrateSchema,
        'carbohydrateBasis': 'excludesFiber',
        'declaredCarbohydratesGrams': 10,
      };
      for (final invalid in [
        {...v1, 'polyolsGrams': 0},
        {...v1, 'schema': ConfirmedPrintedLabelNutrition.carbohydrateSchema},
        {...v2, 'carbohydrateBasis': 'guessFromLocale'},
        {...v2, 'declaredCarbohydratesGrams': '10'},
        {...v2, 'polyolsGrams': -1},
        {...v2, 'polyolsGrams': null},
        {...v2, 'marketDeclaration': 'Label\nsecond line'},
      ]) {
        expect(
          () => ConfirmedPrintedLabelNutrition.decodeFromStorage(
            jsonEncode(invalid),
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'absent additional facts use an absent outer DTO rather than an empty persisted contract',
    () {
      expect(
        () => ConfirmedPrintedLabelNutrition(
          printedBasis: ProductLabelBasis.per100Grams,
        ),
        throwsFormatException,
      );
      expect(
        () => ConfirmedPrintedLabelNutrition(
          printedBasis: ProductLabelBasis.per100Grams,
          preparationState: '  ',
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'negative nonfinite or excessive net values and invalid serving weights are rejected',
    () {
      for (final amount in [-1.0, double.nan, double.infinity, 2000.001]) {
        expect(
          () => ConfirmedPrintedLabelNutrition(
            printedBasis: ProductLabelBasis.per100Grams,
            netCarbohydratesGrams: amount,
          ),
          throwsFormatException,
        );
      }
      for (final amount in [0.0, -1.0, double.nan, double.infinity, 100001.0]) {
        expect(
          () => ConfirmedPrintedLabelNutrition(
            printedBasis: ProductLabelBasis.perServing,
            printedServingGrams: amount,
            netCarbohydratesGrams: 1,
          ),
          throwsFormatException,
        );
      }
      expect(
        () => ConfirmedPrintedLabelNutrition(
          printedBasis: ProductLabelBasis.per100Milliliters,
          printedServingGrams: 100,
          netCarbohydratesGrams: 1,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'preparation is bounded canonical text and unknown remains optional',
    () {
      final value = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        netCarbohydratesGrams: 1,
        preparationState: '  مطبوخ  ',
      );
      expect(value.preparationState, 'مطبوخ');
      for (final state in ['a' * 121, 'cooked\nraw']) {
        expect(
          () => ConfirmedPrintedLabelNutrition(
            printedBasis: ProductLabelBasis.per100Grams,
            preparationState: state,
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'stored schema unknown keys wrong numeric types and contradictory basis are rejected',
    () {
      final valid = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.perServing,
        printedServingGrams: 170,
        netCarbohydratesGrams: 1,
      ).toJson();
      for (final delta in <Map<String, Object?>>[
        {'schema': 'bil.gemini.fake'},
        {'newField': 1},
        {'printedBasis': 'unknown'},
        {'basisQuantity': 100},
        {'basisUnit': 'ml'},
        {'netCarbohydratesGrams': '1'},
        {'preparationState': 42},
        {'netCarbohydratesGrams': null},
      ]) {
        expect(
          () => ConfirmedPrintedLabelNutrition.decodeFromStorage(
            jsonEncode({...valid, ...delta}),
          ),
          throwsFormatException,
        );
      }
      expect(
        () => ConfirmedPrintedLabelNutrition.decodeFromStorage(' ' * 4097),
        throwsFormatException,
      );
      expect(
        () => ConfirmedPrintedLabelNutrition.decodeFromStorage('[]'),
        throwsFormatException,
      );
    },
  );
}
