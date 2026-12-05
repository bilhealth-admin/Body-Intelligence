import 'package:body_intelligence_log/features/nutrition/services/food_serving_search_intent.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_entry_fields.dart';

void main() {
  test(
    'shared normalization keeps the existing fractional portion grammar',
    () {
      expect(canonicalNutritionNumberInput('١/٢'), '1/2');
      expect(canonicalNutritionNumberInput('۱ ۱/۲'), '1 1/2');
      expect(parseNutritionNumber('1,000'), isNull);
      expect(parseNutritionNumber('1,000', localeTag: 'en'), 1000);
    },
  );

  test('grouped explicit grams keep magnitude; ambiguity requires review', () {
    final grouped = FoodServingSearchIntent.parse(
      '1,000 g rice',
      localeTag: 'en',
    )!;
    expect(grouped.foodQuery, 'rice');
    expect(grouped.amount, 1000);
    final decimal = FoodServingSearchIntent.parse(
      '1,000 g rice',
      localeTag: 'de',
    )!;
    expect(decimal.amount, 1);
    final ambiguous = FoodServingSearchIntent.parse('1,000 g rice')!;
    expect(ambiguous.foodQuery, 'rice');
    expect(ambiguous.unit, FoodSearchServingUnit.grams);
    expect(ambiguous.amount, isNull);
    expect(ambiguous.requiresAmount, isTrue);
    final ambiguousCount = FoodServingSearchIntent.parse('1,000 pieces dates')!;
    expect(ambiguousCount.requiresAmount, isTrue);
    expect(ambiguousCount.amount, isNull);
    expect(FoodServingSearchIntent.parse('١٬٠٠٠ غرام منسف')!.amount, 1000);
  });

  test(
    'serving qualifiers preserve the exact food and keep missing amounts open',
    () {
      for (final (query, unit) in [
        ('تمر دقلة نور بالجرام', FoodSearchServingUnit.grams),
        ('تمر دقلة نور بالحبة', FoodSearchServingUnit.piece),
        ('Medjool dates by the piece', FoodSearchServingUnit.piece),
      ]) {
        final intent = FoodServingSearchIntent.parse(query)!;
        expect(
          intent.foodQuery,
          query.startsWith('تمر') ? 'تمر دقلة نور' : 'Medjool dates',
        );
        expect(intent.unit, unit);
        expect(intent.amount, isNull);
      }
    },
  );

  test(
    'explicit count or weight keeps the typed amount and food qualifiers',
    () {
      for (final (query, identity, unit, amount) in [
        (
          '٢ حبة من تمر دقلة نور',
          'تمر دقلة نور',
          FoodSearchServingUnit.piece,
          2.0,
        ),
        (
          '۵۰٫۵ غرام تمر بدون سكر',
          'تمر بدون سكر',
          FoodSearchServingUnit.grams,
          50.5,
        ),
        ('2 pieces medjool', 'medjool', FoodSearchServingUnit.piece, 2.0),
        ('50g dates', 'dates', FoodSearchServingUnit.grams, 50.0),
      ]) {
        final intent = FoodServingSearchIntent.parse(query)!;
        expect(intent.foodQuery, identity);
        expect(intent.unit, unit);
        expect(intent.amount, amount);
      }
    },
  );

  test('explicit Arabic quantities before and after the food agree', () {
    for (final (leading, trailing, food, amount, unit) in [
      (
        '٢٠٠ غرام تفاح',
        'تفاح ٢٠٠ غرام',
        'تفاح',
        200.0,
        FoodSearchServingUnit.grams,
      ),
      (
        '١٬٠٠٠ غرام منسف',
        'منسف ١٬٠٠٠ غرام',
        'منسف',
        1000.0,
        FoodSearchServingUnit.grams,
      ),
      (
        '۵۰٫۵ جرام عصير 100%',
        'عصير 100% ۵۰٫۵ جرام',
        'عصير 100%',
        50.5,
        FoodSearchServingUnit.grams,
      ),
      (
        '٢ حبة تمر دقلة نور',
        'تمر دقلة نور ٢ حبة',
        'تمر دقلة نور',
        2.0,
        FoodSearchServingUnit.piece,
      ),
    ]) {
      for (final query in [leading, trailing]) {
        final intent = FoodServingSearchIntent.parse(query)!;
        expect(intent.foodQuery, food, reason: query);
        expect(intent.amount, amount, reason: query);
        expect(intent.unit, unit, reason: query);
        expect(intent.requiresAmount, isFalse, reason: query);
      }
    }
  });

  test('trailing amounts use the same locale for searching and editing', () {
    const query = 'تفاح 1,000 غرام';
    expect(FoodServingSearchIntent.parse(query, localeTag: 'en')!.amount, 1000);
    expect(FoodServingSearchIntent.parse(query, localeTag: 'de')!.amount, 1);
    final ambiguous = FoodServingSearchIntent.parse(query)!;
    expect(ambiguous.foodQuery, 'تفاح');
    expect(ambiguous.requiresAmount, isTrue);
    expect(ambiguous.amount, isNull);

    const overLimit = 'تفاح 123,456 غرام';
    expect(FoodServingSearchIntent.parse(overLimit, localeTag: 'en'), isNull);
    expect(
      FoodServingSearchIntent.foodIdentity(overLimit, localeTag: 'en'),
      overLimit,
    );
  });

  test('package labels and conflicting or invalid amounts remain literal', () {
    for (final query in [
      'Dates 500 g',
      '7UP',
      '100% juice',
      'تفاح -٢ غرام',
      'تفاح - ٢ غرام',
      'تفاح ١ ٢٣٤ غرام',
      'تفاح ٠ غرام',
      'تفاح ١٠٠٠٠١ غرام',
      '٢٠٠ غرام تفاح ٣٠٠ غرام',
      'تفاح ٢٠٠ غرام بالوزن',
      'Yogurt 125 g plain',
      '٢ حبة',
      '0 grams dates',
      '-2 pieces dates',
      '100001 grams dates',
      '2 pieces dates by weight',
      'g dates',
    ]) {
      expect(FoodServingSearchIntent.parse(query), isNull, reason: query);
      expect(FoodServingSearchIntent.foodIdentity(query), query);
    }
  });
}
