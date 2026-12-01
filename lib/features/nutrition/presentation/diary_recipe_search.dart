part of 'meals_recipes_foods_page.dart';

enum _DiaryRecipePickerAction { discover }

DiaryRecipeLibraryEntry _captureDiaryRecipeEntry(
  BuildContext context,
  WidgetRef ref, {
  required String mealType,
  required String search,
  required bool Function() isOriginCurrent,
}) {
  final date = ref.read(selectedLogDateProvider);
  final owner = ref.read(trustedRecipeRepositoryProvider);
  final entitlementOwner = ref.read(verifiedEntitlementOwnerIdProvider);
  final ownerVisit = ref.read(verifiedEntitlementOwnerVisitProvider);
  return DiaryRecipeLibraryEntry(
    date: date,
    mealType: mealType,
    search: search,
    isCurrent: () =>
        context.mounted &&
        isOriginCurrent() &&
        date == ref.read(selectedLogDateProvider) &&
        identical(owner, ref.read(trustedRecipeRepositoryProvider)) &&
        ownerVisit == ref.read(verifiedEntitlementOwnerVisitProvider) &&
        entitlementOwner == ref.read(verifiedEntitlementOwnerIdProvider),
  );
}

Future<bool?> _openDiaryRecipeLibrary(
  GoRouter router,
  DiaryRecipeLibraryEntry entry, {
  String? recipeId,
}) {
  if (!entry.isCurrent()) return Future.value(null);
  return router.push<bool>(
    Uri(
      path: '/wellness/recipes',
      queryParameters: recipeId == null ? null : {'recipe': recipeId},
    ).toString(),
    extra: entry,
  );
}

class DiarySavedRecipesButton extends ConsumerStatefulWidget {
  const DiarySavedRecipesButton({
    super.key,
    required this.mealType,
    this.searchQuery = '',
    this.onSaved,
  });

  final String mealType;
  final String searchQuery;
  final VoidCallback? onSaved;

  @override
  ConsumerState<DiarySavedRecipesButton> createState() =>
      _DiarySavedRecipesButtonState();
}

class _DiarySavedRecipesButtonState
    extends ConsumerState<DiarySavedRecipesButton> {
  bool _pickerOpen = false;

  @override
  Widget build(BuildContext context) => Align(
    widthFactor: 1,
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      key: const Key('diary-browse-saved-recipes'),
      icon: const Icon(Icons.menu_book_outlined),
      label: Text(_c(context, 'My recipes')),
      onPressed: _chooseRecipe,
    ),
  );

  Future<void> _chooseRecipe() async {
    if (_pickerOpen) return;
    _pickerOpen = true;
    try {
      final mealType = widget.mealType;
      final searchQuery = widget.searchQuery;
      final owner = ref.read(trustedRecipeRepositoryProvider);
      final navigator = Navigator.of(context);
      final router = GoRouter.maybeOf(context);
      final entry = _captureDiaryRecipeEntry(
        context,
        ref,
        mealType: mealType,
        search: searchQuery,
        isOriginCurrent: () => mounted && mealType == widget.mealType,
      );
      final current = entry.isCurrent;
      final route = MaterialPageRoute<Object>(
        builder: (pickerContext) => Scaffold(
          appBar: AppBar(title: Text(_c(pickerContext, 'My recipes'))),
          body: Consumer(
            builder: (context, ref, _) {
              if (!identical(
                owner,
                ref.watch(trustedRecipeRepositoryProvider),
              )) {
                return Center(
                  child: Text(
                    nutritionEntryText(
                      context,
                      'Account changed. Reopen the recipe.',
                      'تغيّر الحساب. أعد فتح الوصفة.',
                    ),
                  ),
                );
              }
              return _RecipesTab(
                onPick: (recipe) => Navigator.pop(pickerContext, recipe),
                onDiscover: router == null
                    ? null
                    : () => Navigator.pop(
                        pickerContext,
                        _DiaryRecipePickerAction.discover,
                      ),
              );
            },
          ),
        ),
      );
      final picked = await navigator.push(route);
      await route.completed;
      if (!current()) return;
      if (picked == _DiaryRecipePickerAction.discover && router != null) {
        final confirmed = await _openDiaryRecipeLibrary(router, entry);
        if (confirmed == true && current()) widget.onSaved?.call();
        return;
      }
      if (picked is! SavedTrustedRecipe) return;
      final confirmed = await navigator.push<bool>(
        MaterialPageRoute(
          builder: (_) => RecipeDiaryConfirmationPage(
            saved: picked,
            initialMealType: mealType,
            initialDate: entry.date,
          ),
        ),
      );
      if (confirmed == true && current()) widget.onSaved?.call();
    } finally {
      _pickerOpen = false;
    }
  }
}

/// The catalog match is displayed separately from searchable food records.
class DiaryRecipeSearchSuggestion extends ConsumerStatefulWidget {
  const DiaryRecipeSearchSuggestion({
    super.key,
    required this.mealType,
    required this.query,
    this.isSearchCurrent,
    this.onSaved,
  });

  final String mealType;
  final String query;
  final bool Function()? isSearchCurrent;
  final VoidCallback? onSaved;

  @override
  ConsumerState<DiaryRecipeSearchSuggestion> createState() =>
      _DiaryRecipeSearchSuggestionState();
}

class _DiaryRecipeSearchSuggestionState
    extends ConsumerState<DiaryRecipeSearchSuggestion> {
  bool _opening = false;

  bool _compatible(RecipeCatalogSummary recipe, {required bool watch}) {
    final preferences = watch
        ? ref.watch(dietaryPreferencesProvider)
        : ref.read(dietaryPreferencesProvider);
    final value = preferences.asData?.value;
    return !preferences.isLoading &&
        value != null &&
        recipe.isCompatibleWith(value);
  }

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null ||
        FoodSearchNormalizer.normalize(widget.query).runes.length < 2 ||
        widget.isSearchCurrent?.call() == false) {
      return const SizedBox.shrink();
    }
    final suggestions = ref.watch(recipeSearchSuggestionsProvider);
    final recipe = suggestions.asData?.value.uniqueMatch(widget.query);
    if (recipe == null || !_compatible(recipe, watch: true)) {
      return const SizedBox.shrink();
    }
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    return ListTile(
      key: ValueKey('diary-recipe-suggestion-${recipe.id}'),
      leading: const Icon(Icons.menu_book_outlined),
      title: Text(recipe.titleFor(locale)),
      subtitle: Text(_c(context, 'Recipe library')),
      onTap: () => _openSuggestion(router, recipe),
    );
  }

  Future<void> _openSuggestion(
    GoRouter router,
    RecipeCatalogSummary recipe,
  ) async {
    if (_opening) return;
    final mealType = widget.mealType;
    final query = widget.query;
    final entry = _captureDiaryRecipeEntry(
      context,
      ref,
      mealType: mealType,
      search: query,
      isOriginCurrent: () =>
          mounted &&
          widget.mealType == mealType &&
          widget.query == query &&
          widget.isSearchCurrent?.call() != false &&
          _compatible(recipe, watch: false),
    );
    _opening = true;
    try {
      final confirmed = await _openDiaryRecipeLibrary(
        router,
        entry,
        recipeId: recipe.id,
      );
      if (confirmed == true && entry.isCurrent()) widget.onSaved?.call();
    } finally {
      _opening = false;
    }
  }
}
