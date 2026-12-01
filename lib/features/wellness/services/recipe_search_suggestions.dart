import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../nutrition/services/food_search_normalizer.dart';
import '../repositories/recipe_release_repository.dart';

final recipeReleaseRepositoryProvider = Provider<RecipeReleaseRepository>(
  (_) => RecipeReleaseRepository(),
);

final recipeSearchSuggestionsProvider = FutureProvider<RecipeSearchSuggestions>(
  (ref) {
    return RecipeSearchSuggestions.load(
      ref.watch(recipeReleaseRepositoryProvider),
    );
  },
);

typedef _IndexedTitle = ({String id, String phrase});

/// Name-only lookup against the shipped library. Generic terms never select
/// one recipe simply because the member has excluded the remaining matches.
final class RecipeSearchSuggestions {
  RecipeSearchSuggestions._(this._recipes, this._titlesByWord);

  final Map<String, RecipeCatalogSummary> _recipes;
  final Map<String, List<_IndexedTitle>> _titlesByWord;

  static Future<RecipeSearchSuggestions> load(
    RecipeReleaseRepository repository,
  ) async {
    final recipes = await repository.loadIndex();
    final titlesByWord = await compute(_indexTitles, [
      for (final recipe in recipes)
        (
          id: recipe.id,
          titles: [recipe.id, recipe.title, ...recipe.localizedTitles.values],
        ),
    ], debugLabel: 'recipe search title index');
    return RecipeSearchSuggestions._({
      for (final recipe in recipes) recipe.id: recipe,
    }, titlesByWord);
  }

  RecipeCatalogSummary? uniqueMatch(String query) {
    final phrase = FoodSearchNormalizer.normalize(query);
    if (phrase.runes.length < 2) return null;

    final words = phrase.split(' ');
    final titleEntries = _titlesByWord[words.first];
    if (titleEntries == null) return null;

    String? match;
    for (final entry in titleEntries) {
      if (!entry.phrase.contains(' $phrase ')) continue;
      if (match != null && match != entry.id) return null;
      match = entry.id;
    }
    return _recipes[match];
  }
}

Map<String, List<_IndexedTitle>> _indexTitles(
  List<({String id, List<String> titles})> recipes,
) {
  final words = <String, List<_IndexedTitle>>{};
  for (final recipe in recipes) {
    final phrases = recipe.titles
        .map(FoodSearchNormalizer.normalize)
        .where((phrase) => phrase.isNotEmpty)
        .toSet();
    for (final phrase in phrases) {
      final entry = (id: recipe.id, phrase: ' $phrase ');
      for (final word in phrase.split(' ').toSet()) {
        words.putIfAbsent(word, () => []).add(entry);
      }
    }
  }
  return words;
}
