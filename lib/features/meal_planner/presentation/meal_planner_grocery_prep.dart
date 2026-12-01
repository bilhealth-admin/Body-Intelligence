part of 'meal_planner_page.dart';

extension _PlannerGroceryPrep on _MealPlannerPageState {
  List<PlannerGroceryItem> _groceryItems(
    WeeklyMealPlan plan,
    MealPlanPreferences preferences,
    Map<String, RecipeCatalogDetail> details,
    String locale,
  ) => [
    for (final item in _engine.groceryList(plan, preferences).entries)
      PlannerGroceryItem(item.key, item.key, item.value),
    ...releasedGroceries(plan, preferences.servings, details, locale),
  ];

  Widget _grocery(_PlannerCopy copy) {
    final plan = _plan;
    if (plan == null) return Center(child: Text(copy.text('generateFirst')));
    final items = _groceryItems(
      plan,
      _planPreferences,
      _releasedDetails,
      copy.language,
    )..sort((a, b) => a.title.compareTo(b.title));
    final incomplete = plan.meals.any(
      (meal) =>
          meal.releaseFingerprint != null &&
          !_releasedDetails.containsKey(meal.recipeId),
    );
    final editable =
        !_saving &&
        !_grocerySaveInFlight &&
        !_loadInFlight &&
        _loadError == null &&
        _readSnapshot != null;
    final sections = <PlannerGrocerySection, List<PlannerGroceryItem>>{};
    for (final item in items) {
      (sections[item.section] ??= []).add(item);
    }
    return _pinnedPlannerList(
      copy,
      title: 'groceryTitle',
      description: 'groceryBody',
      children: [
        if (incomplete) Text(copy.text('missingRecipe')),
        Builder(
          builder: (anchor) => OutlinedButton.icon(
            key: const Key('share-meal-plan-grocery-list'),
            // Do not export optimistic or stale checks before the owner-guarded
            // grocery transaction has committed or recovery has completed.
            onPressed: editable && !incomplete && items.isNotEmpty
                ? () => _shareGrocery(anchor, copy, sections)
                : null,
            icon: const Icon(Icons.ios_share_outlined),
            label: Text(copy.text('shareGrocery')),
          ),
        ),
        const SizedBox(height: 8),
        for (final section in PlannerGrocerySection.values)
          if (sections[section] case final rows?) ...[
            Semantics(
              header: true,
              child: Text(
                copy.text(section.name),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final item in rows)
              Row(
                children: [
                  Expanded(
                    child: CheckboxListTile(
                      key: ValueKey(item.key),
                      value: _checkedGrocery.contains(item.key),
                      onChanged: !editable
                          ? null
                          : (value) => _setGroceryStatus(
                              item.key,
                              value == true
                                  ? PlannerGroceryStatus.purchased
                                  : PlannerGroceryStatus.needed,
                            ),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(item.title),
                      subtitle: Text(
                        _pantryGrocery.contains(item.key)
                            ? '${_groceryAmount(item, copy)} · ${copy.text('atHome')}'
                            : _groceryAmount(item, copy),
                      ),
                    ),
                  ),
                  IconButton(
                    key: ValueKey('pantry-${item.key}'),
                    tooltip: copy.text(
                      _pantryGrocery.contains(item.key)
                          ? 'markNeeded'
                          : 'markAtHome',
                    ),
                    isSelected: _pantryGrocery.contains(item.key),
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home),
                    onPressed: !editable
                        ? null
                        : () => _setGroceryStatus(
                            item.key,
                            _pantryGrocery.contains(item.key)
                                ? PlannerGroceryStatus.needed
                                : PlannerGroceryStatus.atHome,
                          ),
                  ),
                ],
              ),
          ],
      ],
    );
  }

  Future<void> _shareGrocery(
    BuildContext anchor,
    _PlannerCopy copy,
    Map<PlannerGrocerySection, List<PlannerGroceryItem>> sections,
  ) async {
    final lines = <String>[
      copy.text('groceryTitle'),
      '',
      for (final section in PlannerGrocerySection.values)
        if (sections[section] case final rows?) ...[
          copy.text(section.name),
          for (final item in rows)
            '${item.title} · ${_groceryAmount(item, copy)} · ${copy.text(_checkedGrocery.contains(item.key)
                ? 'purchased'
                : _pantryGrocery.contains(item.key)
                ? 'atHome'
                : 'needed')}',
          '',
        ],
      '',
      copy.text('shareNotice'),
    ];
    try {
      final box = anchor.findRenderObject() as RenderBox?;
      final origin = box != null && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      await SharePlus.instance.share(
        ShareParams(text: lines.join('\n'), sharePositionOrigin: origin),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(copy.text('shareFailed'))));
    }
  }

  Widget _prep(_PlannerCopy copy) {
    final plan = _plan;
    if (plan == null) return Center(child: Text(copy.text('generateFirst')));
    return _pinnedPlannerList(
      copy,
      title: 'prepTitle',
      description: 'prepBody',
      children: [
        ...plan.meals.map((meal) {
          final released = _releasedDetails[meal.recipeId];
          if (released != null) {
            final steps =
                (released.localization(copy.language)['steps'] as List)
                    .cast<String>();
            return BilPearlMaterialCard(
              child: ExpansionTile(
                title: Text(
                  '${copy.day(meal.day)} — ${released.summary.titleFor(copy.language)}',
                ),
                subtitle: Text(
                  '${released.summary.totalMinutes} ${copy.text('minutes')}',
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                children: [
                  for (final step in steps.indexed)
                    Text('${step.$1 + 1}. ${step.$2}'),
                ],
              ),
            );
          }
          final recipe = meal.releaseFingerprint == null
              ? recipeById(meal.recipeId)
              : null;
          final details = recipe == null
              ? null
              : plannerRecipeDetails[recipe.id];
          if (recipe == null || details == null) {
            return BilPearlMaterialCard(
              child: ListTile(
                title: Text(copy.text('missingRecipe')),
                subtitle: Text(copy.day(meal.day)),
              ),
            );
          }
          return BilPearlMaterialCard(
            child: ExpansionTile(
              title: Text(
                '${copy.day(meal.day)} — ${PlannerRecipeDisplay.title(recipe, copy.language)}',
              ),
              subtitle: Text(
                '${copy.text('prep')}: ${details.prepMinutes} ${copy.text('minutes')} • '
                '${copy.text('cook')}: ${recipe.minutes} ${copy.text('minutes')}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,

              trailing: const BilCrystalExpansionIndicator(),
              children: details.steps.indexed
                  .map(
                    (step) => Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('${step.$1 + 1}. ${step.$2}'),
                    ),
                  )
                  .toList(growable: false),
            ),
          );
        }),
      ],
    );
  }
}
