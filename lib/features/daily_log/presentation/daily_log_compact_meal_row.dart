part of 'daily_log_meals_list.dart';

/// Planning remains discoverable inside the meal, away from Today's overview.
class DailyMealPlannerAction extends StatelessWidget {
  const DailyMealPlannerAction({
    super.key,
    required this.mealType,
    required this.onPressed,
  });
  final String mealType;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    key: Key('daily-meal-planner-$mealType'),
    tooltip: _mealListText(context, 'logFood'),
    onPressed: onPressed,
    icon: const Icon(Icons.event_note_rounded),
  );
}

/// Today's row opens the existing meal editor. Evidence, quantities and goals
/// remain owned by the repositories and the dedicated meal screen.
class _DiaryCompactMealRow extends StatelessWidget {
  const _DiaryCompactMealRow({
    super.key,
    required this.type,
    required this.title,
    required this.meal,
    this.previousMeal,
    this.onReviewPrevious,
    required this.onOpen,
    required this.onQuickAdd,
    required this.onQuickMacroAdd,
    required this.calorieGoalOnly,
  });

  final String type;
  final String title;
  final MealWithItems? meal;
  final MealWithItems? previousMeal;
  final ValueChanged<MealWithItems>? onReviewPrevious;
  final VoidCallback onOpen;
  final VoidCallback? onQuickAdd;
  final ValueChanged<String>? onQuickMacroAdd;
  final bool calorieGoalOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = meal?.items ?? const <MealItem>[];
    final calories = DailyLogNutritionEvidence.forItems(
      items,
      ownerKey: meal?.ownerKey,
    ).total(TrackedNutrient.calories);
    final value = items.isEmpty
        ? _mealListText(context, 'notRecorded')
        : '${calories?.round() ?? '—'} ${_mealListText(context, 'kcal')}';
    final name = Text(
      title,
      key: Key('daily-meal-title-$type'),
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
    final total = Text(
      value,
      key: Key('daily-meal-totals-$type'),
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );
    final openMeal = Semantics(
      key: Key('daily-meal-access-$type'),
      button: true,
      onTap: onOpen,
      label: '$title, $value',
      hint: _mealListText(context, 'logMore'),
      excludeSemantics: true,
      child: InkWell(
        key: Key('daily-meal-log-$type'),
        onTap: onOpen,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scaler = MediaQuery.textScalerOf(context);
                final rowKey = Key('daily-meal-header-$type');
                final stackedLabels = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    name,
                    if (items.isNotEmpty) ...[const SizedBox(height: 2), total],
                  ],
                );
                if (constraints.maxWidth < 116) {
                  return SizedBox(key: rowKey, child: stackedLabels);
                }
                const iconSize = 24.0;
                const iconGap = 12.0;
                final inlineWidth =
                    _compactMealTextWidth(context, title, name.style) +
                    10 +
                    _compactMealTextWidth(context, value, total.style);
                final stacked =
                    scaler.scale(1) > 1.3 ||
                    inlineWidth > constraints.maxWidth - iconSize - iconGap;
                return Row(
                  key: rowKey,
                  children: [
                    BilNavigationFeedback(
                      child: Icon(
                        BilSemanticIcons.spec(_mealSemanticIcon(type)).icon,
                        size: iconSize,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: iconGap),
                    Expanded(
                      child: items.isEmpty
                          ? name
                          : stacked
                          ? stackedLabels
                          : Row(
                              children: [
                                Expanded(child: name),
                                const SizedBox(width: 10),
                                total,
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    final recorded = meal;
    final preview = recorded == null || items.isEmpty
        ? null
        : _preview(context, recorded);
    final previous = previousMeal;
    final onReview = onReviewPrevious;
    final reviewPrevious = previous == null || onReview == null
        ? null
        : () => onReview(previous);
    final addLabel = context.strings.text('Add food');
    final action = onQuickAdd == null
        ? null
        : TextButton(
            key: Key('daily-meal-quick-add-$type'),
            onPressed: onQuickAdd,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              foregroundColor: scheme.primary,
              backgroundColor: scheme.primary.withValues(
                alpha: scheme.brightness == Brightness.dark ? .18 : .09,
              ),
              textStyle: theme.textTheme.labelLarge,
              tapTargetSize: MaterialTapTargetSize.padded,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(addLabel),
          );
    final menu = onQuickAdd == null
        ? null
        : bilPearlPopupMenuButton<VoidCallback>(
            key: Key('daily-meal-more-$type'),
            tooltip: '$title · ${_mealListText(context, 'moreActions')}',
            onSelected: (open) => open(),
            icon: const Icon(Icons.more_horiz_rounded),
            itemBuilder: (context) => [
              if (onQuickMacroAdd != null)
                PopupMenuItem(
                  key: Key('daily-meal-quick-macros-$type'),
                  value: () => onQuickMacroAdd!(title),
                  child: Text(context.strings.text('Quick Add')),
                ),
              PopupMenuItem(
                value: () {
                  context.push('/meal-planner');
                },
                child: Text(_mealListText(context, 'logFood')),
              ),
              PopupMenuItem(
                value: () {
                  context.push(
                    Uri(
                      path: calorieGoalOnly
                          ? '/settings/nutrition-meal-calorie-goals'
                          : '/settings/nutrition-goal-schedule',
                      queryParameters: {'meal': type},
                    ).toString(),
                  );
                },
                child: Text(_mealListText(context, 'mealGoal')),
              ),
            ],
          );
    final panel = Material(
      key: Key('daily-meal-surface-$type'),
      color: scheme.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final normalText = MediaQuery.textScalerOf(context).scale(1) < 1.35;
          const menuWidth = 48.0;
          const minMealWidth = 148.0;
          final availableForAction =
              constraints.maxWidth -
              (menu == null ? 0 : menuWidth) -
              minMealWidth -
              4;
          final addButtonWidth =
              _compactMealTextWidth(
                context,
                addLabel,
                theme.textTheme.labelLarge,
              ) +
              24;
          final inlineAction =
              action != null &&
              normalText &&
              addButtonWidth <= availableForAction;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: openMeal),
                  if (inlineAction)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: availableForAction),
                      child: action,
                    ),
                  if (menu != null) SizedBox(width: menuWidth, child: menu),
                ],
              ),
              if (preview != null)
                Padding(
                  key: Key('daily-meal-preview-$type'),
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 10),
                  child: preview,
                ),
              if (action != null && !inlineAction)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12, bottom: 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: action,
                  ),
                ),
              if (previous != null && reviewPrevious != null)
                InkWell(
                  key: Key('daily-meal-review-previous-$type'),
                  onTap: reviewPrevious,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      6,
                      16,
                      10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.history_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.strings.text('Copy previous meal'),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                              _preview(context, previous, showDate: true),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
    if (reviewPrevious == null) return panel;
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        final directionalVelocity =
            Directionality.of(context) == TextDirection.rtl
            ? -velocity
            : velocity;
        if (directionalVelocity >= 160) reviewPrevious();
      },
      child: panel,
    );
  }

  Widget _preview(
    BuildContext context,
    MealWithItems recorded, {
    bool showDate = false,
  }) {
    final items = recorded.items;
    final first = items.reduce(
      (earliest, item) =>
          item.createdAt.isBefore(earliest.createdAt) ? item : earliest,
    );
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final style = Theme.of(context).textTheme.bodySmall;
    final food = recorded.foodsById[first.foodId];
    final isQuickAdd = food?.source == 'quick_add';
    final details = [
      if (!isQuickAdd)
        _diaryServingText(first.quantity, first.servingUnitSnapshot, locale),
      if (items.length > 1)
        '+${NumberFormat.decimalPattern(locale).format(items.length - 1)}',
      if (showDate)
        MaterialLocalizations.of(context).formatShortDate(recorded.meal.date),
    ].where((part) => part.isNotEmpty).map((part) => '\u2068$part\u2069');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isQuickAdd
              ? context.strings.text('Quick Add')
              : _diaryFoodName(
                  context,
                  MealFoodEvidence.read(first, ownerKey: recorded.ownerKey),
                  food,
                ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
        if (details.isNotEmpty) Text(details.join(' · '), style: style),
      ],
    );
  }
}

double _compactMealTextWidth(
  BuildContext context,
  String text,
  TextStyle? style,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.localeOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
