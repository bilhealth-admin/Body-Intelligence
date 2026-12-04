import 'package:body_intelligence_log/shared/utils/localized_number_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Arabic, Persian and English digits preserve the entered magnitude', () {
    for (final input in ['١٧٥', '۱۷۵', '175']) {
      expect(parseLocalizedNumber(input), 175, reason: input);
    }
    for (final input in ['٧٢٫٥', '۷۲٫۵', '72.5', '72,5']) {
      expect(parseLocalizedNumber(input), 72.5, reason: input);
    }
    for (final input in ['١٦', '۱۶', '16']) {
      expect(parseLocalizedInteger(input), 16, reason: input);
    }
  });

  test(
    'grouping and decimals use explicit separators or the supplied locale',
    () {
      expect(parseLocalizedNumber('1,000', localeTag: 'en'), 1000);
      expect(parseLocalizedNumber('1,000', localeTag: 'de'), 1);
      expect(parseLocalizedNumber('1.000', localeTag: 'de'), 1000);
      expect(parseLocalizedNumber('1,000.5', localeTag: 'en'), 1000.5);
      expect(parseLocalizedNumber('1.000,5', localeTag: 'de'), 1000.5);
      expect(parseLocalizedNumber('١٬٠٠٠٫٥'), 1000.5);
      expect(parseLocalizedNumber('۱٬۰۰۰٫۵'), 1000.5);
      expect(parseLocalizedNumber('١٫٠٠٠'), 1);
      expect(parseLocalizedNumber('1,000'), isNull);
      expect(parseLocalizedNumber('1,00,000', localeTag: 'en'), isNull);
      expect(parseLocalizedNumber('١٬٠٠'), isNull);
    },
  );

  test('invalid and fractional fasting input is not coerced to an integer', () {
    for (final input in ['', 'not a number', 'NaN', 'Infinity', '١٦٫٥']) {
      expect(parseLocalizedInteger(input), isNull, reason: input);
    }
  });
}
