part of 'food_log_page.dart';

extension _FoodLogTileWidgets on _FoodLogPageState {
  Widget _buildFoodTile(
    BuildContext context,
    NutritionPickerSearchRow food, {
    required String localeTag,
    Widget? guide,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final copy = context.strings;
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final local = food is SavedNutritionPickerRow ? food.food : null;
    final tileId = local?.id.toString() ?? food.id;
    final saved = local != null && _recentlySavedFoodIds.contains(local.id);
    final summary = saved ? _inlineSavedFood : null;
    final loading =
        _openingPreview?.id == food.id ||
        (local != null && addingFoodIds.contains(local.id));
    final calories =
        summary?.calories ??
        (local?.calories ?? food.knownValue(FoodNutrient.calories));
    final name = FoodPresentationLocalizer.foodName(
      name: food.name,
      arabicName: food.arabicName,
      localeTag: localeTag,
      isCustom: food.isCustom,
      source: food.sourceLabel,
    );
    final serving =
        summary?.portion ??
        FoodPresentationLocalizer.browseServingText(
          amount: copy.number(food.servingSize),
          unit: food.servingUnit,
          localeTag: localeTag,
        );
    final subtitle = [
      if (calories != null)
        '${copy.number(calories.round())} ${copy.text('kcal')}',
      if (serving != null) serving,
    ].join(' · ');
    void select({required bool quick}) {
      if (!identical(diaryVisit, ref.read(diaryDateVisitProvider))) return;
      if (local != null) {
        unawaited(_addFood(context, local, quick: quick));
      } else {
        unawaited(_addPreviewFood(context, food, quick: quick));
      }
    }

    final maySelect = !loading && _openingPreview == null;
    return KeyedSubtree(
      key: local == null
          ? ValueKey(food.id)
          : _foodTargets.putIfAbsent(local.id, GlobalKey.new),
      child: BilPearlMaterialCard(
        key: Key('food-log-food-$tileId'),
        margin: const EdgeInsets.only(bottom: 8),
        elevation: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              key: Key('food-log-review-$tileId'),
              onTap: maySelect ? () => select(quick: false) : null,
              contentPadding: const EdgeInsetsDirectional.fromSTEB(15, 2, 8, 2),
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (food.verified)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 6),
                      child: Tooltip(
                        message: _t(context, 'Verified'),
                        child: Icon(
                          Icons.verified_rounded,
                          color: scheme.brightness == Brightness.dark
                              ? const Color(0xFF80DBAD)
                              : const Color(0xFF087A43),
                          size: 16,
                        ),
                      ),
                    ),
                ],
              ),
              subtitle: subtitle.isEmpty ? null : Text(subtitle),
              trailing: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: loading
                    ? SizedBox(
                        key: Key('food-log-saving-$tileId'),
                        width: 48,
                        child: TickerMode(
                          enabled:
                              _activeServingReviews == 0 &&
                              (ModalRoute.isCurrentOf(context) ?? true),
                          child: const BilFeatureWelcomeStatus(),
                        ),
                      )
                    : saved
                    ? Semantics(
                        key: Key('food-log-saved-$tileId'),
                        label: _t(context, 'Added to diary'),
                        child: CircleAvatar(
                          radius: 19,
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                          child: const Icon(Icons.check_rounded, size: 21),
                        ),
                      )
                    : FirstUseTargetGuide(
                        guide: guide,
                        child: IconButton(
                          key: Key('food-log-add-$tileId'),
                          tooltip: _t(context, 'Add'),
                          onPressed: maySelect
                              ? () => select(quick: true)
                              : null,
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.primaryContainer,
                            foregroundColor: scheme.onPrimaryContainer,
                          ),
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ),
              ),
            ),
            if (summary != null)
              _buildInlineMealMacros(context, summary, localeTag),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineMealMacros(
    BuildContext context,
    SavedMealFoodSummary item,
    String localeTag,
  ) {
    final colors = Theme.of(context).colorScheme;
    final copy = context.strings;
    final badge = SavedServingNutritionBadge.choose(
      calories: item.calories,
      protein: item.protein,
      saturatedFat: item.saturatedFat,
      fat: item.fat,
    );
    if (badge != null) {
      final labels = FoodLogRuntimeCopy.nutritionBadgeLabels(localeTag);
      final (label, grams, surface, textColor, icon) = switch (badge) {
        SavedServingNutritionBadge.highProtein => (
          labels.highProtein,
          item.protein!,
          colors.primaryContainer,
          colors.onPrimaryContainer,
          Icons.bolt_outlined,
        ),
        SavedServingNutritionBadge.lowSaturatedFat => (
          labels.lowSaturatedFat,
          item.saturatedFat!,
          colors.secondaryContainer,
          colors.onSecondaryContainer,
          Icons.water_drop_outlined,
        ),
      };
      final amount = FoodPresentationLocalizer.servingText(
        amount: copy.number(grams),
        unit: 'g',
        localeTag: localeTag,
      );
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(15, 0, 12, 10),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: DecoratedBox(
            key: ValueKey('food-log-serving-badge-${badge.name}'),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Icon(icon, size: 15, color: textColor),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      '$label · $amount',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: textColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final macros = [
      (
        label: copy.text('Protein'),
        grams: item.protein,
        color: AppColors.protein,
      ),
      (
        label: copy.text('Carbs'),
        grams: item.carbohydrates,
        color: AppColors.carbs,
      ),
      (label: copy.text('Fat'), grams: item.fat, color: AppColors.fats),
    ].where((macro) => macro.grams != null);
    if (macros.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(15, 0, 12, 10),
      child: Wrap(
        spacing: 6,
        runSpacing: 5,
        children: [
          for (final macro in macros)
            DecoratedBox(
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  macro.color.withValues(alpha: .16),
                  colors.surfaceContainerLow,
                ),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 4),
                child: Text(
                  '${macro.label} ${FoodPresentationLocalizer.servingText(amount: copy.number(macro.grams!), unit: 'g', localeTag: localeTag)}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 70),
    child: Column(
      children: [
        const BilSemanticIconBadge(
          kind: BilSemanticIconKind.foodSearch,
          size: 74,
        ),
        const SizedBox(height: 20),
        Text(
          _t(context, 'No foods found'),
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          _t(context, 'Create and save your favorites for quick logging.'),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
