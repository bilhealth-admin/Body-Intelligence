import 'package:intl/intl.dart';

/// Normalizes user-entered numbers without guessing an ambiguous comma.
/// A UI/command locale disambiguates 1,000; an unambiguous decimal comma such
/// as 72,5 remains accepted for existing keyboards. Arabic separators are
/// explicit and do not depend on the surrounding interface language.
String? canonicalLocalizedNumberInput(String input, {String? localeTag}) {
  var value = normalizeLocalizedNumberDigits(input);
  if (value.isEmpty) return null;
  final explicitDecimal = value.contains('٫');
  if (explicitDecimal && (value.contains('.') || value.contains(','))) {
    return null;
  }
  if (value.contains('٬')) {
    final parts = value.split('٫');
    if (parts.length > 2 || !_groupedInteger(parts.first, '٬')) return null;
    value = value.replaceAll('٬', '');
  }
  value = value.replaceAll('٫', '.');
  // The exponent is not a grouping/decimal separator. Keep the existing
  // numeric-field syntax, while the command grammars remain more restrictive.
  final exponent = RegExp(r'[eE][+-]?\d+$').firstMatch(value);
  final suffix = exponent?.group(0) ?? '';
  if (exponent != null) value = value.substring(0, exponent.start);
  final comma = value.contains(',');
  final dot = value.contains('.');
  if (comma && dot) {
    final decimal = value.lastIndexOf(',') > value.lastIndexOf('.') ? ',' : '.';
    final group = decimal == ',' ? '.' : ',';
    final parts = value.split(decimal);
    if (parts.length != 2 ||
        !_groupedInteger(parts.first, group) ||
        !RegExp(r'^\d+$').hasMatch(parts.last)) {
      return null;
    }
    value = '${parts.first.replaceAll(group, '')}.${parts.last}';
  } else if (comma || (dot && !explicitDecimal)) {
    final separator = comma ? ',' : '.';
    final parts = value.split(separator);
    final grouped = _groupedInteger(value, separator);
    String? localeDecimal, localeGroup;
    if (localeTag != null && localeTag.trim().isNotEmpty) {
      try {
        final symbols = NumberFormat.decimalPattern(
          localeTag.replaceAll('-', '_'),
        ).symbols;
        localeDecimal = symbols.DECIMAL_SEP;
        localeGroup = symbols.GROUP_SEP;
      } on ArgumentError {
        // An unknown locale must not silently choose a grouping convention.
      }
    }
    if (parts.length > 2) {
      if (!grouped || localeDecimal == separator) return null;
      value = value.replaceAll(separator, '');
    } else if (grouped && localeGroup == separator) {
      value = value.replaceAll(separator, '');
    } else if (comma && grouped && localeDecimal != separator) {
      return null;
    } else {
      value = value.replaceAll(separator, '.');
    }
  }
  final canonical = '$value$suffix';
  final number = double.tryParse(canonical);
  return number != null && number.isFinite ? canonical : null;
}

bool _groupedInteger(String value, String separator) => RegExp(
  '^[+-]?[0-9]{1,3}(?:${RegExp.escape(separator)}[0-9]{3})+\$',
).hasMatch(value);

String normalizeLocalizedNumberDigits(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩', persian = '۰۱۲۳۴۵۶۷۸۹';
  return input.trim().replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
    final digit = match[0]!;
    return '${arabic.contains(digit) ? arabic.indexOf(digit) : persian.indexOf(digit)}';
  });
}

double? parseLocalizedNumber(String input, {String? localeTag}) {
  final canonical = canonicalLocalizedNumberInput(input, localeTag: localeTag);
  return canonical == null ? null : double.tryParse(canonical);
}

int? parseLocalizedInteger(String input, {String? localeTag}) {
  final number = parseLocalizedNumber(input, localeTag: localeTag);
  if (number == null || number != number.truncateToDouble()) return null;
  return number.toInt();
}
