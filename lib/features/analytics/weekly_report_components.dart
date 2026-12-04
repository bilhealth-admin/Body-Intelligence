part of 'weekly_report_page.dart';

class _WeeklyEvidenceDeck extends ConsumerWidget {
  const _WeeklyEvidenceDeck({required this.report});
  final WeeklyReportSnapshot report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String value(double? number, String unit, {int decimals = 1}) =>
        number == null ? '—' : '${number.toStringAsFixed(decimals)} $unit';
    final units =
        ref.watch(measurementSystemProvider).asData?.value ??
        MeasurementSystem.metric;
    final weight = report.latestWeightKg;
    final activityLabel = _weeklySurfaceText(context, 'Active energy');
    final activityValue = report.totalVerifiedActiveEnergyKcal != null
        ? value(report.totalVerifiedActiveEnergyKcal, 'kcal', decimals: 0)
        : report.totalEstimatedBurnedCaloriesKcal == null
        ? '—'
        : '≈ ${report.totalEstimatedBurnedCaloriesKcal!.toStringAsFixed(0)} kcal';
    final entries = <(String, String, IconData)>[
      (
        context.strings.text('Water'),
        report.totalWaterMl <= 0
            ? '—'
            : '${(report.totalWaterMl / 1000).toStringAsFixed(1)} L',
        Icons.water_drop_outlined,
      ),
      (
        context.strings.text('Weight'),
        value(
          weight == null ? null : UnitConverter.weightFromKg(weight, units),
          UnitConverter.weightUnit(units),
        ),
        Icons.monitor_weight_outlined,
      ),
      (
        _weeklySurfaceText(context, 'Sleep'),
        value(report.averageSleepHours, 'h'),
        Icons.bedtime_outlined,
      ),
      (
        _weeklySurfaceText(context, 'Fasting'),
        '${report.fastingSessions}',
        Icons.timelapse_outlined,
      ),
      (
        _weeklySurfaceText(context, 'Body context'),
        '${report.bodyContextDays} ${_t(context, 'days')}',
        Icons.psychology_alt_outlined,
      ),
      (
        activityLabel,
        activityValue,
        report.totalVerifiedActiveEnergyKcal == null
            ? Icons.local_fire_department_outlined
            : Icons.verified_outlined,
      ),
    ];
    return LayoutBuilder(
      key: const Key('weekly-evidence-deck'),
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth < 330 ||
                MediaQuery.textScalerOf(context).scale(14) >= 21
            ? 1
            : 2;
        return _WeeklySurface(
          child: Table(
            border: TableBorder(
              horizontalInside: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            children: [
              for (var index = 0; index < entries.length; index += columns)
                TableRow(
                  children: [
                    for (var offset = 0; offset < columns; offset++)
                      if (index + offset < entries.length)
                        _WeeklyEvidenceTile(
                          key: Key('weekly-evidence-${index + offset}'),
                          label: entries[index + offset].$1,
                          value: entries[index + offset].$2,
                          icon: entries[index + offset].$3,
                        )
                      else
                        const SizedBox.shrink(),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

class _WeeklyEvidenceTile extends StatelessWidget {
  const _WeeklyEvidenceTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(0, 9, 10, 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeklySurface extends StatelessWidget {
  const _WeeklySurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _WeeklySectionHeading extends StatelessWidget {
  const _WeeklySectionHeading({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 20, color: theme.colorScheme.primary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: _WeeklySurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WeeklySectionHeading(title: title, icon: icon),
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ],
      ),
    ),
  );
}

class _Value extends StatelessWidget {
  const _Value(this.label, this.value, {super.key});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelText = Text(
      label,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final valueStyle = theme.textTheme.bodyLarge?.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 230 ||
                MediaQuery.textScalerOf(context).scale(14) >= 21) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labelText,
                  const SizedBox(height: 2),
                  Text(value, style: valueStyle),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: labelText),
                const SizedBox(width: 12),
                Flexible(
                  flex: 2,
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: valueStyle,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ResponsiveAction extends StatelessWidget {
  const _ResponsiveAction({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
    this.filled = false,
  });

  final VoidCallback onPressed;
  final IconData icon;
  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      backgroundColor: filled
          ? WidgetStatePropertyAll(scheme.primaryContainer)
          : null,
      foregroundColor: WidgetStatePropertyAll(
        filled ? scheme.onPrimaryContainer : scheme.primary,
      ),
    );
    final content = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        BilNavigationFeedback(child: Icon(icon, size: 20)),
        const SizedBox(width: 8),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
    return SizedBox(
      width: double.infinity,
      child: filled
          ? FilledButton.tonal(
              onPressed: onPressed,
              style: style,
              child: content,
            )
          : TextButton(onPressed: onPressed, style: style, child: content),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.days, required this.barsColor});

  final List<WeeklyReportDay> days;
  final Color barsColor;
  @override
  Widget build(BuildContext context) {
    final hasFood = days.any((day) => day.hasNutrition);
    final maxLogged = days.fold<double>(
      0,
      (maximum, day) => (day.recordedCalories ?? 0) > maximum
          ? day.recordedCalories!
          : maximum,
    );
    final maxGoal = days.fold<double>(
      0,
      (maximum, day) =>
          (day.calorieGoal ?? 0) > maximum ? day.calorieGoal! : maximum,
    );
    final rawMaximum = maxLogged > maxGoal ? maxLogged : maxGoal;
    final chartMaximum = rawMaximum <= 0
        ? 1000.0
        : ((rawMaximum / 500).ceil() * 500).toDouble();
    final axisValues = <double>[
      chartMaximum,
      chartMaximum * 2 / 3,
      chartMaximum / 3,
      0,
    ];
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final showPlot = hasFood || maxGoal > 0;
    final axisHeight = scaler.scale(11) * 1.4;
    final axisWidth = showPlot
        ? (axisHeight * 2.6).clamp(40.0, 76.0).toDouble()
        : 0.0;
    final dayHeight = (scaler.scale(12) * 1.4).clamp(18.0, 38.0).toDouble();
    return Semantics(
      label: !hasFood
          ? _weeklySurfaceText(context, 'No foods logged')
          : _weeklySurfaceText(context, 'Weekly calories chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasFood)
            _WeeklyChartEmptyState(
              message: _weeklySurfaceText(context, 'No foods logged'),
            ),
          SizedBox(
            height: showPlot ? 150 + dayHeight : 48,
            child: Stack(
              children: [
                if (showPlot) ...[
                  ExcludeSemantics(
                    child: Column(
                      children: [
                        for (final axis in axisValues)
                          Expanded(
                            child: Row(
                              children: [
                                SizedBox(
                                  width: axisWidth,
                                  height: axisHeight,
                                  child: FittedBox(
                                    alignment: AlignmentDirectional.centerStart,
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      localizations.formatDecimal(axis.round()),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            fontSize: 11,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Divider(
                                    height: 1,
                                    color: theme.colorScheme.outlineVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        SizedBox(height: dayHeight),
                      ],
                    ),
                  ),
                  PositionedDirectional(
                    start: axisWidth,
                    end: 0,
                    top: 18.75,
                    bottom: dayHeight + 18.75,
                    child: Stack(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final day in days)
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child:
                                      day.recordedCalories == 0 ||
                                          !day.hasNutrition
                                      ? Container(
                                          width: 12,
                                          height: 2,
                                          color: day.hasNutrition
                                              ? barsColor
                                              : theme
                                                    .colorScheme
                                                    .outlineVariant,
                                        )
                                      : FractionallySizedBox(
                                          heightFactor:
                                              ((day.recordedCalories ?? 0) /
                                                      chartMaximum)
                                                  .clamp(0.0, 1.0),
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: barsColor,
                                              borderRadius:
                                                  const BorderRadius.vertical(
                                                    top: Radius.circular(4),
                                                  ),
                                            ),
                                            child: const SizedBox(width: 16),
                                          ),
                                        ),
                                ),
                              ),
                          ],
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              key: const Key('weekly-calorie-goal-line'),
                              painter: _WeeklyGoalLinePainter(
                                goals: [
                                  for (final day
                                      in (Directionality.of(context) ==
                                              TextDirection.rtl
                                          ? days.reversed
                                          : days))
                                    day.calorieGoal,
                                ],
                                maximum: chartMaximum,
                                color: _weeklyCalorieGoalColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                PositionedDirectional(
                  start: axisWidth,
                  end: 0,
                  top: 0,
                  bottom: 0,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final day in days)
                        Expanded(
                          child: Semantics(
                            button: true,
                            label:
                                '${localizations.formatFullDate(DateTime.parse(day.dayKey))}, ${_reportDayCalories(context, day)}',
                            child: InkWell(
                              key: ValueKey('weekly-calorie-day-${day.dayKey}'),
                              onTap: () => _showReportDay(context, day.dayKey),
                              child: ExcludeSemantics(
                                child: Align(
                                  alignment: showPlot
                                      ? Alignment.bottomCenter
                                      : Alignment.center,
                                  child: SizedBox(
                                    height: dayHeight,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _weeklyDayLabel(context, day.dayKey),
                                        style: theme.textTheme.labelMedium,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeeklyChartEmptyState extends StatelessWidget {
  const _WeeklyChartEmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        message,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontSize: 14,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

String _reportDayCalories(BuildContext context, WeeklyReportDay day) {
  if (!day.hasNutrition) return _weeklySurfaceText(context, 'No foods logged');
  final total = day.recordedCalories;
  if (total == null) {
    return _weeklySurfaceText(context, 'Incomplete calorie records');
  }
  return '${total.round()} kcal';
}

void _showReportDay(BuildContext context, String dayKey) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final report = ref.watch(weeklyReportProvider);
        final day = report.asData?.value.days
            .where((entry) => entry.dayKey == dayKey)
            .firstOrNull;
        if (day == null) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: report.isLoading
                  ? const BilFeatureWelcomeStatus()
                  : Text(_t(context, 'read_error')),
            ),
          );
        }
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  MaterialLocalizations.of(
                    context,
                  ).formatFullDate(DateTime.parse(day.dayKey)),
                  key: const Key('weekly-selected-day'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                _Value(
                  _t(context, 'logged_calories'),
                  _reportDayCalories(context, day),
                ),
                if (day.hasNutrition)
                  Text(
                    _weeklySurfaceText(
                          context,
                          'Saved food entries with calories: {known} of {all}.',
                        )
                        .replaceAll('{known}', '${day.foodsWithCalories}')
                        .replaceAll('{all}', '${day.foodCount}'),
                  ),
                for (final entry in day.foodEntries)
                  if (entry.foodName != null || entry.calorieSource != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        entry.calorieSource == 'Quick Add'
                            ? context.strings.text('Quick Add')
                            : entry.foodName ??
                                  _weeklySurfaceText(context, 'Food diary'),
                      ),
                      subtitle:
                          entry.calorieSource == null ||
                              entry.calorieSource == 'Quick Add'
                          ? null
                          : Text(
                              _weeklySurfaceCopy.containsKey(
                                    entry.calorieSource,
                                  )
                                  ? _weeklySurfaceText(
                                      context,
                                      entry.calorieSource!,
                                    )
                                  : entry.calorieSource!,
                            ),
                      trailing: Text(
                        entry.calories == null
                            ? '—'
                            : '${entry.calories!.round()} kcal',
                      ),
                    ),
                if (day.calorieGoal != null)
                  _Value(
                    _t(context, 'legend_goal'),
                    '${day.calorieGoal!.round()} kcal',
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    MaterialLocalizations.of(context).closeButtonLabel,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _WeeklyGoalLinePainter extends CustomPainter {
  const _WeeklyGoalLinePainter({
    required this.goals,
    required this.maximum,
    required this.color,
  });

  final List<double?> goals;
  final double maximum;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (maximum <= 0 || goals.isEmpty || goals.every((goal) => goal == null)) {
      return;
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final path = Path();
    var drawing = false;
    for (var index = 0; index < goals.length; index++) {
      final goal = goals[index];
      if (goal == null) {
        drawing = false;
        continue;
      }
      final x = size.width * (index + .5) / goals.length;
      final y = size.height * (1 - (goal / maximum).clamp(0.0, 1.0));
      if (drawing) {
        path.lineTo(x, y);
      } else {
        path.moveTo(x, y);
        drawing = true;
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WeeklyGoalLinePainter oldDelegate) =>
      maximum != oldDelegate.maximum ||
      color != oldDelegate.color ||
      !_sameGoals(oldDelegate.goals, goals);

  static bool _sameGoals(List<double?> a, List<double?> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.items});
  final List<(String, Color)> items;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 8,
    children: [
      for (final item in items)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: item.$2,
                borderRadius: BorderRadius.circular(2),
              ),
              child: const SizedBox.square(dimension: 8),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                item.$1,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
    ],
  );
}
