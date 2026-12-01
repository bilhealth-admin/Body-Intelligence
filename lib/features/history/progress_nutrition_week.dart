part of 'progress_page.dart';

const _nutritionOverviewNutrients = [
  TrackedNutrient.calories,
  TrackedNutrient.carbohydrates,
  TrackedNutrient.fat,
  TrackedNutrient.protein,
];

typedef _NutritionDay = ({
  DateTime date,
  Map<TrackedNutrient, double> completeTotals,
});

List<_NutritionDay> _progressNutritionWeek(
  List<MealWithItems> meals,
  DateTime start,
  DateTime end,
) {
  final span = progressCalendarDayDistance(start, end);
  final days = [
    for (var offset = 0; offset <= span; offset++)
      DateTime(start.year, start.month, start.day + offset),
  ];
  final evidenceByDay = {
    for (final date in days) dayKeyFor(date): <MealFoodEvidence>[],
  };
  for (final meal in meals) {
    final day = evidenceByDay[meal.meal.dayKey];
    if (day == null) continue;
    day.addAll(
      meal.items.map(
        (item) => MealFoodEvidence.read(item, ownerKey: meal.ownerKey),
      ),
    );
  }
  return [
    for (final date in days)
      _nutritionOverviewDay(date, evidenceByDay[dayKeyFor(date)]!),
  ];
}

_NutritionDay _nutritionOverviewDay(
  DateTime date,
  List<MealFoodEvidence> items,
) {
  final totals = <TrackedNutrient, double>{};
  if (items.isNotEmpty) {
    for (final nutrient in _nutritionOverviewNutrients) {
      final values = items.map((item) => item.value(nutrient)).toList();
      // A partly known day would look like too little was eaten. A known zero
      // stays a record, and a partial or absent day leaves the graph empty.
      if (!values.contains(null)) {
        totals[nutrient] = values.fold(0.0, (sum, value) => sum + value!);
      }
    }
  }
  return (date: date, completeTotals: totals);
}

class _ProgressNutritionCard extends StatelessWidget {
  const _ProgressNutritionCard({
    required this.title,
    required this.route,
    required this.copy,
    required this.days,
    required this.nutrients,
    super.key,
  });

  final String title;
  final String route;
  final _ProgressCopy copy;
  final List<_NutritionDay> days;
  final List<TrackedNutrient> nutrients;

  @override
  Widget build(BuildContext context) => BilPearlMaterialCard(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => context.push(route),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final nutrient in nutrients)
                  _ProgressNutritionBars(
                    nutrient: nutrient,
                    days: days,
                    copy: copy,
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ProgressNutritionBars extends StatelessWidget {
  const _ProgressNutritionBars({
    required this.nutrient,
    required this.days,
    required this.copy,
  });

  final TrackedNutrient nutrient;
  final List<_NutritionDay> days;
  final _ProgressCopy copy;

  @override
  Widget build(BuildContext context) {
    final (name, unit, color) = switch (nutrient) {
      TrackedNutrient.calories => ('Calories', 'kcal', AppColors.calories),
      TrackedNutrient.carbohydrates => ('Carbohydrates', 'g', AppColors.carbs),
      TrackedNutrient.protein => ('Protein', 'g', AppColors.protein),
      TrackedNutrient.fat => ('Fat', 'g', AppColors.fats),
      _ => throw ArgumentError.value(nutrient),
    };
    final locale = Localizations.localeOf(context).toLanguageTag();
    String localize(String label) =>
        RuntimeCopy.resolve(label, locale) ?? label;
    final number = NumberFormat.decimalPatternDigits(
      locale: locale,
      decimalDigits: unit == 'kcal' ? 0 : 1,
    );
    String amount(double value) => '${number.format(value)} ${localize(unit)}';

    final theme = Theme.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final dates = MaterialLocalizations.of(context);
    final series = [for (final day in days) day.completeTotals[nutrient]];
    final recorded = series.nonNulls.toList(growable: false);
    final average = recorded.isEmpty
        ? null
        : recorded.reduce((a, b) => a + b) / recorded.length;
    final maxValue = recorded.fold<double>(0, math.max);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (nutrient != TrackedNutrient.calories)
            Text(localize(name), style: theme.textTheme.titleSmall),
          Text(
            average == null
                ? copy.t('noRecords')
                : '${copy.average} · ${amount(average)}',
            key: ValueKey('progress-nutrition-average-${nutrient.name}'),
            style: nutrient == TrackedNutrient.calories && average != null
                ? theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  )
                : theme.textTheme.bodyMedium,
          ),
          Text(
            '${copy.t('records')} · '
            '${dates.formatDecimal(recorded.length)} / ${dates.formatDecimal(days.length)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: highContrast
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: Semantics(
                    label:
                        '${dates.formatFullDate(days[i].date)} · '
                        '${series[i] == null ? copy.t('noRecords') : amount(series[i]!)}',
                    child: ExcludeSemantics(
                      child: Column(
                        children: [
                          SizedBox(
                            width: 12,
                            height: 40,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    border: highContrast
                                        ? Border.all(
                                            color: theme.colorScheme.onSurface,
                                          )
                                        : null,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                                if (series[i] case final double value)
                                  FractionallySizedBox(
                                    alignment: Alignment.bottomCenter,
                                    heightFactor: maxValue == 0
                                        ? 0.10
                                        : math.max(0.10, value / maxValue),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: color,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            dates.narrowWeekdays[days[i].date.weekday % 7],
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
