import '../../../data/database/app_database.dart';
import '../../nutrition/services/food_presentation_localizer.dart';
import '../../nutrition/services/food_runtime_search_authority.dart';
import '../../nutrition/services/food_search_normalizer.dart';
import '../domain/trusted_recipe.dart';
import '../domain/recipe_ingredient_evidence.dart';

enum IngredientMatchStatus { exact, ambiguous, missing, preparationMismatch }

final class TrustedIngredientMatch {
  const TrustedIngredientMatch({
    required this.ingredient,
    required this.status,
    this.foodId,
    this.foodName,
    this.food,
    this.reviewableCup,
  });
  final TrustedRecipeIngredient ingredient;
  final IngredientMatchStatus status;
  final int? foodId;
  final String? foodName;
  final Food? food;
  final ReviewedRecipeCup? reviewableCup;
}

final class TrustedRecipeIngredientReconciler {
  const TrustedRecipeIngredientReconciler(
    this._search, {
    this.localeTag = 'en',
  });
  final String localeTag;
  final FoodRuntimeSearchAuthority _search;

  Future<ReviewedRecipeCup?> documentedCupFor(
    TrustedRecipeIngredient ingredient,
    Food food,
  ) async {
    if (ingredient.unit != 'cup' || ingredient.sourceRecordId != food.uuid) {
      return null;
    }
    final localizedName = FoodPresentationLocalizer.foodName(
      name: food.name,
      arabicName: food.arabicName,
      localeTag: localeTag,
      isCustom: food.isCustom,
      source: food.source,
    );
    final requestedName = FoodSearchNormalizer.normalize(ingredient.name);
    final names = [food.name, food.arabicName, localizedName];
    if (!names.nonNulls.any(
          (name) => FoodSearchNormalizer.normalize(name) == requestedName,
        ) ||
        RecipeIngredientEvidence.hasPreparationMismatch(
          ingredient.name,
          food.name,
          localizedSource: food.arabicName,
        )) {
      return null;
    }
    final serving = await _search.documentedCupServingFor(food);
    if (serving == null) return null;
    final cup = (
      portionId: serving.measure.id,
      catalogVersion: serving.catalogVersion,
      definition: serving.measure.label,
      cups: ingredient.quantity,
      gramsPerCup: serving.measure.grams,
    );
    return cup.grams.isFinite && cup.grams >= .001 && cup.grams <= 100000
        ? cup
        : null;
  }

  Future<List<TrustedIngredientMatch>> reconcile(
    TrustedRecipeDraft recipe, {
    Set<int> requireExplicitSources = const {},
  }) async {
    final output = <TrustedIngredientMatch>[];
    for (final (index, ingredient) in recipe.ingredients.indexed) {
      final sourceRecordId = ingredient.sourceRecordId;
      if (sourceRecordId != null) {
        final exactFood = await _search.findExact(
          sourceRecordId.startsWith('local:')
              ? sourceRecordId.substring(6)
              : sourceRecordId,
        );
        if (exactFood != null &&
            RecipeIngredientEvidence.hasPreparationMismatch(
              ingredient.name,
              exactFood.name,
              localizedSource: exactFood.arabicName,
            )) {
          output.add(
            TrustedIngredientMatch(
              ingredient: ingredient,
              status: IngredientMatchStatus.preparationMismatch,
            ),
          );
          continue;
        }
        if (exactFood != null &&
            (ingredient.name ==
                    FoodPresentationLocalizer.foodName(
                      name: exactFood.name,
                      arabicName: exactFood.arabicName,
                      localeTag: localeTag,
                      isCustom: exactFood.isCustom,
                      source: exactFood.source,
                    ) ||
                !RecipeIngredientEvidence.hasKnownMismatch(
                  ingredient.name,
                  exactFood.name,
                ))) {
          output.add(
            TrustedIngredientMatch(
              ingredient: ingredient,
              status: IngredientMatchStatus.exact,
              foodId: exactFood.id,
              foodName: exactFood.name,
              food: exactFood,
              reviewableCup: await documentedCupFor(ingredient, exactFood),
            ),
          );
          continue;
        }
      }
      if (requireExplicitSources.contains(index)) {
        output.add(
          TrustedIngredientMatch(
            ingredient: ingredient,
            status: IngredientMatchStatus.missing,
          ),
        );
        continue;
      }
      final normalized = FoodSearchNormalizer.normalize(ingredient.name);
      final localExact = await _search.findExactLocalNameCandidates(
        ingredient.name,
        limit: 8,
      );
      if (localExact.length > 1) {
        output.add(
          TrustedIngredientMatch(
            ingredient: ingredient,
            status: IngredientMatchStatus.ambiguous,
          ),
        );
        continue;
      }
      if (localExact.length == 1) {
        output.add(
          TrustedIngredientMatch(
            ingredient: ingredient,
            status: IngredientMatchStatus.exact,
            foodId: localExact.single.id,
            foodName: localExact.single.name,
            food: localExact.single,
          ),
        );
        continue;
      }
      final candidates = (await _search.searchDetailed(
        ingredient.name,
        limit: 8,
        includeNetwork: false,
        includeCommunity: false,
      )).foods;
      final exact = candidates
          .where(
            (food) => FoodSearchNormalizer.normalize(food.name) == normalized,
          )
          .toList(growable: false);
      if (exact.length == 1) {
        output.add(
          TrustedIngredientMatch(
            ingredient: ingredient,
            status: IngredientMatchStatus.exact,
            foodId: exact.single.id,
            foodName: exact.single.name,
            food: exact.single,
          ),
        );
      } else {
        output.add(
          TrustedIngredientMatch(
            ingredient: ingredient,
            status: candidates.isEmpty
                ? IngredientMatchStatus.missing
                : IngredientMatchStatus.ambiguous,
          ),
        );
      }
    }
    return List.unmodifiable(output);
  }
}
