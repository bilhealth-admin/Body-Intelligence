part of 'weekly_report_page.dart';

class _MacroDistribution extends StatefulWidget {
  const _MacroDistribution({required this.report});

  final WeeklyReportSnapshot report;

  @override
  State<_MacroDistribution> createState() => _MacroDistributionState();
}

class _MacroDistributionState extends State<_MacroDistribution> {
  String? selectedDayKey;

  @override
  Widget build(BuildContext context) {
    final days = widget.report.days;
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final selected = days
        .where((day) => day.dayKey == selectedDayKey)
        .firstOrNull;
    final color = theme.colorScheme.outlineVariant;
    final scaler = MediaQuery.textScalerOf(context);
    final hasLoggedMix = days.any((day) => day.loggedMacroMix != null);
    final hasGoal = days.any((day) => day.macroGoal != null);
    final showPlot = hasLoggedMix || hasGoal;
    final rowHeight = (scaler.scale(11) * 1.4).clamp(24.0, 34.0).toDouble();
    final plotHeight = rowHeight * 4;
    final axisWidth = (scaler.scale(11) * 2.8).clamp(40.0, 65.0).toDouble();
    final dayHeight = (scaler.scale(12) * 1.35 + 8)
        .clamp(25.0, 44.0)
        .toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          key: const Key('weekly-macro-chart'),
          height: showPlot ? plotHeight + rowHeight / 2 + dayHeight : 48,
          child: Stack(
            children: [
              if (showPlot)
                ExcludeSemantics(
                  child: Column(
                    children: [
                      for (var quarter = 4; quarter >= 0; quarter--)
                        SizedBox(
                          height: rowHeight,
                          child: Row(
                            children: [
                              SizedBox(
                                width: axisWidth,
                                child: FittedBox(
                                  alignment: AlignmentDirectional.centerStart,
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${localizations.formatDecimal(quarter * 25)}%',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 11,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(child: Divider(height: 1, color: color)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              PositionedDirectional(
                start: showPlot ? axisWidth : 0,
                end: 0,
                top: showPlot ? rowHeight / 2 : 0,
                bottom: 0,
                child: Row(
                  children: [
                    for (final day in days)
                      Expanded(
                        child: _dayButton(
                          context,
                          day,
                          plotHeight: showPlot ? plotHeight : 0,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (showPlot) ...[
          const SizedBox(height: 8),
          _ChartLegend(
            items: [
              (
                _t(context, 'protein'),
                _color(context, BilProgressTone.protein),
              ),
              (_t(context, 'carbs'), _color(context, BilProgressTone.carbs)),
              (_t(context, 'fat'), _color(context, BilProgressTone.fat)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              if (hasGoal) _legend(context, 'legend_goal', outlined: true),
              if (hasLoggedMix)
                _legend(context, 'legend_logged', outlined: false),
            ],
          ),
        ],
        if (selected != null) ...[
          Divider(height: 20, color: color),
          Column(
            key: const Key('weekly-macro-tooltip'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localizations.formatFullDate(DateTime.parse(selected.dayKey)),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(_loggedLabel(context, selected)),
              Text(_goalLabel(context, selected)),
            ],
          ),
        ] else if (!hasLoggedMix)
          _WeeklyChartEmptyState(
            message: _t(
              context,
              days.any((day) => day.hasNutrition)
                  ? 'macro_mix_unavailable'
                  : 'no_macro_data',
            ),
          ),
      ],
    );
  }

  Widget _dayButton(
    BuildContext context,
    WeeklyReportDay day, {
    required double plotHeight,
  }) {
    final date = DateTime.parse(day.dayKey);
    final l10n = MaterialLocalizations.of(context);
    final color = Theme.of(context).colorScheme.primary;
    final selected = selectedDayKey == day.dayKey;
    return Semantics(
      selected: selected,
      label:
          '${l10n.formatFullDate(date)}. '
          '${_loggedLabel(context, day)}. ${_goalLabel(context, day)}',
      child: InkWell(
        key: ValueKey('weekly-macro-day-${day.dayKey}'),
        onTap: () => setState(() => selectedDayKey = day.dayKey),
        borderRadius: BorderRadius.circular(8),
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: .10) : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                if (plotHeight > 0) ...[
                  SizedBox(
                    height: plotHeight,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: _bar(context, day.macroGoal, outlined: true),
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: _bar(
                            context,
                            day.loggedMacroMix,
                            outlined: false,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        l10n.narrowWeekdays[date.weekday % 7],
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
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

  Widget _bar(
    BuildContext context,
    WeeklyMacroMix? mix, {
    required bool outlined,
  }) {
    return SizedBox(
      width: 8,
      child: mix == null
          ? Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                height: 2,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            )
          : Column(
              children: [
                for (final segment in [
                  ((mix.protein * 1000).round(), BilProgressTone.protein),
                  ((mix.carbs * 1000).round(), BilProgressTone.carbs),
                  ((mix.fat * 1000).round(), BilProgressTone.fat),
                ])
                  if (segment.$1 > 0)
                    Expanded(
                      flex: segment.$1,
                      child: DecoratedBox(
                        decoration: _fill(
                          _color(context, segment.$2),
                          outlined: outlined,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
              ],
            ),
    );
  }

  Widget _legend(BuildContext context, String key, {required bool outlined}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 12,
          decoration: _fill(
            Theme.of(context).colorScheme.onSurfaceVariant,
            outlined: outlined,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            _t(context, key),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  BoxDecoration _fill(Color color, {required bool outlined}) => BoxDecoration(
    color: outlined ? color.withValues(alpha: .12) : color,
    border: outlined ? Border.all(color: color) : null,
    borderRadius: BorderRadius.circular(2),
  );

  Color _color(BuildContext context, BilProgressTone tone) {
    final theme = Theme.of(context);
    return tone == BilProgressTone.fat
        ? theme.colorScheme.primary
        : BilProgressPalette.color(tone, theme.brightness);
  }

  String _loggedLabel(BuildContext context, WeeklyReportDay day) {
    final mix = day.loggedMacroMix;
    if (mix == null) {
      return _t(
        context,
        day.hasNutrition ? 'macro_mix_unavailable' : 'no_macro_data',
      );
    }
    return _mixLabel(context, 'legend_logged', mix);
  }

  String _goalLabel(BuildContext context, WeeklyReportDay day) {
    final mix = day.macroGoal;
    return mix == null
        ? _t(context, 'macro_goal_unavailable')
        : _mixLabel(context, 'legend_goal', mix);
  }

  String _mixLabel(BuildContext context, String key, WeeklyMacroMix mix) {
    final l10n = MaterialLocalizations.of(context);
    final ratios =
        [('protein', mix.protein), ('carbs', mix.carbs), ('fat', mix.fat)]
            .map((entry) {
              final percent = l10n.formatDecimal((entry.$2 * 100).round());
              return '${_t(context, entry.$1)} $percent%';
            })
            .join(' · ');
    return '${_t(context, key)} · $ratios';
  }
}

class _ActivityChart extends StatefulWidget {
  const _ActivityChart({super.key, required this.days});
  final List<WeeklyReportDay> days;

  @override
  State<_ActivityChart> createState() => _ActivityChartState();
}

class _ActivityChartState extends State<_ActivityChart> {
  String? selectedDayKey;

  String _stepsLabel(BuildContext context, WeeklyReportDay day) {
    final steps = day.steps;
    if (steps == null) return _weeklySurfaceText(context, 'No steps logged');
    return '${_t(context, 'steps')}: ${MaterialLocalizations.of(context).formatDecimal(steps)}';
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final maximum = days.fold<int>(0, (largest, day) {
      final steps = day.steps ?? 0;
      return steps > largest ? steps : largest;
    });
    final axisMaximum = maximum == 0
        ? 10000
        : ((maximum + 9999) ~/ 10000) * 10000;
    final hasReadings = days.any((day) => day.steps != null);
    final selected = days
        .where((day) => day.dayKey == selectedDayKey)
        .firstOrNull;
    final axisHeight = (scaler.scale(11) * 1.4).clamp(16.0, 32.0).toDouble();
    final chartStart = hasReadings
        ? (axisHeight * 2.5).clamp(44.0, 72.0).toDouble()
        : 0.0;

    return Semantics(
      label: _weeklySurfaceText(context, 'Seven day exercise and steps chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasReadings)
            _WeeklyChartEmptyState(
              message: _weeklySurfaceText(context, 'No steps logged'),
            ),
          SizedBox(
            height: hasReadings ? 152 : 48,
            child: Stack(
              children: [
                if (hasReadings)
                  ExcludeSemantics(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Stack(
                        children: [
                          for (var index = 0; index <= 4; index++)
                            PositionedDirectional(
                              start: 0,
                              end: 0,
                              top:
                                  index *
                                  (constraints.maxHeight - axisHeight) /
                                  4,
                              height: axisHeight,
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: chartStart,
                                    child: Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                        end: 6,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        child: Text(
                                          localizations.formatDecimal(
                                            axisMaximum * (4 - index) ~/ 4,
                                          ),
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                fontSize: 11,
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Divider(
                                      height: 1,
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                PositionedDirectional(
                  start: chartStart,
                  end: 0,
                  top: hasReadings ? axisHeight / 2 : 0,
                  bottom: hasReadings ? axisHeight / 2 : 0,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final day in days)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: selectedDayKey == day.dayKey,
                            label:
                                '${localizations.formatFullDate(DateTime.parse(day.dayKey))}, ${_stepsLabel(context, day)}',
                            child: InkWell(
                              key: ValueKey('weekly-steps-day-${day.dayKey}'),
                              onTap: () =>
                                  setState(() => selectedDayKey = day.dayKey),
                              child: !hasReadings
                                  ? ExcludeSemantics(
                                      child: Center(
                                        child: Text(
                                          _weeklyDayLabel(context, day.dayKey),
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color:
                                                    selectedDayKey == day.dayKey
                                                    ? colors.primary
                                                    : colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    )
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      child: Align(
                                        alignment: Alignment.bottomCenter,
                                        child: switch (day.steps) {
                                          null => const SizedBox.shrink(),
                                          0 => Container(
                                            key: ValueKey(
                                              'weekly-steps-zero-${day.dayKey}',
                                            ),
                                            height: 4,
                                            decoration: BoxDecoration(
                                              color: colors.primary,
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                          final steps? => FractionallySizedBox(
                                            heightFactor: (steps / axisMaximum)
                                                .clamp(0.0, 1.0),
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color:
                                                    selectedDayKey == day.dayKey
                                                    ? colors.primary
                                                    : colors.primary.withValues(
                                                        alpha: .75,
                                                      ),
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      top: Radius.circular(4),
                                                    ),
                                              ),
                                              child: const SizedBox.expand(),
                                            ),
                                          ),
                                        },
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
          if (hasReadings)
            Padding(
              padding: EdgeInsetsDirectional.only(start: chartStart),
              child: Row(
                children: [
                  for (final day in days)
                    Expanded(
                      child: Text(
                        _weeklyDayLabel(context, day.dayKey),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                ],
              ),
            ),
          if (selected != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${localizations.formatMediumDate(DateTime.parse(selected.dayKey))} · ${_stepsLabel(context, selected)}',
                key: const Key('weekly-selected-steps'),
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}

String _weeklyDayLabel(BuildContext context, String dayKey) {
  final date = DateTime.tryParse(dayKey);
  if (date == null) return '·';
  return MaterialLocalizations.of(context).narrowWeekdays[date.weekday % 7];
}
