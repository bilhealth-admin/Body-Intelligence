import 'food_search_normalizer.dart';

enum FoodSearchServingUnit { grams, piece }

/// Splits an explicit amount or serving qualifier from the food identity.
/// The quantity stays with the picker so a search hit cannot imply a save.
final class FoodServingSearchIntent {
  const FoodServingSearchIntent._(this.foodQuery, this.unit, this.amount);

  final String foodQuery;
  final FoodSearchServingUnit unit;
  final double? amount;

  static const _grams = r'g|grams?|غرام(?:ات)?|جرام(?:ات)?|جم|غ';
  static const _pieces = r'pieces?|حبة|حبه|حبات|قطعة|قطعه|قطع';
  static final _prefix = RegExp(
    r'^([0-9٠-٩۰-۹]+(?:[.,٫][0-9٠-٩۰-۹]+)?)\s*'
    '($_grams|$_pieces)'
    r'\s+(?:(?:of|من)\s+)?(.+)$',
    caseSensitive: false,
    unicode: true,
  );
  static final _suffix = RegExp(
    r'^(.+?)\s+(بالغرام|بالجرام|بالوزن|بالحبة|بالحبه|بالقطعة|بالقطعه|'
    r'by\s+(?:weight|(?:the\s+)?grams?|(?:the\s+)?piece|count))$',
    caseSensitive: false,
    unicode: true,
  );
  static final _gramPrefix = RegExp(
    '^(?:$_grams)'
    r'$',
    caseSensitive: false,
  );
  static final _pieceSuffix = RegExp(
    r'^(?:بالحبة|بالحبه|بالقطعة|بالقطعه|by\s+(?:(?:the\s+)?piece|count))$',
    caseSensitive: false,
  );

  static FoodServingSearchIntent? parse(String query) {
    final text = query.trim();
    if (_prefix.firstMatch(text) case final match?) {
      final food = match.group(3)!.trim();
      final amount = double.tryParse(
        FoodSearchNormalizer.normalizeDigits(
          match.group(1)!,
        ).replaceAll(RegExp(r'[,٫]'), '.'),
      );
      if (!_hasFood(food) ||
          _suffix.hasMatch(food) ||
          amount == null ||
          !amount.isFinite ||
          amount <= 0 ||
          amount > 100000) {
        return null;
      }
      final unit = _gramPrefix.hasMatch(match.group(2)!)
          ? FoodSearchServingUnit.grams
          : FoodSearchServingUnit.piece;
      return FoodServingSearchIntent._(food, unit, amount);
    }
    if (_suffix.firstMatch(text) case final match?) {
      final food = match.group(1)!.trim();
      if (!_hasFood(food)) return null;
      final unit = _pieceSuffix.hasMatch(match.group(2)!)
          ? FoodSearchServingUnit.piece
          : FoodSearchServingUnit.grams;
      return FoodServingSearchIntent._(food, unit, null);
    }
    return null;
  }

  static final _letter = RegExp(r'\p{L}', unicode: true);
  static bool _hasFood(String food) => _letter.hasMatch(food);

  static String foodIdentity(String query) => parse(query)?.foodQuery ?? query;
}
