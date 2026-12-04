part of 'food_log_page.dart';

extension _FoodLogTileWidgets on _FoodLogPageState {
  Widget _buildFoodTile(
    BuildContext context,
    NutritionPickerSearchRow food, {
    required String localeTag,
    required _FoodLogRowOrigin origin,
    Widget? guide,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final copy = context.strings;
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final local = food is SavedNutritionPickerRow ? food.food : null;
    final tileId = local?.id.toString() ?? food.id;
    final summary = _inlineSavedRows[origin.row]?.summary;
    final saved =
        summary != null ||
        (local != null && _recentlySavedFoodIds.contains(local.id));
    final adding = local != null && addingFoodIds.contains(local.id);
    final addingRow = _addingFoodRows[local?.id];
    final loading =
        (origin.row.$1 == _FoodLogRowGroup.search &&
            _openingPreview?.id == origin.row.$2) ||
        (adding && (addingRow == null || addingRow == origin.row));
    final calories = summary == null
        ? (local?.calories ?? food.knownValue(FoodNutrient.calories))
        : summary.calories;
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
      ?serving,
    ].join(' · ');
    void select({required bool quick}) {
      if (!identical(diaryVisit, ref.read(diaryDateVisitProvider)) ||
          !identical(origin.visit, _foodRowVisit)) {
        return;
      }
      if (local != null) {
        unawaited(_addFood(context, local, quick: quick, origin: origin));
      } else {
        unawaited(_addPreviewFood(context, food, quick: quick, origin: origin));
      }
    }

    final maySelect = !adding && !loading && _openingPreview == null;
    return KeyedSubtree(
      key: _foodTargets.putIfAbsent(origin.row, GlobalKey.new),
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
                        liveRegion: summary != null,
                        excludeSemantics: true,
                        child: summary != null
                            ? const FoodLogInlineSaveCelebration()
                            : CircleAvatar(
                                radius: 19,
                                backgroundColor: scheme.primary,
                                foregroundColor: scheme.onPrimary,
                                child: const Icon(
                                  Icons.check_rounded,
                                  size: 21,
                                ),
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
            if (summary != null &&
                ref
                    .watch(premiumNutritionValueVisibilityProvider)
                    .valuesVisible)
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final copy = context.strings;
    final badge = SavedServingNutritionBadge.choose(
      calories: item.calories,
      protein: item.protein,
      saturatedFat: item.saturatedFat,
      fat: item.fat,
    );
    final List<Widget> feedback;
    if (badge != null) {
      final labels = FoodLogRuntimeCopy.nutritionBadgeLabels(localeTag);
      final (label, grams, tone, icon) = switch (badge) {
        SavedServingNutritionBadge.highProtein => (
          labels.highProtein,
          item.protein!,
          BilProgressTone.protein,
          Icons.bolt_outlined,
        ),
        SavedServingNutritionBadge.lowSaturatedFat => (
          labels.lowSaturatedFat,
          item.saturatedFat!,
          BilProgressTone.fat,
          Icons.water_drop_outlined,
        ),
      };
      final amount = FoodPresentationLocalizer.servingText(
        amount: copy.number(grams),
        unit: 'g',
        localeTag: localeTag,
      );
      final accent = BilProgressPalette.color(tone, theme.brightness);
      feedback = [
        DecoratedBox(
          key: ValueKey('food-log-serving-badge-${badge.name}'),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              accent.withValues(alpha: .18),
              colors.surfaceContainerLow,
            ),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                ExcludeSemantics(child: Icon(icon, size: 14, color: accent)),
                Flexible(
                  child: Text(
                    '$label · $amount',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ];
    } else {
      feedback = [
        for (final (label, grams, tone) in [
          ('Protein', item.protein, BilProgressTone.protein),
          ('Carbs', item.carbohydrates, BilProgressTone.carbs),
          ('Fat', item.fat, BilProgressTone.fat),
        ])
          if (grams != null)
            _buildInlineMacroChip(
              theme,
              tone,
              '${copy.text(label)} ${FoodPresentationLocalizer.servingText(amount: copy.number(grams), unit: 'g', localeTag: localeTag)}',
            ),
      ];
    }
    if (feedback.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(15, 0, 15, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: colors.outlineVariant.withValues(alpha: .7)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, runSpacing: 5, children: feedback),
        ),
      ),
    );
  }

  Widget _buildInlineMacroChip(
    ThemeData theme,
    BilProgressTone tone,
    String label,
  ) {
    final accent = BilProgressPalette.color(tone, theme.brightness);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      key: ValueKey('food-log-inline-macro-${tone.name}'),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: .18),
          scheme.surfaceContainerLow,
        ),
        border: Border.all(color: accent.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 4),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurface),
        ),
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
