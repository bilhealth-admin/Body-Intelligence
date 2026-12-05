import '../../../shared/utils/localized_number_input.dart';

enum FoodSearchServingUnit { grams, piece }

/// Splits an explicit amount or serving qualifier from the food identity.
/// The quantity stays with the picker so a search hit cannot imply a save.
final class FoodServingSearchIntent {
  const FoodServingSearchIntent._(
    this.foodQuery,
    this.unit,
    this.amount, {
    this.requiresAmount = false,
  });

  final String foodQuery;
  final FoodSearchServingUnit unit;
  final double? amount;
  final bool requiresAmount;

  static const _arabicGrams = r'غرام(?:ات)?|جرام(?:ات)?';
  static const _arabicPieces = r'حبة|حبه|حبات|قطعة|قطعه|قطع';
  static const _grams = 'g|grams?|$_arabicGrams|جم|غ';
  static const _pieces = 'pieces?|$_arabicPieces';
  static const _digits = r'[0-9٠-٩۰-۹]';
  static const _amount = '$_digits+(?:[.,٫٬]$_digits+)*';
  static final _prefix = RegExp(
    '^($_amount)'
    r'\s*'
    '($_grams|$_pieces)'
    r'\s+(?:(?:of|من)\s+)?(.+)$',
    caseSensitive: false,
    unicode: true,
  );
  // A terminal English g/grams label can be the product's own package size.
  // Accept only the spelled-out Arabic units in this position.
  static final _arabicAmountSuffix = RegExp(
    r'^(.+?)\s+'
    '($_amount)'
    r'\s*'
    '($_arabicGrams|$_arabicPieces)'
    r'$',
    unicode: true,
  );
  static final _unfinishedNumber = RegExp(
    '(?:^|\\s)$_digits+\$|'
    r'[+−±-]$',
    unicode: true,
  );
  static final _suffix = RegExp(
    r'^(.+?)\s+(بالغرام|بالجرام|بالوزن|بالحبة|بالحبه|بالقطعة|بالقطعه|'
    r'by\s+(?:weight|(?:the\s+)?grams?|(?:the\s+)?piece|count))$',
    caseSensitive: false,
    unicode: true,
  );
  static final _gramUnit = RegExp(
    '^(?:$_grams)'
    r'$',
    caseSensitive: false,
  );
  static final _pieceSuffix = RegExp(
    r'^(?:بالحبة|بالحبه|بالقطعة|بالقطعه|by\s+(?:(?:the\s+)?piece|count))$',
    caseSensitive: false,
  );

  static FoodServingSearchIntent? parse(String query, {String? localeTag}) {
    final text = query.trim();
    if (_prefix.firstMatch(text) case final match?) {
      return _explicitAmount(
        food: match.group(3)!.trim(),
        amountText: match.group(1)!,
        unitText: match.group(2)!,
        localeTag: localeTag,
      );
    }
    if (_arabicAmountSuffix.firstMatch(text) case final match?) {
      final food = match.group(1)!.trim();
      if (_unfinishedNumber.hasMatch(food)) return null;
      return _explicitAmount(
        food: food,
        amountText: match.group(2)!,
        unitText: match.group(3)!,
        localeTag: localeTag,
      );
    }
    if (_suffix.firstMatch(text) case final match?) {
      final food = match.group(1)!.trim();
      if (!_hasFood(food) || _arabicAmountSuffix.hasMatch(food)) return null;
      final unit = _pieceSuffix.hasMatch(match.group(2)!)
          ? FoodSearchServingUnit.piece
          : FoodSearchServingUnit.grams;
      return FoodServingSearchIntent._(food, unit, null);
    }
    return null;
  }

  static FoodServingSearchIntent? _explicitAmount({
    required String food,
    required String amountText,
    required String unitText,
    required String? localeTag,
  }) {
    if (!_hasFood(food) ||
        _suffix.hasMatch(food) ||
        _arabicAmountSuffix.hasMatch(food)) {
      return null;
    }
    final amount = parseLocalizedNumber(amountText, localeTag: localeTag);
    if (amount != null && (amount <= 0 || amount > 100000)) return null;
    final unit = _gramUnit.hasMatch(unitText)
        ? FoodSearchServingUnit.grams
        : FoodSearchServingUnit.piece;
    // Keep the identity and ask for an amount when its separator is ambiguous.
    return FoodServingSearchIntent._(
      food,
      unit,
      amount,
      requiresAmount: amount == null,
    );
  }

  static final _letter = RegExp(r'\p{L}', unicode: true);
  static bool _hasFood(String food) => _letter.hasMatch(food);

  static String foodIdentity(String query, {String? localeTag}) =>
      parse(query, localeTag: localeTag)?.foodQuery ?? query;
}
