import 'public_recipe_page_parser.dart';

abstract interface class RecipeLinkReader {
  Future<RecipeLinkPage> fetch(Uri url);
}

final class RecipeLinkPage {
  const RecipeLinkPage({required this.url, required this.html})
    : recipes = null;

  const RecipeLinkPage.structured({required this.url, required this.recipes})
    : html = '';

  final Uri url;
  final String html;
  final List<PublicRecipeCandidate>? recipes;
}

final class RecipeLinkReadException implements Exception {
  const RecipeLinkReadException(this.code);

  final String code;

  @override
  String toString() => code;
}
