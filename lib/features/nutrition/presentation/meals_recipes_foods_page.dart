import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../../shared/widgets/bil_pearl_popup_menu.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'package:flutter/material.dart';
import '../../../app/theme/bil_pearl_finish.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/runtime_copy.dart';
import '../../../app/theme/bil_semantic_icons.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../../data/database/database_provider.dart';
import '../../../shared/widgets/secondary_page_app_bar.dart';
import '../../../shared/widgets/bil_modal_bottom_sheet.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../daily_log/providers/daily_log_provider.dart';
import '../../foods/providers/food_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../../recipe_import/providers/trusted_recipe_providers.dart';
import '../../recipe_import/providers/recipe_share_providers.dart';
import '../../recipe_import/domain/trusted_recipe.dart';
import '../../recipe_import/domain/recipe_share_link.dart';
import '../../recipe_import/presentation/recipe_share_owner_page.dart';
import '../food_page.dart';
import 'diary_proposal_day.dart';
import 'meal_builder_page.dart';
import 'meal_copy_page.dart';
import 'nutrition_entry_fields.dart';
import 'recipe_diary_confirmation_page.dart';
import '../../visual_2026/bil_calm_visual_scope.dart';
import '../../wellness/presentation/recipe_library_page.dart';
import '../../wellness/repositories/recipe_release_repository.dart';
import '../../wellness/services/recipe_search_suggestions.dart';
import '../services/food_search_normalizer.dart';

part 'meals_tab.dart';
part 'recipes_tab.dart';
part 'diary_recipe_search.dart';
part 'meals_recipes_components.dart';

enum SavedNutritionLibraryTab {
  meals,
  recipes,
  foods;

  String label(BuildContext context) => _c(context, switch (this) {
    SavedNutritionLibraryTab.meals => 'My meals',
    SavedNutritionLibraryTab.recipes => 'My recipes',
    SavedNutritionLibraryTab.foods => 'My foods',
  });
}

/// Owns its list viewport. Embed in a bounded body, just like a TabBarView pane.
class SavedNutritionLibraryContent extends StatelessWidget {
  const SavedNutritionLibraryContent({
    required this.tab,
    this.diaryMealType,
    this.searchQuery = '',
    this.onRecipeSaved,
    super.key,
  });

  final SavedNutritionLibraryTab tab;

  /// When provided, saved recipes open the existing serving confirmation with
  /// the selected diary day and meal. Meals and foods remain their editors.
  final String? diaryMealType;
  final String searchQuery;
  final VoidCallback? onRecipeSaved;

  static const _userFoods = FoodPage(embedded: true, userOwnedOnly: true);

  @override
  Widget build(BuildContext context) => switch (tab) {
    SavedNutritionLibraryTab.meals => _MealsTab(
      usesSelectedDiaryDay: diaryMealType != null,
    ),
    SavedNutritionLibraryTab.recipes =>
      diaryMealType == null
          ? const _RecipesTab()
          : _DiarySavedRecipesContent(
              mealType: diaryMealType!,
              searchQuery: searchQuery,
              onSaved: onRecipeSaved,
            ),
    SavedNutritionLibraryTab.foods => _userFoods,
  };
}

class _DiarySavedRecipesContent extends ConsumerStatefulWidget {
  const _DiarySavedRecipesContent({
    required this.mealType,
    required this.searchQuery,
    this.onSaved,
  });

  final String mealType;
  final String searchQuery;
  final VoidCallback? onSaved;

  @override
  ConsumerState<_DiarySavedRecipesContent> createState() =>
      _DiarySavedRecipesContentState();
}

class _DiarySavedRecipesContentState
    extends ConsumerState<_DiarySavedRecipesContent> {
  bool _opening = false;

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    return _RecipesTab(
      onPick: (recipe) => _open(recipe: recipe),
      onDiscover: router == null ? null : () => _open(router: router),
    );
  }

  Future<void> _open({SavedTrustedRecipe? recipe, GoRouter? router}) async {
    if (_opening) return;
    final meal = widget.mealType;
    final visit = ref.read(diaryDateVisitProvider);
    final entry = _captureDiaryRecipeEntry(
      context,
      ref,
      mealType: meal,
      search: widget.searchQuery,
      isOriginCurrent: () =>
          mounted &&
          widget.mealType == meal &&
          identical(visit, ref.read(diaryDateVisitProvider)),
    );
    if (!entry.isCurrent()) return;
    _opening = true;
    try {
      final confirmed = recipe == null
          ? await _openDiaryRecipeLibrary(router!, entry)
          : await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => Consumer(
                  builder: (context, ref, _) {
                    final currentVisit = ref.watch(diaryDateVisitProvider);
                    if (!identical(visit, currentVisit) || !entry.isCurrent()) {
                      return Scaffold(
                        appBar: SecondaryPageAppBar(
                          title: Text(_c(context, 'My recipes')),
                        ),
                        body: Center(
                          child: Text(
                            _c(context, 'Recipe details are unavailable.'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      );
                    }
                    return RecipeDiaryConfirmationPage(
                      saved: recipe,
                      initialDate: entry.date,
                      initialMealType: entry.mealType,
                    );
                  },
                ),
              ),
            );
      if (confirmed == true && entry.isCurrent()) widget.onSaved?.call();
    } finally {
      _opening = false;
    }
  }
}

class MealsRecipesFoodsPage extends ConsumerStatefulWidget {
  const MealsRecipesFoodsPage({super.key});

  @override
  ConsumerState<MealsRecipesFoodsPage> createState() =>
      _MealsRecipesFoodsPageState();
}

class _MealsRecipesFoodsPageState extends ConsumerState<MealsRecipesFoodsPage> {
  Future<String?>? preference;

  @override
  void initState() {
    super.initState();
    preference = PreferencesRepository(
      ref.read(databaseProvider),
    ).get('diary.defaultSearchTab');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: preference,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: BilFeatureWelcomeStatus()));
        }
        if (snapshot.hasError) {
          return BilCalmVisualScope(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton.icon(
                  onPressed: () => setState(
                    () => preference = PreferencesRepository(
                      ref.read(databaseProvider),
                    ).get('diary.defaultSearchTab'),
                  ),
                  icon: const BilNavigationFeedback(
                    child: Icon(Icons.refresh_rounded),
                  ),
                  label: Text(_c(context, 'Retry')),
                ),
              ),
            ),
          );
        }
        final initialIndex = switch (snapshot.data) {
          'meals' => 0,
          'recipes' => 1,
          'my_foods' || _ => 2,
        };
        return DefaultTabController(
          length: SavedNutritionLibraryTab.values.length,
          initialIndex: initialIndex,
          child: Scaffold(
            appBar: SecondaryPageAppBar(
              title: Text(_c(context, 'My nutrition')),
            ),
            body: BilPearlBackdrop(
              child: Column(
                children: [
                  TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    dividerHeight: 1,
                    tabs: [
                      for (final tab in SavedNutritionLibraryTab.values)
                        Tab(text: tab.label(context)),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        for (final tab in SavedNutritionLibraryTab.values)
                          SavedNutritionLibraryContent(tab: tab),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
