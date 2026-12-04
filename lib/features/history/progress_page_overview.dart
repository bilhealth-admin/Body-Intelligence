part of 'progress_page.dart';

extension _ProgressOverview on _ProgressPageState {
  Widget _overview(
    _ProgressCopy copy,
    DateTime now,
    AsyncValue<List<DailyLog>> logs,
    ConnectedHealthSnapshot? connectedHealth,
    AsyncValue<List<WeightEntry>> weights,
    AsyncValue<MeasurementSystem> system,
  ) {
    final start = progressRangeCutoff(ProgressRange.week, now)!;
    final locale = Localizations.localeOf(context).toLanguageTag();
    String localized(String label) =>
        RuntimeCopy.resolve(label, locale) ?? label;

    final canReadMacroTrends = verifiedSubscriptionAllowsFeature(
      ref.watch(verifiedSubscriptionAccessProvider).asData?.value,
      PremiumGateFeature.nutritionAnalytics,
    );
    final meals = ref.watch(allMealsProvider);
    final nutritionReady = !meals.isLoading && meals.asData != null;
    final week = nutritionReady
        ? _progressNutritionWeek(meals.requireValue, start, now)
        : null;
    final caloriesRoute = canReadMacroTrends
        ? '/analytics/nutrition'
        : '/analytics';

    return BilCalmVisualScope(
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return Scaffold(
          backgroundColor: colors.surfaceContainerLowest,
          appBar: AppBar(centerTitle: true, title: Text(copy.progress)),
          body: ListView(
            key: const Key('progress-overview'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Semantics(
                header: true,
                child: Text(
                  localized('Overview'),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _progressDateRange(context, start, now),
                key: const Key('progress-overview-window'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: MediaQuery.highContrastOf(context)
                      ? colors.onSurface
                      : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              if (week != null)
                _ProgressNutritionCard(
                  key: const Key('progress-overview-Calories'),
                  title: localized('Calories'),
                  route: caloriesRoute,
                  copy: copy,
                  days: week,
                  nutrients: const [TrackedNutrient.calories],
                )
              else
                Text(
                  meals.isLoading ? localized('Loading...') : copy.unavailable,
                ),
              const SizedBox(height: BilCalmTokens.rowGap),
              _ProgressOverviewMetric(
                key: const Key('progress-overview-weight'),
                copy: copy,
                metric: ProgressMetric.weight,
                unit: system.hasValue
                    ? UnitConverter.weightUnit(system.requireValue)
                    : '',
                readings: system.when(
                  data: (value) => weights.whenData(
                    (rows) => _progressWeightPoints(rows, value),
                  ),
                  loading: () => const AsyncLoading<List<_Point>>(),
                  error: AsyncError<List<_Point>>.new,
                ),
                start: start,
                now: now,
              ),
              const SizedBox(height: BilCalmTokens.rowGap),
              if (week != null && canReadMacroTrends) ...[
                _ProgressNutritionCard(
                  key: const Key('progress-overview-Macros'),
                  title: localized('Macros'),
                  route: '/analytics/nutrition?tab=macros',
                  copy: copy,
                  days: week,
                  nutrients: const [
                    TrackedNutrient.carbohydrates,
                    TrackedNutrient.fat,
                    TrackedNutrient.protein,
                  ],
                ),
                const SizedBox(height: BilCalmTokens.rowGap),
              ],
              _ProgressOverviewMetric(
                key: const Key('progress-overview-steps'),
                copy: copy,
                metric: ProgressMetric.steps,
                unit: copy.stepsUnit,
                readings: logs.whenData(
                  (rows) => _progressStepPoints(rows, connectedHealth),
                ),
                start: start,
                now: now,
              ),
              const SizedBox(height: BilCalmTokens.sectionGap),
              Center(
                child: TextButton(
                  key: const Key('progress-overview-goals'),
                  onPressed: () => context.push('/goals'),
                  child: Text(localized('Goals')),
                ),
              ),
              const SizedBox(height: 8),
              BilPearlMaterialCard(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final link in [
                      (
                        'Calories',
                        caloriesRoute,
                        Icons.local_fire_department_outlined,
                      ),
                      (
                        'Nutrients',
                        '/analytics/nutrition?tab=nutrients',
                        Icons.restaurant_outlined,
                      ),
                      (
                        'Macros',
                        '/analytics/nutrition?tab=macros',
                        Icons.pie_chart_outline_rounded,
                      ),
                      (
                        'Weekly report',
                        '/weekly-report',
                        Icons.calendar_view_week_outlined,
                      ),
                    ])
                      if (!(nutritionReady &&
                          (link.$1 == 'Calories' ||
                              (link.$1 == 'Macros' && canReadMacroTrends))))
                        ListTile(
                          key: ValueKey('progress-overview-${link.$1}'),
                          leading: Icon(link.$3),
                          title: Text(localized(link.$1)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(link.$2),
                        ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ProgressOverviewMetric extends StatelessWidget {
  const _ProgressOverviewMetric({
    required this.copy,
    required this.metric,
    required this.unit,
    required this.readings,
    required this.start,
    required this.now,
    super.key,
  });

  final _ProgressCopy copy;
  final ProgressMetric metric;
  final String unit;
  final AsyncValue<List<_Point>> readings;
  final DateTime start;
  final DateTime now;

  Widget _weightSummary(
    BuildContext context,
    List<_Point> points,
    ProgressSeriesStats stats,
  ) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final number = NumberFormat.decimalPatternDigits(
      locale: locale,
      decimalDigits: 1,
    );
    final dates = MaterialLocalizations.of(context);
    final style = Theme.of(context).textTheme.bodyMedium;
    Widget measurement(String label, _Point point, String key) {
      final text = '$label · ${number.format(point.value)} $unit';
      return Semantics(
        label: '$text · ${dates.formatMediumDate(point.date)}',
        excludeSemantics: true,
        child: Text(text, key: ValueKey(key), style: style),
      );
    }

    if (_progressRecordedDays(points) < 2) {
      return measurement(copy.latest, points.last, 'progress-weight-latest');
    }

    // Round in the displayed unit so a tiny decrease never reads as -0.0.
    final change = (stats.change * 10).round() / 10;
    final sign = change > 0 ? '+' : '';
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        measurement(copy.start, points.first, 'progress-weight-start'),
        measurement(copy.latest, points.last, 'progress-weight-latest'),
        Text(
          '${copy.change} · $sign${number.format(change)} $unit',
          key: const Key('progress-weight-change'),
          style: style,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = copy.metricLabel(metric);
    final theme = Theme.of(context);
    return BilPearlMaterialCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/history', extra: metric.name),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              const SizedBox(height: 4),
              readings.when(
                loading: () => Text(
                  RuntimeCopy.resolve(
                        'Loading...',
                        Localizations.localeOf(context).toLanguageTag(),
                      ) ??
                      'Loading...',
                ),
                error: (_, _) => Text(copy.unavailable),
                data: (rows) {
                  final isSteps = metric == ProgressMetric.steps;
                  final points =
                      rows
                          .where(
                            (point) =>
                                (isSteps || point.value > 0) &&
                                progressDateInRange(
                                  point.date,
                                  ProgressRange.week,
                                  now,
                                ),
                          )
                          .toList()
                        ..sort((a, b) => a.date.compareTo(b.date));
                  final latest = points.lastOrNull;
                  final coverage = _progressCoverage(
                    context,
                    copy,
                    points,
                    start,
                    now,
                  );
                  if (latest == null) return Text(coverage);
                  final stats = ProgressSeriesStats.fromChronologicalValues(
                    points.map((point) => point.value).toList(growable: false),
                  )!;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isSteps)
                        Text(
                          '${copy.average} · ${stats.average.toStringAsFixed(0)} $unit',
                          style: theme.textTheme.bodyMedium,
                        )
                      else
                        _weightSummary(context, points, stats),
                      Text(coverage, style: theme.textTheme.bodySmall),
                      const SizedBox(height: 5),
                      ExcludeSemantics(
                        child: SizedBox(
                          height: 44,
                          child: CustomPaint(
                            painter: _ProgressPainter(
                              points,
                              start: start,
                              end: now,
                              lineColor: theme.colorScheme.primary,
                              gridColor: theme.colorScheme.outlineVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
