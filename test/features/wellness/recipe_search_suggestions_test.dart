import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:body_intelligence_log/features/wellness/services/recipe_search_suggestions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'shipped titles are unique, cached, and independent of recipe details',
    () async {
      final bundle = _RecipeAssets();
      final repository = RecipeReleaseRepository(bundle: bundle);
      final container = ProviderContainer(
        overrides: [
          recipeReleaseRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final pending = container.read(recipeSearchSuggestionsProvider.future);
      expect(
        container.read(recipeSearchSuggestionsProvider.future),
        same(pending),
      );
      final suggestions = await pending;
      for (final query in [
        'كشري.',
        'كشري مصري',
        'Egyptian koshary',
        'koshary',
        'koshari',
      ]) {
        final hit = suggestions.uniqueMatch(query);
        expect(hit?.id, 'egyptian-koshari', reason: query);
        expect(hit?.titleFor('ar'), 'كشري مصري');
      }
      for (final query in ['', 'rice', 'dinner', 'chicken', 'كش', 'оша']) {
        expect(suggestions.uniqueMatch(query), isNull, reason: query);
      }
      final koshari = suggestions.uniqueMatch('كشري')!;
      expect(koshari.isCompatibleWith(const DietaryPreferences()), isTrue);
      expect(
        koshari.isCompatibleWith(
          const DietaryPreferences(excludedIngredients: {'rice'}),
        ),
        isFalse,
      );
      expect(
        await container.read(recipeSearchSuggestionsProvider.future),
        same(suggestions),
      );
      expect(
        bundle.reads,
        unorderedEquals([
          'assets/catalogs/recipes/v1/release-manifest.json',
          'assets/catalogs/recipes/v1/recipe-index.json',
          'assets/catalogs/recipes/v1/recipe-images.json',
          'assets/catalogs/recipes/v1/recipe-provenance.json',
          'assets/catalogs/recipes/v1/recipe-dietary-index.json',
        ]),
      );
    },
  );
}

class _RecipeAssets extends CachingAssetBundle {
  final reads = <String>[];

  @override
  Future<ByteData> load(String key) async {
    reads.add(key);
    final root =
        Platform.environment['BIL_FOOD49_ASSET_ROOT'] ?? Directory.current.path;
    return ByteData.sublistView(await File('$root/$key').readAsBytes());
  }
}
