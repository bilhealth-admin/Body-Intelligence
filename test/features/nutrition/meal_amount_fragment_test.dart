import 'package:test/test.dart';

import 'package:body_intelligence_log/features/nutrition/services/meal_voice_candidate.dart';

void main() {
  for (final (raw, amount, unit) in const [
    ('0.5 kg', .5, 'kg'),
    ('معلقتين شاي', 2.0, 'tsp'),
    ('ملعقة كبيرة', 1.0, 'tbsp'),
  ]) {
    test('keeps the amount and opens review without a catalog query: $raw', () {
      for (final candidate in [
        MealVoiceCandidateParser.parse(transcript: raw, localeId: 'ar'),
        MealVoiceCandidateParser.parseTyped(phrase: raw, localeId: 'ar'),
      ]) {
        expect(candidate.originalTranscript, raw);
        expect(candidate.foodQuery, isEmpty);
        expect(candidate.hasMealReview, isTrue);
        expect(candidate.reviewItems.single.foodQuery, isEmpty);
        expect(candidate.reviewItems.single.amount, amount);
        expect(candidate.reviewItems.single.unit, unit);
      }
    });
  }

  test(
    '0.5 kg resolves to 500 grams only after selecting a mass-based food',
    () {
      final row = MealVoiceCandidateParser.amountOnlyReviewItem('0.5 kg')!;
      expect(
        row.resolveReviewedPortion(
          enteredAmount: row.amount,
          selectedUnit: 'g',
          selectedBasisAmount: 100,
        ),
        (quantity: 500.0, quantityInGrams: true),
      );
      expect(
        row.resolveReviewedPortion(
          enteredAmount: row.amount,
          selectedUnit: 'cup',
          selectedBasisAmount: 1,
        ),
        isNull,
      );
    },
  );

  test('two teaspoons cannot be logged as tablespoons or inferred grams', () {
    final row = MealVoiceCandidateParser.amountOnlyReviewItem('معلقتين شاي')!;
    expect(
      row.resolveReviewedPortion(
        enteredAmount: row.amount,
        selectedUnit: 'tsp',
        selectedBasisAmount: 1,
      ),
      (quantity: 2.0, quantityInGrams: false),
    );
    for (final incompatible in ['tbsp', 'g', 'ml', 'cup']) {
      expect(
        row.resolveReviewedPortion(
          enteredAmount: row.amount,
          selectedUnit: incompatible,
          selectedBasisAmount: 1,
        ),
        isNull,
      );
    }
  });

  test(
    'a tablespoon requires its documented volume, never a gram estimate',
    () {
      final row = MealVoiceCandidateParser.amountOnlyReviewItem('ملعقة كبيرة')!;
      expect(
        row.resolveReviewedPortion(
          enteredAmount: row.amount,
          selectedUnit: 'tablespoon',
          selectedBasisAmount: 1,
        ),
        (quantity: 1.0, quantityInGrams: false),
      );
      for (final incompatible in ['g', 'kg', 'ml', 'tsp', 'unknown']) {
        expect(
          row.resolveReviewedPortion(
            enteredAmount: row.amount,
            selectedUnit: incompatible,
            selectedBasisAmount: 100,
          ),
          isNull,
        );
      }
    },
  );

  test(
    'missing unit does not allow a numeric amount to become grams silently',
    () {
      for (final raw in ['١٢', '1 1/2', 'معلقتين', '0.5 k']) {
        final row = MealVoiceCandidateParser.amountOnlyReviewItem(raw)!;
        expect(row.foodQuery, isEmpty);
        expect(row.amount, isNotNull);
        expect(row.unit, isNull);
        expect(row.requiresExplicitUnitConfirmation, isTrue);
        expect(
          row.resolveReviewedPortion(
            enteredAmount: row.amount,
            selectedUnit: 'g',
            selectedBasisAmount: 100,
          ),
          isNull,
        );
        expect(
          row.resolveReviewedPortion(
            enteredAmount: row.amount,
            selectedUnit: 'g',
            selectedBasisAmount: 100,
            unitConfirmed: true,
          ),
          (quantity: row.amount!, quantityInGrams: true),
        );
      }
    },
  );

  test('unit-only and unfinished textual fragments remain out of search', () {
    for (final raw in [
      'kg',
      'tsp',
      '1/',
      '3/0 g',
      '0.',
      'ملعقة',
      'ملعقة كبيرة.',
      'نصف',
    ]) {
      expect(
        MealVoiceCandidateParser.amountOnlyReviewItem(raw)?.foodQuery,
        isEmpty,
        reason: raw,
      );
    }
    final unitOnly = MealVoiceCandidateParser.amountOnlyReviewItem('kg')!;
    expect(unitOnly.amount, isNull);
    expect(unitOnly.unit, 'kg');
  });

  test(
    'full food labels, brands, and validated product codes stay searchable',
    () {
      for (final raw in [
        '7Up',
        'ONE Bar',
        'two ingredient crackers',
        '100% juice',
        '0.5 kg Boutique Rice',
        'شاي',
        'ملعقة شاي عسل',
        '036000291452',
      ]) {
        expect(MealVoiceCandidateParser.amountOnlyReviewItem(raw), isNull);
      }
      final normalVoice = MealVoiceCandidateParser.parse(
        transcript: '0.5 kg Merrow Oats',
        localeId: 'en',
      );
      expect(normalVoice.foodQuery, 'Merrow Oats');
      expect(normalVoice.massPortion, (amount: .5, unit: 'kg'));
    },
  );

  test(
    'an amount-only clause in typed input remains a separate review row',
    () {
      final candidate = MealVoiceCandidateParser.parseTyped(
        phrase: 'Apricot\n0.5 kg',
        localeId: 'en',
      );
      expect(candidate.pendingReviewItems.length, 2);
      expect(candidate.pendingReviewItems.first.foodQuery, 'Apricot');
      final missingFood = candidate.pendingReviewItems.last;
      expect(missingFood.foodQuery, isEmpty);
      expect(missingFood.amount, .5);
      expect(missingFood.unit, 'kg');
    },
  );
}
