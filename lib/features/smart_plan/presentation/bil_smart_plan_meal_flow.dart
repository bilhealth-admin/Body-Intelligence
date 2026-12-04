part of 'bil_smart_plan_page.dart';

typedef _ReplacementRecipe = ({String id, String title, String searchText});

class _PlanRecipeReplacementPicker extends StatefulWidget {
  const _PlanRecipeReplacementPicker({
    required this.locale,
    required this.loadRecipes,
    required this.onPreview,
  });

  final String locale;
  final Future<List<RecipeCatalogSummary>> Function() loadRecipes;
  final ValueChanged<String> onPreview;

  @override
  State<_PlanRecipeReplacementPicker> createState() =>
      _PlanRecipeReplacementPickerState();
}

class _PlanRecipeReplacementPickerState
    extends State<_PlanRecipeReplacementPicker> {
  late Future<List<_ReplacementRecipe>> _choices;
  String _query = '';
  String? _selected;

  @override
  void initState() {
    super.initState();
    _choices = _load();
  }

  Future<List<_ReplacementRecipe>> _load() async => [
    for (final recipe in await widget.loadRecipes())
      (
        id: recipe.id,
        title: recipe.titleFor(widget.locale),
        searchText: FoodSearchNormalizer.normalize(
          '${recipe.title} ${recipe.localizedTitles.values.join(' ')}',
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    String t(String en, String ar) => _smartPlanText(context, en, ar);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: FutureBuilder<List<_ReplacementRecipe>>(
        future: _choices,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: t('Loading recipes', 'تحميل الوصفات'),
                ),
              ),
            );
          }
          if (snapshot.hasError) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t('Could not load recipes.', 'تعذر تحميل الوصفات.')),
                TextButton(
                  onPressed: () => setState(() {
                    _query = '';
                    _selected = null;
                    _choices = _load();
                  }),
                  child: Text(t('Retry', 'إعادة المحاولة')),
                ),
              ],
            );
          }
          final choices = snapshot.requireData;
          if (choices.isEmpty) {
            return Text(t('No matching recipes.', 'لا توجد وصفات مطابقة.'));
          }
          final matches = choices
              .where((recipe) => recipe.searchText.contains(_query))
              .toList(growable: false);
          final selected = _selected;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('bil-smart-plan-meal-replacement'),
                decoration: InputDecoration(
                  labelText: t(
                    'Search compatible recipes',
                    'ابحث في الوصفات المتوافقة',
                  ),
                  prefixIcon: const Icon(Icons.search_rounded),
                ),
                onChanged: (value) => setState(() {
                  _query = FoodSearchNormalizer.normalize(value);
                  _selected = null;
                }),
              ),
              const SizedBox(height: 8),
              if (matches.isEmpty)
                Text(t('No matching recipes.', 'لا توجد وصفات مطابقة.'))
              else
                SizedBox(
                  height: 190,
                  child: ListView.builder(
                    primary: false,
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final recipe = matches[index];
                      return ListTile(
                        key: ValueKey(
                          'bil-smart-plan-recipe-option-${recipe.id}',
                        ),
                        title: Text(recipe.title),
                        selected: recipe.id == selected,
                        trailing: recipe.id == selected
                            ? const Icon(Icons.check_circle_outline_rounded)
                            : null,
                        onTap: () => setState(() => _selected = recipe.id),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: selected == null
                    ? null
                    : () => widget.onPreview(selected),
                child: Text(t('Preview replacement', 'معاينة الاستبدال')),
              ),
            ],
          );
        },
      ),
    );
  }
}

extension _BilSmartPlanMeals on _BilSmartPlanPageState {
  Future<void> _reviewMeal(BilPlanDay day, BilPlanMeal meal) async {
    final current = _plan;
    final epoch = _ownerEpoch;
    if (current == null || _busy) return;
    _mutate(() => _busy = true);
    try {
      _checkAccess();
      final dietary = await ref
          .read(dietaryPreferencesRepositoryProvider)
          .read();
      const catalog = BilSmartPlanCatalog();
      final detail = await catalog.recipeDetail(
        meal.recipeId,
        dietary,
        style: current.recipeStyle,
      );
      if (!mounted || epoch != _ownerEpoch) return;
      _checkAccess();
      final locale = BilLocalePolicy.canonicalTag(
        Localizations.localeOf(context),
      );
      final facts = detail == null ? null : catalog.sourcedNutrition(detail);
      final snapshot = await BilSmartPlanNutritionGoals.readSavedSnapshot(
        _repository.preferences,
      );
      final schedule = await ref
          .read(nutritionGoalScheduleRepositoryProvider)
          .read();
      final target = BilSmartPlanNutritionGoals.forDate(
        date: BilPlanDate.parse(day.date),
        snapshot: snapshot,
        schedule: schedule,
      );
      if (!mounted || epoch != _ownerEpoch) return;
      _checkAccess();
      final canChange =
          current.status == BilPlanStatus.active &&
          day.date.compareTo(
                BilPlanDate.iso(ref.read(bilSmartPlanClockProvider)()),
              ) >=
              0;
      String? previewedRecipeId;
      final replacement = await _reviewSurface(
        () => showBilModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (sheet) => SafeArea(
            child: BilPinnedHeaderBody(
              shrinkWrap: true,
              header: Padding(
                key: const Key("smart-plan-meal-pinned-heading"),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            catalog.recipeTitle(meal.recipeId, locale: locale),
                            style: bilPageHeadingStyle(sheet),
                          ),
                        ),
                        if (detail != null)
                          BilSmartPlanBookButton(
                            key: const ValueKey('bil-smart-plan-meal-sources'),
                            label: _t('Recipe and sources', 'الوصفة والمصادر'),
                            onPressed: () =>
                                Navigator.pop(sheet, '__open_recipe__'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('${day.date} · ${_mealSlot(meal.slot)}'),
                    const SizedBox(height: 12),
                    Text(
                      _t(
                        'Planned meal only. Nothing here records food as eaten.',
                        'وجبة مخططة فقط. لا يُسجّل الطعام كمأكول من هنا.',
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
              body: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (target != null) ...[
                      Text(
                        _t(
                          'Saved daily nutrition goal',
                          'الهدف الغذائي اليومي المحفوظ',
                        ),
                        style: Theme.of(sheet).textTheme.titleMedium,
                      ),
                      Text('${target.values['kcal']!.round()} kcal'),
                      Text(
                        _t(
                          'This is your saved goal, not food consumed or a new recommendation. Recipes show one source serving; review portions in the recipe.',
                          'هذا هدفك المحفوظ، وليس طعامًا مستهلكًا أو توصية جديدة. تعرض الوصفات حصة من المصدر؛ راجع الحصص في الوصفة.',
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (facts != null) ...[
                      Text(
                        _t(
                          'Source-calculated values per serving',
                          'قيم محسوبة من المصدر لكل حصة',
                        ),
                        style: Theme.of(sheet).textTheme.titleMedium,
                      ),
                      Text(
                        '${facts['kcal']!.round()} kcal · ${facts['proteinG']!.toStringAsFixed(1)} ${_t('g protein', 'غ بروتين')} · '
                        '${facts['carbohydrateG']!.toStringAsFixed(1)} ${_t('g carbs', 'غ كربوهيدرات')} · ${facts['fatG']!.toStringAsFixed(1)} ${_t('g fat', 'غ دهون')}',
                      ),
                    ] else
                      Text(
                        _t(
                          'Verified nutrition values are unavailable for this suggestion.',
                          'لا تتوفر قيم غذائية موثقة لهذا الاقتراح.',
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () =>
                          Navigator.pop(sheet, '__browse_recipes__'),
                      icon: const Icon(Icons.menu_book_outlined),
                      label: Text(_t('Browse recipes', 'تصفّح الوصفات')),
                    ),
                    if (canChange)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _smartPlanActionInk(context),
                        ),
                        key: const ValueKey('bil-smart-plan-meal-schedule'),
                        onPressed: () => Navigator.pop(sheet, '__reschedule__'),
                        icon: const Icon(Icons.swap_horiz_rounded),
                        label: Text(_t('Swap meal dates', 'تبديل موعد الوجبة')),
                      ),
                    if (canChange)
                      _PlanRecipeReplacementPicker(
                        locale: locale,
                        loadRecipes: () => catalog.replacementRecipes(
                          slot: meal.slot,
                          dietary: dietary,
                          currentRecipeId: meal.recipeId,
                          style: current.recipeStyle,
                        ),
                        onPreview: (recipeId) {
                          previewedRecipeId = recipeId;
                          Navigator.pop(sheet, recipeId);
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      if (!mounted || epoch != _ownerEpoch || replacement == null) return;
      _checkAccess();
      if (replacement == '__reschedule__') {
        await _swapMealDates(day, meal);
        return;
      }
      if (replacement == '__open_recipe__' ||
          replacement == '__browse_recipes__') {
        await context.push(
          Uri(
            path: '/wellness/recipes',
            queryParameters: {
              if (replacement == '__open_recipe__') 'recipe': meal.recipeId,
              'date': day.date,
              'meal': meal.slot.name,
            },
          ).toString(),
        );
        return;
      }
      if (replacement != previewedRecipeId) {
        throw StateError('smart_plan_dietary_boundary_changed');
      }
      final latestDietary = await ref
          .read(dietaryPreferencesRepositoryProvider)
          .read();
      if (!mounted || epoch != _ownerEpoch) return;
      _checkAccess();
      final replacementDetail = await catalog.recipeDetail(
        replacement,
        latestDietary,
        style: current.recipeStyle,
      );
      if (!mounted || epoch != _ownerEpoch) return;
      _checkAccess();
      if (replacementDetail == null ||
          !catalog.allowsReplacementRecipe(
            replacementDetail,
            latestDietary,
            slot: meal.slot,
            style: current.recipeStyle,
          )) {
        throw StateError('smart_plan_dietary_boundary_changed');
      }
      final confirm = await _confirmDialog(
        context: context,
        builder: (dialog) => BilPearlMaterialAlertDialog(
          scrollable: true,
          title: Text(_t('Review meal replacement', 'مراجعة استبدال الوجبة')),
          content: Text(
            '${catalog.recipeTitle(meal.recipeId, locale: locale)}\n↓\n'
            '${catalog.recipeTitle(replacement, locale: locale)}\n\n${day.date} · ${_mealSlot(meal.slot)}',
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: _smartPlanActionInk(context),
              ),
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(_t('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(_t('Confirm', 'تأكيد')),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted || epoch != _ownerEpoch) return;
      _checkAccess();
      final confirmedDietary = await ref
          .read(dietaryPreferencesRepositoryProvider)
          .read();
      if (!mounted || epoch != _ownerEpoch) return;
      _checkAccess();
      if (!catalog.allowsReplacementRecipe(
        replacementDetail,
        confirmedDietary,
        slot: meal.slot,
        style: current.recipeStyle,
      )) {
        throw StateError('smart_plan_dietary_boundary_changed');
      }
      final next = current.replaceMeal(
        date: BilPlanDate.parse(day.date),
        slot: meal.slot,
        recipeId: replacement,
        now: ref.read(bilSmartPlanClockProvider)(),
      );
      await _save(next, prior: current.revision);
    } on Object catch (error) {
      if (mounted && epoch == _ownerEpoch) {
        _mutate(() => _error = error.toString());
      }
    } finally {
      if (mounted && epoch == _ownerEpoch) _mutate(() => _busy = false);
    }
  }
}
