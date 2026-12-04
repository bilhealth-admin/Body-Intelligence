part of 'weekly_report_page.dart';

class _WeeklyDateNavigation extends ConsumerWidget {
  const _WeeklyDateNavigation({required this.report});

  final WeeklyReportSnapshot? report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedWeeklyReportDateProvider);
    final today = ref.watch(weeklyReportClockProvider)();
    final selection = ref.read(selectedWeeklyReportDateProvider.notifier);
    final todayDay = DateUtils.dateOnly(today);
    final selectedDay = DateUtils.dateOnly(selected);
    // Retained report data and its displayed dates stay paired while the new
    // selection is being read. Without a loaded report, show the selected range.
    final last = DateTime.tryParse(report?.days.lastOrNull?.dayKey ?? '');
    final first = DateTime.tryParse(report?.days.firstOrNull?.dayKey ?? '');
    final visibleEnd = last ?? selectedDay;
    final visibleStart =
        first ??
        DateTime(visibleEnd.year, visibleEnd.month, visibleEnd.day - 6);
    final theme = Theme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            IconButton(
              key: const Key('weekly-report-previous'),
              tooltip: _weekNavigationCopy(context, previous: true),
              onPressed: () {
                final current = selection.state;
                selection.state = DateTime(
                  current.year,
                  current.month,
                  current.day - 7,
                );
              },
              icon: Icon(
                rtl ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
                textDirection: TextDirection.ltr,
              ),
            ),
            Expanded(
              child: Tooltip(
                message: _weeklySurfaceText(context, 'Choose report week'),
                child: TextButton(
                  key: const Key('weekly-report-calendar'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 9,
                    ),
                    foregroundColor: theme.colorScheme.onSurface,
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onPressed: () async {
                    final current = selection.state;
                    final picked = await showBilCrystalDatePicker(
                      context: context,
                      initialDate: current.isAfter(today) ? today : current,
                      firstDate: DateTime(2010),
                      lastDate: today,
                      additionalActionBuilder: (dialogContext) => TextButton(
                        key: const Key('calendar-report-open'),
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  _CalendarReportSummary(initialDate: current),
                            ),
                          );
                        },
                        child: Text(_calendarCopy(dialogContext).title),
                      ),
                    );
                    if (context.mounted && picked != null) {
                      selection.state = picked;
                    }
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          _humanWeekRange(context, visibleStart, visibleEnd),
                          key: const Key('weekly-report-date-range'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 17,
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              key: const Key('weekly-report-next'),
              tooltip: _weekNavigationCopy(context, previous: false),
              onPressed: selectedDay.isBefore(todayDay)
                  ? () {
                      final current = selection.state;
                      final next = DateTime(
                        current.year,
                        current.month,
                        current.day + 7,
                      );
                      selection.state = next.isAfter(todayDay) ? today : next;
                    }
                  : null,
              icon: Icon(
                rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                textDirection: TextDirection.ltr,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeklyNutritionCover extends StatelessWidget {
  const _WeeklyNutritionCover();

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final placeholder = Theme.of(context).colorScheme.surfaceContainerLow;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: large ? 100 : 112,
        child: Image.asset(
          'assets/images/brand/generated/bil_weekly_nutrition_cover_v1.jpg',
          key: const Key('weekly-nutrition-cover'),
          width: double.infinity,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => ColoredBox(color: placeholder),
        ),
      ),
    );
  }
}

class _WeeklyNumbersSummary extends StatelessWidget {
  const _WeeklyNumbersSummary({required this.report});

  final WeeklyReportSnapshot report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final recordedDays = localizations.formatDecimal(report.trackedDays);
    final trackedCopy = _t(
      context,
      'tracked_days',
    ).replaceFirst('{days}', recordedDays);
    final unit = context.strings.text('kcal');
    String calories(double? value) =>
        value == null ? '—' : localizations.formatDecimal(value.round());

    final verifiedEnergy = report.totalVerifiedActiveEnergyKcal;
    final estimatedEnergy = report.totalEstimatedBurnedCaloriesKcal;
    final usesEstimate = verifiedEnergy == null && estimatedEnergy != null;
    final numbers = [
      (_t(context, 'weekly_goal'), calories(report.weeklyCalorieGoal)),
      (_t(context, 'logged_calories'), calories(report.recordedCalorieTotal)),
      (
        _weeklySurfaceText(context, 'Active energy'),
        usesEstimate
            ? '≈ ${calories(estimatedEnergy)}'
            : calories(verifiedEnergy),
      ),
    ];

    return Container(
      key: const Key('weekly-pulse-hero'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              _t(context, 'glance'),
              key: const Key('weekly-glance-anchor'),
              style: theme.textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            trackedCopy,
            key: const Key('weekly-tracked-days'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            key: const Key('weekly-pulse-days'),
            children: [
              for (final day in report.days)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Semantics(
                      label:
                          '${_weeklyDayLabel(context, day.dayKey)}: '
                          '${_t(context, day.hasAnyRecord ? 'legend_logged' : 'legend_no_entry')}',
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: day.hasAnyRecord
                              ? scheme.primary
                              : scheme.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 13),
          LayoutBuilder(
            builder: (context, constraints) {
              final useColumns =
                  constraints.maxWidth >= 310 &&
                  MediaQuery.textScalerOf(context).scale(1) < 1.35;
              return useColumns
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (
                          var index = 0;
                          index < numbers.length;
                          index++
                        ) ...[
                          if (index > 0) const SizedBox(width: 12),
                          Expanded(
                            child: _WeeklySummaryNumber(
                              label: numbers[index].$1,
                              value: numbers[index].$2,
                              unit: unit,
                              stacked: true,
                            ),
                          ),
                        ],
                      ],
                    )
                  : Column(
                      children: [
                        for (
                          var index = 0;
                          index < numbers.length;
                          index++
                        ) ...[
                          if (index > 0) const SizedBox(height: 8),
                          _WeeklySummaryNumber(
                            label: numbers[index].$1,
                            value: numbers[index].$2,
                            unit: unit,
                            stacked: false,
                          ),
                        ],
                      ],
                    );
            },
          ),
          if (usesEstimate) ...[
            const SizedBox(height: 8),
            Text(
              _t(context, 'estimated_exercise_energy'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeeklySummaryNumber extends StatelessWidget {
  const _WeeklySummaryNumber({
    required this.label,
    required this.value,
    required this.unit,
    required this.stacked,
  });

  final String label;
  final String value;
  final String unit;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelText = Text(
      label,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final valueText = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: stacked
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: stacked ? 23 : 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (value != '—')
          Text(
            unit,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
    return stacked
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelText, const SizedBox(height: 3), valueText],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: labelText),
              const SizedBox(width: 12),
              Flexible(child: valueText),
            ],
          );
  }
}
