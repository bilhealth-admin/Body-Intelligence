import 'package:body_intelligence_log/features/nutrition/domain/printed_nutrition_label_draft.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:flutter_test/flutter_test.dart';

PrintedLabelReading _reading(
  PrintedLabelField field,
  String text, {
  String? unit,
  int image = 0,
  bool uncertain = false,
}) => PrintedLabelReading(
  field: field,
  rawText: text,
  rawUnit: unit,
  imageIndex: image,
  requiresConfirmation: uncertain,
);

PrintedNutritionLabelDraft _draft(List<PrintedLabelReading> readings) =>
    PrintedNutritionLabelDraft.fromReadings(
      readings: [_reading(PrintedLabelField.basis, 'لكل ١٠٠ مل'), ...readings],
    );

void main() {
  test(
    'legacy unspecified and printed net carbohydrate never prefill total',
    () {
      final draft = _draft([
        _reading(PrintedLabelField.carbohydrates, '10', unit: 'g'),
        _reading(PrintedLabelField.netCarbohydrates, '7', unit: 'g'),
        _reading(PrintedLabelField.fiber, '3', unit: 'g'),
      ]);
      expect(draft.prefill(PrintedLabelField.carbohydrates), isNull);
      expect(draft.prefill(PrintedLabelField.totalCarbohydrates), isNull);
      expect(draft.prefill(PrintedLabelField.netCarbohydrates)!.amount, 7);
      expect(
        draft.field(PrintedLabelField.carbohydrates).readings.single.rawText,
        '10',
      );
      final explicit = _draft([
        _reading(PrintedLabelField.totalCarbohydrates, '10', unit: 'g'),
      ]);
      expect(
        explicit.prefill(PrintedLabelField.totalCarbohydrates)!.amount,
        10,
      );
    },
  );

  test(
    'raw and cooked columns keep linkage and cannot mix automatic values',
    () {
      final draft = _draft([
        PrintedLabelReading(
          field: PrintedLabelField.basis,
          rawText: '100 g',
          column: 'raw / 100 g',
        ),
        PrintedLabelReading(
          field: PrintedLabelField.basis,
          rawText: '100 g',
          column: 'cooked / 100 g',
          imageIndex: 1,
        ),
        _reading(PrintedLabelField.fiber, '1', unit: 'g'),
        PrintedLabelReading(
          field: PrintedLabelField.sugar,
          rawText: '8',
          rawUnit: 'g',
          column: 'cooked / 100 g',
        ),
        PrintedLabelReading(
          field: PrintedLabelField.preparationState,
          rawText: 'raw',
          column: 'raw / 100 g',
        ),
        PrintedLabelReading(
          field: PrintedLabelField.preparationState,
          rawText: 'cooked',
          column: 'cooked / 100 g',
          imageIndex: 1,
        ),
        PrintedLabelReading(
          field: PrintedLabelField.protein,
          rawText: '5',
          rawUnit: 'g',
          column: 'raw / 100 g',
        ),
        PrintedLabelReading(
          field: PrintedLabelField.fat,
          rawText: '2',
          rawUnit: 'g',
          column: 'cooked / 100 g',
          imageIndex: 1,
        ),
      ]);
      expect(draft.hasMultipleColumns, isTrue);
      expect(draft.prefill(PrintedLabelField.preparationState), isNull);
      expect(draft.prefill(PrintedLabelField.protein), isNull);
      expect(draft.prefill(PrintedLabelField.fat), isNull);
      expect(
        draft.field(PrintedLabelField.fat).readings.single.column,
        'cooked / 100 g',
      );

      const cooked = (imageIndex: 1, heading: 'cooked / 100 g');
      expect(draft.selectableColumns, hasLength(2));
      expect(
        draft.selectColumn((imageIndex: 0, heading: cooked.heading)),
        isNull,
      );
      final selected = draft.selectColumn(cooked)!;
      expect(
        selected.prefill(PrintedLabelField.basis)!.basis,
        ProductLabelBasis.per100Grams,
      );
      expect(
        selected.prefill(PrintedLabelField.preparationState)!.text,
        'cooked',
      );
      expect(selected.prefill(PrintedLabelField.fat)!.amount, 2);
      for (final field in [
        PrintedLabelField.protein,
        PrintedLabelField.sugar,
        PrintedLabelField.fiber,
      ]) {
        expect(selected.prefill(field), isNull);
      }
      expect(selected.readings, draft.readings);
    },
  );

  test(
    'conflicting preparation even without headers blocks nutrient prefill',
    () {
      final draft = _draft([
        _reading(PrintedLabelField.preparationState, 'raw'),
        _reading(PrintedLabelField.preparationState, 'as prepared', image: 1),
        _reading(PrintedLabelField.totalCarbohydrates, '10', unit: 'g'),
      ]);
      expect(draft.hasMultipleColumns, isFalse);
      expect(draft.prefill(PrintedLabelField.totalCarbohydrates), isNull);
    },
  );

  test('Arabic/Persian digits and decimal comma preserve printed units', () {
    final draft = _draft([
      _reading(PrintedLabelField.energy, '٤١٨٫٤', unit: 'kJ'),
      _reading(PrintedLabelField.protein, '۷,۵', unit: 'غ'),
      _reading(PrintedLabelField.sodium, '٠٫٤', unit: 'g'),
      _reading(PrintedLabelField.barcode, '٠٢١١٣٠٠٧٨٦٢٢'),
    ]);
    expect(
      draft.prefill(PrintedLabelField.basis)!.basis,
      ProductLabelBasis.per100Milliliters,
    );
    final energy = draft.prefill(PrintedLabelField.energy)!;
    expect(energy.amount, 418.4);
    expect(
      energy.energyUnit!.toKilocalories(energy.amount),
      closeTo(100, 1e-9),
    );
    expect(draft.prefill(PrintedLabelField.protein)!.amount, 7.5);
    final sodium = draft.prefill(PrintedLabelField.sodium)!;
    expect(sodium.sodiumUnit!.toMilligrams(sodium.amount), 400);
    expect(draft.prefill(PrintedLabelField.barcode)!.text, '021130078622');
  });

  test(
    'overlapping images retain conflicts instead of using the last value',
    () {
      final readings = [
        _reading(PrintedLabelField.protein, '5', unit: 'g'),
        _reading(PrintedLabelField.protein, '8', unit: 'g', image: 1),
      ];
      final draft = _draft(readings);
      final protein = draft.field(PrintedLabelField.protein);
      expect(protein.hasConflict, isTrue);
      expect(protein.requiresConfirmation, isTrue);
      expect(protein.readings.map((value) => value.rawText), ['5', '8']);
      expect(draft.prefill(PrintedLabelField.protein), isNull);
      expect(draft.prefill(PrintedLabelField.fat), isNull);
    },
  );

  test('conflicting columns block all nutrition prefill', () {
    final draft = _draft([
      _reading(PrintedLabelField.basis, 'per serving', image: 1),
      _reading(PrintedLabelField.energy, '100', unit: 'kcal'),
      _reading(PrintedLabelField.productName, 'Printed product'),
    ]);
    expect(draft.field(PrintedLabelField.basis).hasConflict, isTrue);
    expect(draft.prefill(PrintedLabelField.energy), isNull);
    expect(
      draft.prefill(PrintedLabelField.productName)!.text,
      'Printed product',
    );
  });

  test(
    'unknown/uncertain units and ambiguous thousands marks stay unresolved',
    () {
      for (final reading in [
        _reading(PrintedLabelField.energy, '100'),
        _reading(PrintedLabelField.protein, '1,234', unit: 'g'),
        _reading(PrintedLabelField.protein, '-2', unit: 'g'),
        _reading(PrintedLabelField.protein, '1e2', unit: 'g'),
        _reading(PrintedLabelField.protein, '2 or 3', unit: 'g'),
      ]) {
        final draft = _draft([reading]);
        expect(draft.prefill(reading.field), isNull, reason: reading.rawText);
        expect(draft.field(reading.field).readings.single, same(reading));
      }
    },
  );

  test(
    'tentative valid reading remains editable before final confirmation',
    () {
      final draft = _draft([
        _reading(PrintedLabelField.protein, '2', unit: 'g', uncertain: true),
      ]);
      expect(
        draft.field(PrintedLabelField.protein).requiresConfirmation,
        isTrue,
      );
      expect(draft.prefill(PrintedLabelField.protein)!.amount, 2);
    },
  );

  test('different printed columns cannot silently combine into one food', () {
    final draft = _draft([
      PrintedLabelReading(
        field: PrintedLabelField.energy,
        rawText: '100',
        rawUnit: 'kcal',
        column: 'per 100 ml',
      ),
      PrintedLabelReading(
        field: PrintedLabelField.protein,
        rawText: '2',
        rawUnit: 'g',
        column: 'per serving',
      ),
    ]);
    expect(draft.prefill(PrintedLabelField.energy), isNull);
    expect(draft.prefill(PrintedLabelField.protein), isNull);
    expect(draft.prefill(PrintedLabelField.basis), isNull);
    expect(draft.selectableColumns, isEmpty);
    expect(
      draft.field(PrintedLabelField.protein).readings.single.column,
      'per serving',
    );
  });

  test(
    'salt never becomes sodium; package count never becomes serving mass',
    () {
      final draft = _draft([
        _reading(PrintedLabelField.salt, '1.5', unit: 'g'),
        _reading(PrintedLabelField.packageServings, '4'),
        _reading(PrintedLabelField.printedServingWeight, '170', unit: 'ml'),
      ]);
      expect(draft.prefill(PrintedLabelField.sodium), isNull);
      expect(draft.prefill(PrintedLabelField.salt)!.amount, 1.5);
      expect(draft.prefill(PrintedLabelField.packageServings)!.amount, 4);
      expect(draft.prefill(PrintedLabelField.printedServingWeight), isNull);
      expect(draft.prefill(PrintedLabelField.basis)!.basis!.storageBasis(), (
        amount: 100.0,
        unit: 'ml',
      ));
    },
  );

  test('mass conversion stays explicit and known zero remains known', () {
    final draft = _draft([
      _reading(PrintedLabelField.printedServingWeight, '١٬٥٠٠', unit: 'mg'),
      _reading(PrintedLabelField.protein, '500', unit: 'mg'),
      _reading(PrintedLabelField.sodium, '0', unit: 'mg'),
    ]);
    expect(
      draft
          .prefill(PrintedLabelField.printedServingWeight)!
          .inMassUnit(PrintedLabelUnit.grams),
      1.5,
    );
    expect(
      draft
          .prefill(PrintedLabelField.protein)!
          .inMassUnit(PrintedLabelUnit.grams),
      .5,
    );
    expect(draft.prefill(PrintedLabelField.sodium)!.amount, 0);
  });

  test('invalid ranges do not become editable numeric prefills', () {
    for (final reading in [
      _reading(PrintedLabelField.energy, '10001', unit: 'kcal'),
      _reading(PrintedLabelField.sodium, '1001', unit: 'g'),
      _reading(PrintedLabelField.packageServings, '0'),
      _reading(PrintedLabelField.printedServingWeight, '100001', unit: 'g'),
      _reading(PrintedLabelField.protein, '2001', unit: 'g'),
      _reading(PrintedLabelField.calcium, '1001', unit: 'g'),
    ]) {
      expect(_draft([reading]).prefill(reading.field), isNull);
    }
  });

  test(
    'evidence copies are immutable and provider confidence is validated',
    () {
      final readings = [_reading(PrintedLabelField.productName, 'Original')];
      final text = ['Original image text'];
      final draft = PrintedNutritionLabelDraft.fromReadings(
        readings: readings,
        rawTextByImage: text,
      );
      readings.clear();
      text.clear();
      expect(draft.readings.single.rawText, 'Original');
      expect(draft.rawTextByImage.single, 'Original image text');
      expect(() => draft.readings.clear(), throwsUnsupportedError);
      for (final confidence in [-.1, 1.1, double.nan, double.infinity]) {
        expect(
          () => PrintedLabelReading(
            field: PrintedLabelField.energy,
            rawText: '100',
            confidence: confidence,
          ),
          throwsArgumentError,
        );
      }
    },
  );
}
