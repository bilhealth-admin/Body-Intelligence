part of 'intelligence_center_page.dart';

final _coachTodayMealsProvider = StreamProvider.autoDispose
    .family<List<MealWithItems>, String>((ref, day) {
      return ref
          .watch(mealRepositoryProvider)
          .watchMealsForDate(DateTime.parse(day));
    });

final _coachTodayPlannerPreferenceProvider = StreamProvider.autoDispose
    .family<String?, String>((ref, key) {
      return ref.watch(preferencesRepositoryProvider).watch(key);
    });

final _coachTodayMacroAccessProvider = Provider.autoDispose<bool>((ref) {
  final access = ref.watch(verifiedSubscriptionAccessProvider).asData?.value;
  return access != null &&
      access.authority == EntitlementAuthority.verifiedServer &&
      access.plan != CommercePlan.free;
});

final _coachTodayRecipeResultsProvider = FutureProvider.autoDispose
    .family<
      ({bool hasRemaining, List<CoachTodayRecipeSuggestion> suggestions}),
      String
    >((ref, day) async {
      final ownerVisit = ref.watch(verifiedEntitlementOwnerVisitProvider);
      final owner = ref.watch(verifiedEntitlementOwnerIdProvider);
      final includeMacros = ref.watch(_coachTodayMacroAccessProvider);
      final database = ref.watch(databaseProvider);
      final preferences = ref.watch(preferencesRepositoryProvider);
      if (database.localOwnerId != owner || preferences.localOwnerId != owner) {
        throw StateError('coach_today_recipe_owner_changed');
      }
      final contextFuture = ref.watch(coachContextSnapshotProvider.future);
      final dietaryFuture = ref.watch(dietaryPreferencesProvider.future);
      final plannerPrefs = ref.watch(
        _coachTodayPlannerPreferenceProvider(
          'mealPlanner.preferences.v1',
        ).future,
      );
      final savedWeek = ref.watch(
        _coachTodayPlannerPreferenceProvider('mealPlanner.week.v1').future,
      );
      final pantry = ref.watch(
        _coachTodayPlannerPreferenceProvider('mealPlanner.pantry.v1').future,
      );
      final catalog = ref.watch(recipeReleaseRepositoryProvider);
      final snapshot = await contextFuture;
      final remaining = coachTodayRecipeRemaining(
        snapshot,
        day,
        includeMacros: includeMacros,
      );
      final dietary = await dietaryFuture;
      final savedPreferences = await plannerPrefs;
      final atHome = coachTodayPantryIngredients(await savedWeek, await pantry);
      bool current() =>
          ref.mounted &&
          ref.read(verifiedEntitlementOwnerVisitProvider) == ownerVisit &&
          ref.read(_coachTodayMacroAccessProvider) == includeMacros &&
          identical(ref.read(databaseProvider), database);
      if (!current()) {
        return (
          hasRemaining: false,
          suggestions: const <CoachTodayRecipeSuggestion>[],
        );
      }
      final suggestions = await CoachTodayRecipeSuggestions(catalog).find(
        remaining: remaining,
        dietary: dietary,
        preferences: savedPreferences == null
            ? const MealPlanPreferences()
            : MealPlanPreferences.fromJson(
                jsonDecode(savedPreferences) as Map<String, dynamic>,
              ),
        atHome: atHome,
        isCurrent: current,
        includeMacros: includeMacros,
      );
      return (hasRemaining: remaining != null, suggestions: suggestions);
    }, dependencies: [coachContextSnapshotProvider]);

extension _CoachTodayRecipeEntry on _IntelligenceCenterPageState {
  Future<void> _showCoachTodayRecipes() async {
    final database = ref.read(databaseProvider);
    final ownerVisit = ref.read(verifiedEntitlementOwnerVisitProvider);
    bool current() =>
        mounted &&
        identical(database, ref.read(databaseProvider)) &&
        ownerVisit == ref.read(verifiedEntitlementOwnerVisitProvider);
    final selection = await showBilPearlBottomSheet<({Uri route, String day})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CoachTodayRecipeSheet(isCurrent: current),
    );
    if (selection == null || !current()) return;
    final policy = ref.read(diaryDayPolicyProvider).asData?.value;
    final now = ref.read(intelligenceConversationClockProvider)();
    if (policy?.resolve(occurredAt: now).dayKey != selection.day) return;
    await _openCoachRoute(selection.route.toString(), push: true);
  }
}

class _CoachTodayRecipeSheet extends ConsumerStatefulWidget {
  const _CoachTodayRecipeSheet({required this.isCurrent});

  final bool Function() isCurrent;

  @override
  ConsumerState<_CoachTodayRecipeSheet> createState() =>
      _CoachTodayRecipeSheetState();
}

class _CoachTodayRecipeSheetState
    extends ConsumerState<_CoachTodayRecipeSheet> {
  final _replaced = <String>{};
  Timer? _clock;
  String? _day;

  String? _currentDay() => ref
      .read(diaryDayPolicyProvider)
      .asData
      ?.value
      .resolve(occurredAt: ref.read(intelligenceConversationClockProvider)())
      .dayKey;

  @override
  void initState() {
    super.initState();
    _day = _currentDay();
    _clock = Timer.periodic(const Duration(seconds: 15), (_) {
      final next = _currentDay();
      if (_day == next || !mounted) return;
      setState(() {
        _day = next;
        _replaced.clear();
      });
      ref.invalidate(coachContextSnapshotProvider);
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  String _copy(String english, String arabic) =>
      intelligenceText(context, english, arabic);

  String get _locale =>
      BilLocalePolicy.canonicalTag(Localizations.localeOf(context));

  String _label(CoachTodayRecipeLabel label) =>
      CoachTodayRecipeCopy.text(label, _locale);

  void _choose(Uri route, String day) {
    if (!widget.isCurrent()) return;
    if (_currentDay() != day) {
      setState(() {
        _day = _currentDay();
        _replaced.clear();
      });
      ref.invalidate(coachContextSnapshotProvider);
      return;
    }
    Navigator.of(context).pop((route: route, day: day));
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(verifiedEntitlementOwnerVisitProvider);
    ref.watch(databaseProvider);
    ref.watch(diaryDayPolicyProvider);
    final day = widget.isCurrent() ? _currentDay() : null;
    return BilFrostedPanel(
      child: SafeArea(
        top: false,
        child: BilPinnedHeaderBody(
          shrinkWrap: true,
          header: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: Text(
              _copy('What should I eat now?', 'ماذا آكل الآن؟'),
              style: bilPageHeadingStyle(context),
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: day == null
                ? _status(_label(CoachTodayRecipeLabel.unavailableDay))
                : _buildDay(day),
          ),
        ),
      ),
    );
  }

  Widget _buildDay(String day) {
    final showMacros = ref.watch(_coachTodayMacroAccessProvider);
    ref.listen(_coachTodayMealsProvider(day), (previous, next) {
      if (previous?.asData == null || next.asData == null) return;
      _replaced.clear();
      ref.invalidate(coachContextSnapshotProvider);
    });
    return ref
        .watch(_coachTodayRecipeResultsProvider(day))
        .when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (_, _) => Column(
            children: [
              _status(_label(CoachTodayRecipeLabel.unavailableRecipes)),
              TextButton(
                onPressed: () {
                  ref.invalidate(coachContextSnapshotProvider);
                  ref.invalidate(_coachTodayRecipeResultsProvider(day));
                },
                child: Text(_copy('Try again', 'حاول مجددًا')),
              ),
            ],
          ),
          data: (result) => _results(
            day,
            result.hasRemaining,
            result.suggestions,
            showMacros: showMacros,
          ),
        );
  }

  Widget _status(String text) => Padding(
    padding: const EdgeInsets.all(12),
    child: Text(text, textAlign: TextAlign.center),
  );

  Widget _results(
    String day,
    bool hasRemaining,
    List<CoachTodayRecipeSuggestion> recommendations, {
    required bool showMacros,
  }) {
    final visible = recommendations
        .where((option) => !_replaced.contains(option.summary.id))
        .toList(growable: false);
    if (visible.isEmpty) {
      return _status(
        hasRemaining
            ? _copy('No matching recipes.', 'لا توجد وصفات مطابقة.')
            : _label(CoachTodayRecipeLabel.unavailableRemaining),
      );
    }
    final number = MaterialLocalizations.of(context).formatDecimal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _status(_label(CoachTodayRecipeLabel.fitsRemaining)),
        for (final recipe in visible.take(3))
          BilPearlMaterialCard(
            key: ValueKey('coach-today-recipe-${recipe.summary.id}'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipe.summary.titleFor(_locale),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    '${number(recipe.summary.totalMinutes)} ${_copy('min', 'د')} · ${_copy('Per serving', 'لكل حصة')}',
                  ),
                  Text(
                    key: const Key('coach-today-recipe-kcal'),
                    '${number(recipe.nutrition['kcal']!.round())} ${_copy('kcal', 'سعرة')}',
                  ),
                  if (showMacros && recipe.nutrition.containsKey('proteinG'))
                    Text(
                      key: const Key('coach-today-recipe-macros'),
                      '${number(recipe.nutrition['proteinG']!.round())} ${_copy('g protein', 'غ بروتين')} · '
                      '${number(recipe.nutrition['carbohydrateG']!.round())} ${_copy('g carbs', 'غ كربوهيدرات')} · '
                      '${number(recipe.nutrition['fatG']!.round())} ${_copy('g fat', 'غ دهون')}',
                    ),
                  if (recipe.ingredientsAtHome.isNotEmpty)
                    Text(
                      '${_label(CoachTodayRecipeLabel.atHome)} · ${number(recipe.ingredientsAtHome.length)}',
                    ),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () => _choose(
                          Uri(
                            path: '/wellness/recipes',
                            queryParameters: {
                              'recipe': recipe.summary.id,
                              'date': day,
                            },
                          ),
                          day,
                        ),
                        child: Text(_label(CoachTodayRecipeLabel.viewRecipe)),
                      ),
                      TextButton(
                        onPressed: () => _choose(
                          Uri(
                            path: '/meal-planner',
                            queryParameters: {
                              'recipeId': recipe.summary.id,
                              'date': day,
                            },
                          ),
                          day,
                        ),
                        child: Text(_label(CoachTodayRecipeLabel.planRecipe)),
                      ),
                      if (visible.length > 3)
                        TextButton(
                          onPressed: () =>
                              setState(() => _replaced.add(recipe.summary.id)),
                          child: Text(_label(CoachTodayRecipeLabel.swap)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
