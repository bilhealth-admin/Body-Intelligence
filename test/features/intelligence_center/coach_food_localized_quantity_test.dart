import 'package:body_intelligence_log/features/intelligence_center/food_flow/coach_food_turn_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = CoachFoodTurnParser();
  final date = DateTime(2026, 12, 5, 12);
  for (final input in [
    'سجل ٢٠٠ غرام منسف',
    'سجل منسف ٢٠٠ غرام',
    'سجل ۲۰۰ غرام منسف',
    'سجل منسف ۲۰۰ غرام',
    'Log 200 g mansaf',
    'Log mansaf 200 g',
  ]) {
    test('declared food quantity is visible in either position: $input', () {
      final parsed = parser.parse(input, referenceLocal: date, localeTag: 'ar');
      expect(parsed.kind, CoachFoodTurnKind.log);
      expect(parsed.items.single.amount, 200);
      expect(parsed.items.single.unit, 'g');
      expect(
        parsed.items.single.concept,
        input.startsWith('Log') ? 'mansaf' : 'منسف',
      );
    });
  }

  test(
    'grouped mass and decimal comma are distinct before food confirmation',
    () {
      for (final input in ['Log 1,000 g rice', 'Log rice 1,000 g']) {
        expect(
          parser
              .parse(input, referenceLocal: date, localeTag: 'en')
              .items
              .single
              .amount,
          1000,
        );
        expect(
          parser
              .parse(input, referenceLocal: date, localeTag: 'de')
              .items
              .single
              .amount,
          1,
        );
        final ambiguous = parser.parse(input, referenceLocal: date);
        expect(ambiguous.items.single.concept, 'rice');
        expect(ambiguous.items.single.amount, isNull);
      }
      expect(
        parser
            .parse('سجل ١٬٠٠٠٫٥ غرام منسف', referenceLocal: date)
            .items
            .single
            .amount,
        1000.5,
      );
    },
  );

  test('plain food and package text still declare no Coach write', () {
    for (final input in ['٢٠٠ غرام منسف', 'منسف ٢٠٠ غرام', 'Dates 500 g']) {
      expect(
        parser.parse(input, referenceLocal: date).kind,
        CoachFoodTurnKind.none,
      );
    }
  });
}
