import '../../../app/localization/bil_locale_policy.dart';
import '../domain/planner_recipe_display.dart';
import '../../../shared/widgets/bil_pinned_header_body.dart';
import '../../../shared/widgets/bil_page_heading.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_expansion_indicator.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:convert';
import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/environment/app_environment.dart';
import '../../../data/repositories/preferences_repository.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../profile/providers/user_profile_provider.dart';
import '../domain/meal_plan.dart';
import '../services/meal_plan_engine.dart';
import '../services/released_meal_plan.dart';
import '../../wellness/repositories/recipe_release_repository.dart';
import '../../nutrition/domain/dietary_preferences.dart';

part 'meal_planner_copy.dart';
part 'meal_planner_persistence.dart';
part 'meal_planner_grocery_prep.dart';

class MealPlannerPage extends ConsumerStatefulWidget {
  const MealPlannerPage({super.key});

  @override
  ConsumerState<MealPlannerPage> createState() => _MealPlannerPageState();
}

class _MealPlannerPageState extends ConsumerState<MealPlannerPage> {
  static const _readTimeout = Duration(seconds: 12);
  static const _preferencesKey = 'mealPlanner.preferences.v1';
  static const _planKey = 'mealPlanner.week.v1';
  static const _groceryChecksKey = 'mealPlanner.groceryChecks.v1';
  static const _pantryKey = 'mealPlanner.pantry.v1';
  final _engine = const MealPlanEngine();
  late final _release = ref.read(releasedMealPlanCatalogProvider);
  Map<String, RecipeCatalogDetail> _releasedDetails = {};
  MealPlanPreferences _preferences = const MealPlanPreferences();
  // Snapshot used to generate the saved week. Form edits are draft-only.
  MealPlanPreferences _planPreferences = const MealPlanPreferences();
  DietaryPreferences _dietaryPreferences = const DietaryPreferences();
  WeeklyMealPlan? _plan;
  var _loading = true;
  var _saving = false;
  var _loadInFlight = false;
  var _grocerySaveInFlight = false;
  var _reviewLogNavigating = false;
  var _loadEpoch = 0;
  PreferencesRepository? _boundRepository;
  Map<String, String?>? _readSnapshot;
  String? _loadError;
  String? _saveError;
  Set<String> _checkedGrocery = {};
  Set<String> _pantryGrocery = {};

  bool get _canEditSavedWeek =>
      _plan != null &&
      !_saving &&
      !_grocerySaveInFlight &&
      !_loadInFlight &&
      _loadError == null &&
      _saveError != 'planChanged' &&
      _readSnapshot != null;

  void _updateMealPlannerState(VoidCallback update) {
    if (!mounted) return;
    setState(update);
  }

  @override
  void initState() {
    super.initState();
    _boundRepository = ref.read(preferencesRepositoryProvider);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final language = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final copy = _PlannerCopy(language);
    final activeRepository = ref.watch(preferencesRepositoryProvider);
    if (!identical(activeRepository, _boundRepository) ||
        !_isActiveRepository(activeRepository)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _adoptRepository(activeRepository);
      });
      return Scaffold(
        appBar: AppBar(title: Text(copy.text('title'))),
        body: const Center(child: BilFeatureWelcomeStatus()),
      );
    }
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(copy.text('title')),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: copy.text('week')),
              Tab(text: copy.text('grocery')),
              Tab(text: copy.text('prepMode')),
              Tab(text: copy.text('preferences')),
            ],
          ),
        ),
        body: _loading && _plan == null
            ? const Center(child: BilFeatureWelcomeStatus())
            : Column(
                children: [
                  if (_loadError != null)
                    _recoverableError(
                      copy,
                      _loadError!,
                      () => _load(retry: true),
                    ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _week(copy),
                        _grocery(copy),
                        _prep(copy),
                        _preferencesView(copy),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _recoverableError(
    _PlannerCopy copy,
    String messageKey,
    VoidCallback onRetry,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
      child: BilPearlMaterialCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, color: scheme.error),
                  const SizedBox(width: 8),
                  Expanded(child: Text(copy.text(messageKey))),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: _loadInFlight ? null : onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(copy.text('retry')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pinnedPlannerList(
    _PlannerCopy copy, {
    required String title,
    String? description,
    required List<Widget> children,
  }) => LayoutBuilder(
    builder: (context, constraints) => BilPinnedHeaderBody(
      header: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
        child: SingleChildScrollView(
          primary: false,
          child: Padding(
            key: ValueKey('meal-planner-$title-pinned-header'),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(copy.text(title), style: bilPageHeadingStyle(context)),
                if (description != null) ...[
                  const SizedBox(height: 10),
                  Text(copy.text(description)),
                ],
              ],
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: children,
      ),
    ),
  );

  Widget _week(_PlannerCopy copy) {
    final plan = _plan;
    return _pinnedPlannerList(
      copy,
      title: 'hero',
      description: 'heroBody',
      children: [
        BilPearlMaterialCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        copy.text('sourceLabel'),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  copy.text('sourceBody'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        if (_saveError != null) ...[
          const SizedBox(height: 12),
          _recoverableError(
            copy,
            _saveError!,
            () =>
                _saveError == 'planChanged' ? _load(retry: true) : _generate(),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          key: const Key('generate-weekly-meal-plan'),
          onPressed:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null ||
                  _saveError == 'planChanged' ||
                  _readSnapshot == null
              ? null
              : _generate,
          icon: const Icon(Icons.auto_awesome_outlined),
          label: Text(_saving ? copy.text('saving') : copy.text('generate')),
        ),
        if (plan == null) ...[
          const SizedBox(height: 36),
          Icon(
            Icons.calendar_month_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(copy.text('empty'), textAlign: TextAlign.center),
        ] else if (plan.meals.isEmpty) ...[
          const SizedBox(height: 28),
          Icon(
            Icons.no_meals_outlined,
            size: 52,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 12),
          Text(copy.text('noDietaryMatch'), textAlign: TextAlign.center),
        ] else ...[
          const SizedBox(height: 20),
          ...plan.meals.map((meal) {
            final released = _releasedDetails[meal.recipeId];
            if (released != null) {
              return _plannedRecipeCard(
                copy,
                meal,
                title: released.summary.titleFor(copy.language),
                subtitle:
                    '${copy.day(meal.day)} • ${released.summary.totalMinutes} ${copy.text('minutes')}',
                onTap: () => _openReleasedRecipe(
                  released,
                  DateTime(
                    plan.createdAt.year,
                    plan.createdAt.month,
                    plan.createdAt.day + meal.day,
                  ),
                ),
              );
            }
            final recipe = meal.releaseFingerprint == null
                ? recipeById(meal.recipeId)
                : null;
            if (recipe == null) {
              return BilPearlMaterialCard(
                child: ListTile(
                  title: Text(copy.text('missingRecipe')),
                  subtitle: Text(copy.day(meal.day)),
                  trailing: _replaceMealButton(copy, meal),
                ),
              );
            }
            return _plannedRecipeCard(
              copy,
              meal,
              title: PlannerRecipeDisplay.title(recipe, copy.language),
              subtitle:
                  '${copy.day(meal.day)} • ${recipe.minutes} ${copy.text('minutes')} • ${PlannerRecipeDisplay.slot(recipe.meal, copy.language)}',
              onTap: () => _showRecipe(copy, recipe),
            );
          }),
        ],
      ],
    );
  }

  Widget _plannedRecipeCard(
    _PlannerCopy copy,
    PlannedMeal meal, {
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final moveActionsBelow =
          constraints.maxWidth < 360 &&
          MediaQuery.textScalerOf(context).scale(16) > 20;
      final day = CircleAvatar(child: Text('${meal.day + 1}'));
      return BilPearlMaterialCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: ValueKey('planned-recipe-${meal.day}'),
              leading: moveActionsBelow ? null : day,
              title: Text(title),
              subtitle: Text(subtitle),
              trailing: moveActionsBelow
                  ? const BilNavigationFeedback(
                      child: Icon(Icons.chevron_right),
                    )
                  : _weekActions(copy, meal),
              onTap: onTap,
            ),
            if (moveActionsBelow)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    day,
                    const Spacer(),
                    _replaceMealButton(copy, meal),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _weekActions(_PlannerCopy copy, PlannedMeal meal) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _replaceMealButton(copy, meal),
      const BilNavigationFeedback(child: Icon(Icons.chevron_right)),
    ],
  );

  Widget _replaceMealButton(_PlannerCopy copy, PlannedMeal meal) => IconButton(
    key: ValueKey('replace-planned-recipe-${meal.day}'),
    tooltip: copy.text('replaceRecipe'),
    onPressed: _canEditSavedWeek ? () => _replaceMeal(copy, meal) : null,
    icon: const Icon(Icons.swap_horiz_rounded),
  );

  Widget _preferencesView(_PlannerCopy copy) {
    return _pinnedPlannerList(
      copy,
      title: 'preferencesTitle',
      children: [
        DropdownButtonFormField<MealPlanDiet>(
          key: ValueKey<MealPlanDiet>(_preferences.diet),
          initialValue: _preferences.diet,
          decoration: InputDecoration(labelText: copy.text('diet')),
          items: MealPlanDiet.values
              .map(
                (value) => DropdownMenuItem(
                  value: value,
                  child: Text(copy.diet(value)),
                ),
              )
              .toList(),
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => setState(
                  () => _preferences = MealPlanPreferences(
                    diet: value!,
                    budget: _preferences.budget,
                    maxMinutes: _preferences.maxMinutes,
                    servings: _preferences.servings,
                  ),
                ),

          icon: const BilCrystalArrow(
            extent: 36,
            child: Icon(Icons.keyboard_arrow_down_rounded),
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<MealPlanBudget>(
          key: ValueKey<MealPlanBudget>(_preferences.budget),
          initialValue: _preferences.budget,
          decoration: InputDecoration(
            labelText: copy.text('budget'),
            helperText: copy.text('budgetEvidence'),
            helperMaxLines: 3,
          ),
          items: MealPlanBudget.values
              .map(
                (value) => DropdownMenuItem(
                  value: value,
                  child: Text(copy.budget(value)),
                ),
              )
              .toList(),
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => setState(
                  () => _preferences = MealPlanPreferences(
                    diet: _preferences.diet,
                    budget: value!,
                    maxMinutes: _preferences.maxMinutes,
                    servings: _preferences.servings,
                  ),
                ),

          icon: const BilCrystalArrow(
            extent: 36,
            child: Icon(Icons.keyboard_arrow_down_rounded),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '${copy.text('maxTime')}: ${_preferences.maxMinutes} ${copy.text('minutes')}',
        ),
        Slider(
          value: _preferences.maxMinutes.toDouble(),
          min: 10,
          max: 60,
          divisions: 10,
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => setState(
                  () => _preferences = MealPlanPreferences(
                    diet: _preferences.diet,
                    budget: _preferences.budget,
                    maxMinutes: value.round(),
                    servings: _preferences.servings,
                  ),
                ),
        ),
        Text('${copy.text('servings')}: ${_preferences.servings}'),
        Slider(
          value: _preferences.servings.toDouble(),
          min: 1,
          max: 8,
          divisions: 7,
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => setState(
                  () => _preferences = MealPlanPreferences(
                    diet: _preferences.diet,
                    budget: _preferences.budget,
                    maxMinutes: _preferences.maxMinutes,
                    servings: value.round(),
                  ),
                ),
        ),
        if (_plan != null)
          OutlinedButton(
            key: const Key('apply-servings-to-current-week'),
            onPressed:
                _canEditSavedWeek &&
                    _preferences.servings != _planPreferences.servings
                ? () => _applyServings(copy)
                : null,
            child: Text(copy.text('applyServings')),
          ),
        const SizedBox(height: 12),
        Text(copy.text('safety'), style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  String _groceryAmount(PlannerGroceryItem item, _PlannerCopy copy) =>
      item.grams
      ? "${_amount(item.amount)} ${copy.language == 'ar' ? 'غ' : 'g'}"
      : _amount(item.amount);

  Future<void> _openReleasedRecipe(
    RecipeCatalogDetail detail,
    DateTime date,
  ) async {
    final repository = _boundRepository;
    if (_reviewLogNavigating ||
        repository == null ||
        !_isActiveRepository(repository)) {
      return;
    }
    _reviewLogNavigating = true;
    try {
      await context.push(
        Uri(
          path: '/wellness/recipes',
          queryParameters: {
            'recipe': detail.summary.id,
            'date': date.toIso8601String().split('T').first,
          },
        ).toString(),
      );
    } finally {
      _reviewLogNavigating = false;
    }
  }

  Future<void> _showRecipe(_PlannerCopy copy, PlannerRecipe recipe) async {
    final repository = _boundRepository;
    if (_reviewLogNavigating ||
        repository == null ||
        !_isActiveRepository(repository)) {
      return;
    }
    _reviewLogNavigating = true;
    var reviewRequested = false;
    final details = plannerRecipeDetails[recipe.id];
    try {
      final review = await showBilPearlBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
            ),
            child: BilPinnedHeaderBody(
              shrinkWrap: true,
              header: Padding(
                key: const Key('meal-planner-recipe-pinned-header'),
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                child: Text(
                  PlannerRecipeDisplay.title(recipe, copy.language),
                  style: bilPageHeadingStyle(sheetContext),
                ),
              ),
              body: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...recipe.ingredients.entries.map(
                      (item) => Text(
                        '• ${item.key}: ${_amount(item.value * _planPreferences.servings)}',
                      ),
                    ),
                    if (details != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        '${copy.text('prep')}: ${details.prepMinutes} ${copy.text('minutes')} • '
                        '${copy.text('cook')}: ${recipe.minutes} ${copy.text('minutes')}',
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${details.calories.toStringAsFixed(0)} kcal • '
                        'P ${details.protein.toStringAsFixed(0)} g • '
                        'C ${details.carbs.toStringAsFixed(0)} g • '
                        'F ${details.fat.toStringAsFixed(0)} g',
                      ),
                      Text(
                        '${copy.text('fiber')} ${details.fiber.toStringAsFixed(0)} g • '
                        '${copy.text('sugar')} ${details.sugar.toStringAsFixed(0)} g • '
                        '${copy.text('sodium')} ${details.sodium.toStringAsFixed(0)} mg • '
                        '${copy.text('potassium')} ${details.potassium.toStringAsFixed(0)} mg',
                      ),
                      const SizedBox(height: 12),
                      ...details.steps.indexed.map(
                        (step) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text('${step.$1 + 1}. ${step.$2}'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        copy.text('estimateNotice'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () {
                        // A callback already queued by the previous frame must not
                        // pop another route or start a second diary journey.
                        if (reviewRequested ||
                            !_isActiveRepository(repository)) {
                          return;
                        }
                        reviewRequested = true;
                        Navigator.of(sheetContext).pop(true);
                      },
                      child: Text(copy.text('reviewLog')),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      copy.text('logNotice'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      // This shared presenter completes after the closing sheet AND barrier
      // are removed. Pushing from its pop callback races two Navigators on iOS.
      if (review != true || !mounted || !_isActiveRepository(repository)) {
        return;
      }
      // A recipe is only a search hint. Nothing is eaten/logged until the
      // member chooses a canonical diary food and confirms its portion.
      await context.push(
        Uri(
          path: '/daily-log',
          queryParameters: {
            'action': 'food',
            'focus': 'meal',
            'meal': recipe.meal.toLowerCase(),
            'query': recipe.title,
          },
        ).toString(),
      );
    } finally {
      _reviewLogNavigating = false;
    }
  }

  String _amount(double value) => value == value.roundToDouble()
      ? '${value.toInt()}'
      : value.toStringAsFixed(1);
}
