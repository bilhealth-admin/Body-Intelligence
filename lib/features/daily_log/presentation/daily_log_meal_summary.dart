part of 'daily_log_summary_widgets.dart';

class DailyMealDetailSummary extends StatelessWidget {
  const DailyMealDetailSummary({
    super.key,
    required this.meal,
    this.calorieGoal,
    this.carbsGoal,
    this.proteinGoal,
    this.fatGoal,
    this.macroDisplay,
    this.mealGoal,
    this.mealCalorieGoal,
    this.onEditMealGoal,
  });

  final MealWithItems? meal;
  final double? calorieGoal;
  final double? carbsGoal;
  final double? proteinGoal;
  final double? fatGoal;
  final MealMacroDisplay? macroDisplay;
  final NutritionGoalTarget? mealGoal;
  final double? mealCalorieGoal;
  final VoidCallback? onEditMealGoal;

  @override
  Widget build(BuildContext context) {
    final items = meal?.items ?? const <MealItem>[];
    final evidence = DailyLogNutritionEvidence.forItems(
      items,
      ownerKey: meal?.ownerKey,
    );
    double? total(TrackedNutrient nutrient) =>
        evidence.total(nutrient, emptyAsZero: true);
    final calories = total(TrackedNutrient.calories);
    final protein = total(TrackedNutrient.protein);
    final carbs = total(TrackedNutrient.carbohydrates);
    final fat = total(TrackedNutrient.fat);
    final mealCarbsGoal = mealGoal?.carbsGrams ?? carbsGoal;
    final mealFatGoal = mealGoal?.fatGrams ?? fatGoal;
    final mealProteinGoal = mealGoal?.proteinGrams ?? proteinGoal;
    double targetProgress(double? consumed, double? goal) =>
        consumed == null || goal == null || !goal.isFinite || goal <= 0
        ? 0
        : (consumed / goal).clamp(0.0, 1.0).toDouble();
    final scheme = Theme.of(context).colorScheme;
    final macroColors = DailyMealMacroPalette.forBrightness(scheme.brightness);
    return Container(
      key: const Key('daily-meal-detail-summary'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(26),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final calorieRing = DailyLogCalorieMacroRing(
            calories: calories,
            calorieGoal: mealGoal?.calories ?? mealCalorieGoal ?? calorieGoal,
            carbs: carbs,
            fat: fat,
            protein: protein,
            dimension: 136,
            mealDetailStyle: true,
            showGoal: false,
          );
          final stackMacros =
              constraints.maxWidth < 270 ||
              MediaQuery.textScalerOf(context).scale(1) >= 1.35;
          final dials = [
            _MealMacroDial(
              key: const Key('daily-meal-macro-carbs'),
              label: _summaryText(context, 'carbs'),
              grams: carbs,
              goalGrams: mealCarbsGoal,
              progress: targetProgress(carbs, mealCarbsGoal),
              displayPercent:
                  macroDisplay?.mode == MealMacroDisplayMode.percent,
              color: macroColors[0],
            ),
            _MealMacroDial(
              key: const Key('daily-meal-macro-fat'),
              label: _summaryText(context, 'fat'),
              grams: fat,
              goalGrams: mealFatGoal,
              progress: targetProgress(fat, mealFatGoal),
              displayPercent:
                  macroDisplay?.mode == MealMacroDisplayMode.percent,
              color: macroColors[1],
            ),
            _MealMacroDial(
              key: const Key('daily-meal-macro-protein'),
              label: _summaryText(context, 'proteinShort'),
              grams: protein,
              goalGrams: mealProteinGoal,
              progress: targetProgress(protein, mealProteinGoal),
              displayPercent:
                  macroDisplay?.mode == MealMacroDisplayMode.percent,
              color: macroColors[2],
            ),
          ];
          final totals = [
            for (final metric in [
              (_summaryText(context, 'proteinShort'), protein),
              (_summaryText(context, 'carbs'), carbs),
              (_summaryText(context, 'fat'), fat),
            ])
              NutrientMetric(
                label: metric.$1,
                value: metric.$2,
                unit: 'g',
                compact: true,
                unknownAsDash: true,
              ),
          ];
          final macroDials = stackMacros
              ? Column(
                  key: const Key('daily-meal-detail-macros'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: dials,
                )
              : Row(
                  key: const Key('daily-meal-detail-macros'),
                  children: [for (final dial in dials) Expanded(child: dial)],
                );
          final macroTotals = stackMacros
              ? Column(
                  key: const Key('daily-meal-detail-macro-totals'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: totals,
                )
              : IntrinsicHeight(
                  child: Row(
                    key: const Key('daily-meal-detail-macro-totals'),
                    spacing: 6,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final total in totals) Expanded(child: total),
                    ],
                  ),
                );
          final premiumNutrition = PremiumNutritionFieldsGroup(
            key: const Key('daily-meal-detail-premium-group'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  if (macroDisplay?.enabled ?? false) ...[
                    macroDials,
                    const SizedBox(height: 14),
                  ],
                  macroTotals,
                ],
              ),
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: calorieRing),
              const SizedBox(height: 14),
              premiumNutrition,
              const SizedBox(height: 12),
              _MealGoalSummary(
                goal: mealGoal,
                calorieOnly: mealCalorieGoal,
                onEdit: onEditMealGoal,
              ),
              if (items.isNotEmpty || mealGoal != null)
                _MealNutritionDetails(
                  evidence: evidence,
                  hasItems: items.isNotEmpty,
                  goal: mealGoal,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MealNutritionDetails extends StatelessWidget {
  const _MealNutritionDetails({
    required this.evidence,
    required this.hasItems,
    required this.goal,
  });

  final DailyLogNutritionEvidence evidence;
  final bool hasItems;
  final NutritionGoalTarget? goal;

  @override
  Widget build(BuildContext context) {
    final target = goal;
    double? knownTarget(double value) =>
        value.isFinite && value >= 0 ? value : null;

    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: const Key('daily-meal-analysis-details'),
        tilePadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        title: Text(
          context.strings.text('Nutrition'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        children: [
          if (hasItems)
            _metrics('mg', [
              for (final (nutrient, label) in const [
                (TrackedNutrient.sodium, RuntimeCopy.sodium),
                (TrackedNutrient.potassium, RuntimeCopy.potassium),
                (TrackedNutrient.magnesium, RuntimeCopy.magnesium),
              ])
                (
                  'daily-meal-mineral-${nutrient.name}',
                  context.strings.text(label),
                  evidence.total(nutrient),
                ),
            ]),
          if (target != null) ...[
            Padding(
              padding: EdgeInsets.only(top: hasItems ? 12 : 0, bottom: 6),
              child: Text(
                '${_summaryText(context, 'mealGoal')} · ${_summaryText(context, 'macros')}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            _metrics('g', [
              (
                'daily-meal-target-carbs',
                _summaryText(context, 'carbs'),
                knownTarget(target.carbsGrams),
              ),
              (
                'daily-meal-target-fat',
                _summaryText(context, 'fat'),
                knownTarget(target.fatGrams),
              ),
              (
                'daily-meal-target-protein',
                _summaryText(context, 'proteinShort'),
                knownTarget(target.proteinGrams),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _metrics(String unit, List<(String, String, double?)> values) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (key, label, value) in values)
        NutrientMetric(
          key: Key(key),
          label: label,
          value: value,
          unit: unit,
          compact: true,
        ),
    ],
  );
}

class _MealMacroDial extends ConsumerWidget {
  const _MealMacroDial({
    super.key,
    required this.label,
    required this.grams,
    required this.goalGrams,
    required this.progress,
    required this.color,
    required this.displayPercent,
  });

  final String label;
  final double? grams;
  final double? goalGrams;
  final double progress;
  final Color color;
  final bool displayPercent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compactLock = ref.watch(
      premiumNutritionValueVisibilityProvider.select(
        (visibility) => visibility.verifiedFreeDenied,
      ),
    );
    final hasGoal = goalGrams != null && goalGrams!.isFinite && goalGrams! > 0;
    final displayValue = grams == null
        ? '—'
        : displayPercent
        ? hasGoal
              ? '${(grams! / goalGrams! * 100).round()}%'
              : '—'
        : '${formatDiaryMacroGrams(grams!)} g';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PremiumNutritionGlass(
            compact: true,
            showLabel: false,
            compactLockIcon: true,
            child: compactLock
                ? const SizedBox.square(dimension: 48)
                : Semantics(
                    value: displayValue,
                    child: LayoutBuilder(
                      builder: (context, constraints) => SizedBox.square(
                        dimension: constraints.maxWidth.clamp(62.0, 82.0),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: ExcludeSemantics(
                                excluding: grams == null || !hasGoal,
                                child: BilStripedProgress(
                                  nutritionColors: true,
                                  child: CircularProgressIndicator(
                                    value: progress,
                                    strokeWidth: 6,
                                    color: color,
                                    backgroundColor: color.withValues(
                                      alpha: .13,
                                    ),
                                    strokeCap: StrokeCap.round,
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(9),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  displayValue,
                                  maxLines: 1,
                                  textDirection: TextDirection.ltr,
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                      ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _MealGoalSummary extends StatelessWidget {
  const _MealGoalSummary({this.goal, this.calorieOnly, this.onEdit});
  final NutritionGoalTarget? goal;
  final double? calorieOnly;
  final VoidCallback? onEdit;
  @override
  Widget build(BuildContext context) {
    final calories = goal?.calories ?? calorieOnly;
    final theme = Theme.of(context);
    return Column(
      key: const Key('daily-meal-detail-goal'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 3,
              child: Directionality(
                textDirection: Directionality.of(context),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _summaryText(context, 'mealGoal'),
                      key: const Key('daily-meal-goal-label'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    IconButton(
                      key: const Key('daily-meal-edit-goal'),
                      tooltip:
                          '${context.strings.text('Edit')} · ${_summaryText(context, 'mealGoal')}',
                      onPressed: onEdit,
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(48),
                        padding: EdgeInsets.zero,
                        foregroundColor: theme.colorScheme.onSurface,
                        shape: const CircleBorder(),
                      ),
                      icon: BilNavigationFeedback(
                        always: true,
                        child: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                theme.colorScheme.surfaceContainerLowest,
                                theme.colorScheme.surfaceContainerHigh,
                              ],
                            ),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                              width: .8,
                            ),
                          ),
                          child: const Icon(Icons.edit_outlined, size: 18),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  calories == null
                      ? '— ${_summaryText(context, 'kcal')}'
                      : '${formatDiaryMacroGrams(calories)} ${_summaryText(context, 'kcal')}',
                  key: const Key('daily-meal-goal-calories'),
                  textAlign: TextAlign.right,
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
