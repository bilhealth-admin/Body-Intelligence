part of 'meal_voice_candidate.dart';

const _digits = r'[0-9٠-٩۰-۹]+';
const _fractions = <String, double>{
  '¼': 1 / 4,
  '½': 1 / 2,
  '¾': 3 / 4,
  '⅐': 1 / 7,
  '⅑': 1 / 9,
  '⅒': 1 / 10,
  '⅓': 1 / 3,
  '⅔': 2 / 3,
  '⅕': 1 / 5,
  '⅖': 2 / 5,
  '⅗': 3 / 5,
  '⅘': 4 / 5,
  '⅙': 1 / 6,
  '⅚': 5 / 6,
  '⅛': 1 / 8,
  '⅜': 3 / 8,
  '⅝': 5 / 8,
  '⅞': 7 / 8,
};
final _vulgarQuantity = RegExp('^([0-9]*)\\s*([${_fractions.keys.join()}])\$');
final _writtenFraction = RegExp(
  r'^(?:([0-9]+)\s+)?([0-9]+)\s*[/⁄]\s*([0-9]+)$',
);
const _negativeQuantity = r'(?:[-−]\s*|(?:سالب|minus|negative)\s+)';
final _negativeQuantityPrefix = RegExp(
  '^$_negativeQuantity',
  caseSensitive: false,
);

double? _parseQuantity(String value) {
  final canonical = _canonicalQuantity(value);
  final negative = _negativeQuantityPrefix.firstMatch(canonical);
  final quantity = negative == null
      ? canonical
      : canonical.substring(negative.end);
  final sign = negative == null ? 1.0 : -1.0;
  if (_vulgarQuantity.firstMatch(quantity) case final Match glyph) {
    final whole = glyph.group(1)!;
    return sign *
        ((whole.isEmpty ? 0 : double.parse(whole)) +
            _fractions[glyph.group(2)]!);
  }
  if (_writtenFraction.firstMatch(quantity) case final Match written) {
    final whole = written.group(1);
    final numerator = double.parse(written.group(2)!);
    final denominator = double.parse(written.group(3)!);
    if (denominator == 0 || (whole != null && numerator >= denominator)) {
      return null;
    }
    return sign *
        ((whole == null ? 0 : double.parse(whole)) + numerator / denominator);
  }
  final parsed = double.tryParse(quantity);
  return parsed == null ? null : sign * parsed;
}

String _canonicalQuantity(String value) {
  const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  const persianDigits = '۰۱۲۳۴۵۶۷۸۹';
  return value.replaceAll(RegExp(r'[,٫]'), '.').replaceAllMapped(
    RegExp(r'[٠-٩۰-۹]'),
    (match) {
      final digit = match[0]!;
      final arabicIndex = arabicDigits.indexOf(digit);
      return (arabicIndex >= 0 ? arabicIndex : persianDigits.indexOf(digit))
          .toString();
    },
  );
}
