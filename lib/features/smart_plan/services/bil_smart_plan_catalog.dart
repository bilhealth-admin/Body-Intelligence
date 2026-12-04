import '../../meal_planner/domain/planner_recipe_display.dart';
import 'package:flutter/services.dart';

import '../../meal_planner/domain/meal_plan.dart';
import '../../meal_planner/services/meal_plan_engine.dart';
import '../../nutrition/domain/dietary_preferences.dart';
import '../../wellness/repositories/gym_six_month_plan_repository.dart';
import '../../wellness/repositories/workout_release_catalog_repository.dart';
import '../../wellness/repositories/workout_discovery_catalog_repository.dart';
import '../../wellness/domain/workout_release_catalog_item.dart';
import '../../wellness/repositories/recipe_release_repository.dart';
import '../../recipe_import/domain/recipe_ingredient_evidence.dart';
import '../domain/bil_smart_plan.dart';
import '../domain/bil_smart_plan_engine.dart';
import '../domain/bil_smart_plan_nutrition.dart';
import 'bil_smart_plan_prescriptions.dart';

typedef BilPlanRecipeChoices = ({
  List<BilVerifiedRecipe> recipes,
  List<BilPlanMealSlot> missing,
  List<MealPlanDiet> alternatives,
});

/// Reuse released workout and recipe identities. Never invent videos or food.
final class BilSmartPlanCatalog {
  const BilSmartPlanCatalog();
  static final _recipeRepository = RecipeReleaseRepository();
  static final _recipeTitles = <String, RecipeCatalogSummary>{};

  MealPlanPreferences _planRecipePreferences(MealPlanDiet? style) =>
      MealPlanPreferences(diet: style ?? MealPlanDiet.balanced);

  /// Source-backed strength practice over existing approved Home movements.
  Future<List<BilVerifiedWorkout>> homeSessions(BilPlanSetup setup) async {
    final released = await const WorkoutReleaseCatalogRepository().load();
    final discovery = const WorkoutDiscoveryCatalogRepository().parse(
      await rootBundle.loadString(WorkoutDiscoveryCatalogRepository.assetPath),
      released,
    );
    return const BilSmartPlanPrescriptions().homeWorkouts(
      setup: setup,
      equipmentByExercise: {
        for (final item in discovery.where(
          (item) => item.releaseBundleId == 'home-training',
        ))
          item.id: item.equipment.toSet(),
      },
    );
  }

  /// Hash-verified BIL recipe records, including ingredient-level exclusions.
  /// Distribute the generation pool across the eligible release index so its
  /// ordering does not make the first recipes the only ones used by a plan.
  Future<List<BilVerifiedRecipe>> sourcedRecipes({
    required DietaryPreferences dietary,
    MealPlanPreferences preferences = const MealPlanPreferences(),
  }) async {
    final index = await _recipeRepository.loadIndex();
    final eligible = index
        .where((summary) => _allowsRecipeSummary(summary, dietary, preferences))
        .toList(growable: false);
    final result = <BilVerifiedRecipe>[];
    final verified = <String, RecipeCatalogDetail>{};
    const perSlotLimit = 24;
    for (final slot in BilPlanMealSlot.values) {
      final candidates = eligible
          .where((summary) => summary.mealTypes.contains(slot.name))
          .toList(growable: false);
      final sample = candidates.length <= perSlotLimit
          ? candidates
          : [
              for (var i = 0; i < perSlotLimit; i++)
                candidates[i * (candidates.length - 1) ~/ (perSlotLimit - 1)],
            ];
      var count = 0;
      final reviewed = <String>{};
      for (final summary in [...sample, ...candidates]) {
        if (!reviewed.add(summary.id)) continue;
        final detail = verified[summary.id] ??= await _recipeRepository
            .loadDetail(summary);
        if (!_allowsPlannedRecipeDetail(detail, dietary, preferences)) {
          continue;
        }
        _recipeTitles[summary.id] = summary;
        final values = sourcedNutrition(detail);
        result.add(
          BilVerifiedRecipe(
            id: summary.id,
            slot: slot,
            nutrition: values == null
                ? null
                : BilPlanNutrients(
                    values: values,
                    source: 'verified_recipe:${summary.id}',
                  ),
          ),
        );
        if (++count == perSlotLimit) break;
      }
    }
    return List.unmodifiable(result);
  }

  /// A full-day plan requires source-backed choices for every meal slot.
  Future<BilPlanRecipeChoices> checkRecipeStyle(
    MealPlanDiet style,
    DietaryPreferences dietary,
  ) async {
    Future<List<BilVerifiedRecipe>> read(MealPlanDiet diet) => sourcedRecipes(
      dietary: dietary,
      preferences: _planRecipePreferences(diet),
    );
    List<BilPlanMealSlot> missing(List<BilVerifiedRecipe> rows) =>
        BilPlanMealSlot.values
            .where((slot) => !rows.any((row) => row.slot == slot))
            .toList();
    final recipes = await read(style);
    final gaps = missing(recipes);
    final alternatives = <MealPlanDiet>[];
    if (gaps.isNotEmpty) {
      for (final other in MealPlanDiet.values.where((diet) => diet != style)) {
        if (missing(await read(other)).isEmpty) alternatives.add(other);
      }
    }
    return (recipes: recipes, missing: gaps, alternatives: alternatives);
  }

  /// Browse the released index without loading every recipe shard. The
  /// selected replacement is verified against its full record before saving.
  Future<List<RecipeCatalogSummary>> replacementRecipes({
    required BilPlanMealSlot slot,
    required DietaryPreferences dietary,
    required String currentRecipeId,
    MealPlanDiet? style,
  }) async {
    final preferences = _planRecipePreferences(style);
    final index = await _recipeRepository.loadIndex();
    final candidates = index.where(
      (summary) =>
          summary.id != currentRecipeId &&
          summary.mealTypes.contains(slot.name) &&
          _allowsRecipeSummary(summary, dietary, preferences),
    );
    if (preferences.diet != MealPlanDiet.highProtein &&
        preferences.budget != MealPlanBudget.value) {
      return candidates.toList(growable: false);
    }
    // The index proves ingredients but omits source nutrition. A protein
    // assertion needs the verified detail for each compatible candidate.
    final matches = <RecipeCatalogSummary>[];
    for (final summary in candidates) {
      final detail = await _recipeRepository.loadDetail(summary);
      if (_allowsPlannedRecipeDetail(detail, dietary, preferences)) {
        matches.add(summary);
      }
    }
    return List.unmodifiable(matches);
  }

  bool _allowsRecipeSummary(
    RecipeCatalogSummary summary,
    DietaryPreferences dietary,
    MealPlanPreferences preferences,
  ) =>
      summary.totalMinutes <= preferences.maxMinutes &&
      summary.isCompatibleWith(dietary) &&
      (preferences.diet != MealPlanDiet.vegetarian ||
          summary.dietaryEvidence.dietTags.contains('vegetarian'));

  bool _allowsPlannedRecipeDetail(
    RecipeCatalogDetail detail,
    DietaryPreferences dietary,
    MealPlanPreferences preferences,
  ) =>
      detail.summary.totalMinutes <= preferences.maxMinutes &&
      allowsRecipeDetail(detail, dietary, style: preferences.diet) &&
      (preferences.budget != MealPlanBudget.value ||
          detail.record['budgetTier'] == 'low');

  /// New replacements use the generation constraints. Reading a previously
  /// saved recipe still uses [recipeDetail], which has no preparation limit.
  bool allowsReplacementRecipe(
    RecipeCatalogDetail detail,
    DietaryPreferences dietary, {
    required BilPlanMealSlot slot,
    MealPlanDiet? style,
  }) =>
      detail.summary.mealTypes.contains(slot.name) &&
      _allowsPlannedRecipeDetail(
        detail,
        dietary,
        _planRecipePreferences(style),
      );

  bool allowsRecipeDetail(
    RecipeCatalogDetail detail,
    DietaryPreferences dietary, {
    MealPlanDiet? style,
  }) {
    final evidence = detail.dietaryEvidence;
    return evidence.allows(dietary) &&
        switch (style) {
          MealPlanDiet.vegetarian => evidence.dietTags.contains('vegetarian'),
          MealPlanDiet.highProtein => evidence.highProtein,
          MealPlanDiet.balanced || null => true,
        };
  }

  Future<RecipeCatalogDetail?> recipeDetail(
    String id,
    DietaryPreferences dietary, {
    MealPlanDiet? style,
  }) async {
    final summary = (await _recipeRepository.loadIndex())
        .where((entry) => entry.id == id)
        .firstOrNull;
    if (summary == null) return null;
    final detail = await _recipeRepository.loadDetail(summary);
    if (!allowsRecipeDetail(detail, dietary, style: style)) {
      throw StateError('smart_plan_dietary_boundary_changed');
    }
    _recipeTitles[summary.id] = summary;
    return detail;
  }

  /// No static planner estimate is promoted to source-verified nutrition.
  Map<String, double>? sourcedNutrition(RecipeCatalogDetail detail) {
    if (RecipeIngredientEvidence.recordNeedsReview(detail.record)) return null;
    final nutrition = detail.record['nutrition'];
    if (nutrition is! Map ||
        nutrition['sourceRefs'] is! List ||
        (nutrition['sourceRefs'] as List).isEmpty ||
        nutrition['perServing'] is! Map) {
      return null;
    }
    final source = nutrition['perServing'] as Map;
    final values = <String, double>{};
    for (final key in const ['kcal', 'proteinG', 'carbohydrateG', 'fatG']) {
      final value = source[key];
      if (value is! num || !value.isFinite || value < 0) return null;
      values[key] = value.toDouble();
    }
    return Map.unmodifiable(values);
  }

  Future<List<BilVerifiedWorkout>> gymSessions({
    required int sessionMinutes,
  }) async {
    final repository = const GymSixMonthPlanRepository();
    // Cached asset loads can complete synchronously; don't mix differently
    // typed SynchronousFutures in Future.wait.
    final source = await rootBundle.loadString(
      GymSixMonthPlanRepository.artifactPath,
    );
    final manifest = await rootBundle.load(
      GymSixMonthPlanRepository.releaseManifestPath,
    );
    final plan = repository.parse(
      source,
      releaseManifestBytes: manifest.buffer.asUint8List(
        manifest.offsetInBytes,
        manifest.lengthInBytes,
      ),
    );
    final catalog = await const WorkoutReleaseCatalogRepository().load();
    final approved = catalog
        .where(
          (item) => item.availability == WorkoutReleaseAvailability.approved,
        )
        .map((item) => item.exerciseId)
        .toSet();
    final available = <BilVerifiedWorkout>[];
    for (final session in plan.sessions) {
      if (!session.exerciseIds.every(approved.contains)) continue;
      final restFloor = await const BilSmartPlanPrescriptions()
          .minimumRestSeconds(session.id);
      if (sessionMinutes * 60 <= restFloor) continue;
      available.add(
        BilVerifiedWorkout(
          id: session.id,
          exerciseIds: session.exerciseIds,
          minutes: sessionMinutes,
        ),
      );
    }
    return List.unmodifiable(available);
  }

  /// Restrict suggestions by the member's saved food selection boundaries.
  List<BilVerifiedRecipe> recipes({
    required DietaryPreferences dietary,
    MealPlanPreferences preferences = const MealPlanPreferences(),
  }) {
    final rows = <BilVerifiedRecipe>[];
    for (final recipe in plannerRecipes) {
      if (recipe.minutes > preferences.maxMinutes ||
          (preferences.budget == MealPlanBudget.value &&
              recipe.cost != MealPlanBudget.value)) {
        continue;
      }
      if (!DietaryCompatibility.allows(
        preferences: dietary,
        dietTags: recipe.dietTags,
        allergens: recipe.allergens,
        ingredients: recipe.ingredients.keys,
      )) {
        continue;
      }
      if (preferences.diet == MealPlanDiet.vegetarian && !recipe.vegetarian) {
        continue;
      }
      if (preferences.diet == MealPlanDiet.highProtein && !recipe.highProtein) {
        continue;
      }
      final slot = switch (recipe.meal.toLowerCase()) {
        'breakfast' => BilPlanMealSlot.breakfast,
        'lunch' => BilPlanMealSlot.lunch,
        'dinner' => BilPlanMealSlot.dinner,
        _ => null,
      };
      if (slot != null) rows.add(BilVerifiedRecipe(id: recipe.id, slot: slot));
    }
    return List.unmodifiable(rows);
  }

  Future<void> validate(BilSmartPlan plan, DietaryPreferences dietary) async {
    if (!plan.hasSafeHomeRecovery) {
      throw StateError('home_strength_recovery_days_required');
    }
    final sessions = plan.focus == BilPlanFocus.nutrition
        ? <BilVerifiedWorkout>[]
        : plan.setup?.environment == BilPlanEnvironment.home
        ? await homeSessions(plan.setup!)
        : plan.days.every((day) => day.workout == null)
        ? <BilVerifiedWorkout>[]
        : await gymSessions(
            sessionMinutes: plan.days
                .firstWhere((day) => day.workout != null)
                .workout!
                .minutes,
          );
    final allowedRecipes = recipes(
      dietary: dietary,
      preferences: MealPlanPreferences(
        diet: plan.recipeStyle ?? MealPlanDiet.balanced,
      ),
    );
    final checked = <String>{};
    for (final day in plan.days) {
      final workout = day.workout;
      if (workout != null &&
          !sessions.any(
            (session) =>
                session.id == workout.templateId &&
                session.exerciseIds.join('|') == workout.exerciseIds.join('|'),
          )) {
        throw StateError('smart_plan_catalog_changed');
      }
      for (final meal in day.meals) {
        if (!allowedRecipes.any(
          (recipe) => recipe.id == meal.recipeId && recipe.slot == meal.slot,
        )) {
          final key = '${meal.slot.name}:${meal.recipeId}';
          if (!checked.contains(key)) {
            final detail = await recipeDetail(
              meal.recipeId,
              dietary,
              style: plan.recipeStyle,
            );
            if (detail == null ||
                !detail.summary.mealTypes.contains(meal.slot.name)) {
              throw StateError('smart_plan_dietary_boundary_changed');
            }
            checked.add(key);
          }
        }
      }
    }
  }

  String recipeTitle(String id, {String locale = 'en'}) {
    final sourced = _recipeTitles[id];
    if (sourced != null) return sourced.titleFor(locale);
    final legacy = recipeById(id);
    return legacy == null ? id : PlannerRecipeDisplay.title(legacy, locale);
  }

  Future<String> exerciseRoute(
    String id, {
    String bundleId = 'gym-six-month',
  }) async {
    final catalog = await const WorkoutReleaseCatalogRepository().load();
    final matches = catalog.where(
      (record) =>
          record.exerciseId == id &&
          record.bundleId == bundleId &&
          record.canPlay,
    );
    if (matches.isEmpty) throw StateError('smart_plan_catalog_changed');
    return '/wellness/workouts/routines?item=${Uri.encodeQueryComponent(matches.first.releaseKey)}';
  }

  /// Readable metadata from approved release identifiers; never an invented
  /// exercise or a promise that a video is locally installed.
  String exerciseTitle(String id, {String locale = 'en'}) {
    final prescribed = const BilSmartPlanPrescriptions().exerciseTitle(
      id,
      locale: locale,
    );
    if (prescribed != null) return prescribed;
    final words = id
        .replaceAll(RegExp(r'-technique$'), '')
        .replaceAll('-', ' ')
        .trim()
        .split(RegExp(r'\s+'));
    return words
        .map(
          (word) =>
              word.isEmpty ? word : word[0].toUpperCase() + word.substring(1),
        )
        .join(' ');
  }
}
