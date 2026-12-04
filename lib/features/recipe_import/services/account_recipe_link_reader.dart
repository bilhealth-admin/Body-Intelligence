import 'public_recipe_page_parser.dart';
import 'recipe_link_reader_contract.dart';
import 'trusted_recipe_parser.dart';

/// Reads public URLs through the BIL service where device HTTP is disallowed.
final class AccountRecipeLinkReader implements RecipeLinkReader {
  const AccountRecipeLinkReader({
    required this.direct,
    required this.invoke,
    required this.relayAllLinks,
  });

  final RecipeLinkReader direct;
  final Future<Object?> Function(Uri url) invoke;
  final bool relayAllLinks;

  bool usesRelay(Uri url) => relayAllLinks || url.scheme == 'http';

  @override
  Future<RecipeLinkPage> fetch(Uri url) async {
    if (!usesRelay(url)) return direct.fetch(url);
    if (!_isRecipeUrl(url) || url.toString().length > 4096) {
      throw const RecipeLinkReadException('invalid_url');
    }
    final payload = await invoke(url.removeFragment());
    if (payload is! Map<String, dynamic>) _badResponse();
    final source = payload['source'];
    final sourceUrl = source is String && source.length <= 4096
        ? Uri.tryParse(source)
        : null;
    final values = payload['recipes'];
    if (sourceUrl == null ||
        !_isRecipeUrl(sourceUrl) ||
        (url.scheme == 'https' && sourceUrl.scheme != 'https') ||
        values is! List ||
        values.length > 12) {
      _badResponse();
    }
    return RecipeLinkPage.structured(
      url: sourceUrl,
      recipes: List.unmodifiable(values.map(_decodeRecipe)),
    );
  }
}

bool _isRecipeUrl(Uri url) =>
    url.hasAuthority &&
    url.host.contains('.') &&
    !url.authority.contains('@') &&
    ((url.scheme == 'http' && url.port == 80) ||
        (url.scheme == 'https' && url.port == 443));

Never _badResponse() =>
    throw const RecipeLinkReadException('unsupported_content');

int? _decodeCount(Object? value, int minimum, int maximum) {
  if (value == null) return null;
  if (value is int && value >= minimum && value <= maximum) return value;
  _badResponse();
}

String _decodeText(Object? value, int maximum) {
  if (value is String && value.isNotEmpty && value.length <= maximum) {
    return value;
  }
  _badResponse();
}

PublicRecipeCandidate _decodeRecipe(Object? raw) {
  if (raw is! Map<String, dynamic>) _badResponse();
  final ingredients = raw['ingredients'];
  final steps = raw['steps'];
  if (ingredients is! List ||
      ingredients.isEmpty ||
      ingredients.length > TrustedRecipeParser.ingredientLimit ||
      steps is! List ||
      steps.isEmpty ||
      steps.length > 100) {
    _badResponse();
  }
  return PublicRecipeCandidate(
    name: _decodeText(raw['name'], 120),
    servings: _decodeCount(raw['servings'], 1, 100),
    prepMinutes: _decodeCount(raw['prep_minutes'], 0, 1440),
    cookMinutes: _decodeCount(raw['cook_minutes'], 0, 2880),
    ingredients: [for (final value in ingredients) _decodeIngredient(value)],
    steps: [for (final value in steps) _decodeText(value, 1000)],
  );
}

PastedRecipeIngredient _decodeIngredient(Object? raw) {
  if (raw is! Map<String, dynamic>) _badResponse();
  final unit = raw['unit'];
  final amount = raw['quantity'];
  if ((unit != null && !TrustedRecipeParser.allowedUnits.contains(unit)) ||
      (amount != null && (amount is! num || !amount.isFinite || amount <= 0))) {
    _badResponse();
  }
  return (
    original: _decodeText(raw['original'], 1000),
    name: _decodeText(raw['name'], 1000),
    quantity: (amount as num?)?.toDouble(),
    unit: unit as String?,
  );
}
