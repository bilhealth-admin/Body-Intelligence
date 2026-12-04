part of 'weekly_report_page.dart';

final _calendarGoalHistoryProvider = StreamProvider.autoDispose
    .family<List<GoalChange>, ({DateTime first, DateTime last})>((ref, range) {
      final database = ref.watch(databaseProvider);
      return GoalHistoryRepository(
        database,
      ).watch(first: range.first, last: range.last);
    });

/// Private report detail. This section is kept outside the share card,
/// including its image capture and text export.
class _CalendarGoalHistory extends ConsumerWidget {
  const _CalendarGoalHistory({required this.window, required this.emptyLabel});

  final ReportDateWindow window;
  final String emptyLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final changes = ref.watch(
      _calendarGoalHistoryProvider((first: window.first, last: window.last)),
    );
    final title = _weeklySurfaceText(context, 'Goal changes');
    final units =
        ref.watch(measurementSystemProvider).asData?.value ??
        MeasurementSystem.metric;
    return changes.when(
      skipLoadingOnReload: false,
      skipLoadingOnRefresh: false,
      loading: () => Text(emptyLabel),
      error: (_, _) =>
          Text(_weeklySurfaceText(context, 'Could not load goal changes.')),
      data: (records) {
        if (records.isEmpty) return Text(emptyLabel);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            Text(
              _weeklySurfaceText(
                context,
                'Recorded changes only. Earlier changes may be unavailable.',
              ),
            ),
            for (final change in records)
              _GoalChangeRow(change: change, units: units),
          ],
        );
      },
    );
  }
}

class _GoalChangeRow extends StatelessWidget {
  const _GoalChangeRow({required this.change, required this.units});

  final GoalChange change;
  final MeasurementSystem units;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final date = DateTime.parse(change.dayKey);
    final label = MaterialLocalizations.of(context).formatFullDate(date);
    final archived = change.kind == GoalChangeKind.archivedReset;
    final source = switch (change.kind) {
      GoalChangeKind.weight ||
      GoalChangeKind.pace ||
      GoalChangeKind.coachUndo => '/goals',
      GoalChangeKind.plan => '/plan',
      GoalChangeKind.steps => '/connected-health/steps',
      GoalChangeKind.schedule => '/settings/nutrition-goal-schedule',
      GoalChangeKind.nutrition ||
      GoalChangeKind.archivedReset => '/settings/nutrition-goals',
    };
    final fields = {...change.before.keys, ...change.after.keys};
    final format = NumberFormat('0.##', locale.toLanguageTag());
    return ListTile(
      key: ValueKey('calendar-goal-change-${change.id}'),
      contentPadding: EdgeInsets.zero,
      onTap: () => context.push(source),
      trailing: const Icon(Icons.chevron_right_rounded),
      title: Text(change.utcOnlyDate ? '$label · UTC' : label),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (archived)
            Text(_weeklySurfaceText(context, 'Archived values before reset')),
          if (change.kind == GoalChangeKind.coachUndo)
            Text(_weeklySurfaceText(context, 'Goal change undone')),
          for (final field in fields)
            _GoalFieldChange(
              field: field,
              before: change.before[field],
              after: change.after[field],
              archived: archived,
              format: format,
              units: units,
            ),
        ],
      ),
    );
  }
}

class _GoalFieldChange extends StatelessWidget {
  const _GoalFieldChange({
    required this.field,
    required this.before,
    required this.after,
    required this.archived,
    required this.format,
    required this.units,
  });

  final String field;
  final Object? before, after;
  final bool archived;
  final NumberFormat format;
  final MeasurementSystem units;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final parts = field.split('.');
    final isSchedule = parts.length == 3;
    final key = isSchedule ? 'goal.${parts.last}' : field;
    final (name, unit) = _fieldCopy[key] ?? ('Goal', '');
    final prefix = !isSchedule
        ? ''
        : parts[0] == 'days'
        ? strings.text(_weekdays[int.parse(parts[1]) - 1])
        : strings.text(_meals[parts[1]]!);
    final label = [
      if (prefix.isNotEmpty) prefix,
      strings.text(name),
    ].join(' · ');
    String value(Object? raw) {
      if (raw is num) {
        if (field == 'weightKg' || field == 'weeklyPaceKg') {
          final actual = UnitConverter.weightFromKg(raw.toDouble(), units);
          final symbol = UnitConverter.weightUnit(units);
          final period = field == 'weeklyPaceKg'
              ? _weeklySurfaceText(context, '/wk')
              : '';
          return '${format.format(actual)} $symbol$period';
        }
        return unit.isEmpty
            ? format.format(raw)
            : '${format.format(raw)} $unit';
      }
      if (raw is String && field == 'weightDirection') {
        return strings.text(_directions[raw] ?? 'Goal');
      }
      if (raw is String && field == 'weightTargetDate') {
        final day = DateTime.tryParse(raw);
        if (day != null) {
          return MaterialLocalizations.of(context).formatMediumDate(day);
        }
      }
      return '—';
    }

    final values = archived
        ? value(before)
        : '${value(before)} → ${value(after)}';
    return Text.rich(
      TextSpan(
        text: '$label  ',
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Directionality(
              // Keep the chronological before/after arrow stable in Arabic.
              textDirection: TextDirection.ltr,
              child: Text(values),
            ),
          ),
        ],
      ),
    );
  }

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _meals = {
    'breakfast': 'Breakfast',
    'lunch': 'Lunch',
    'dinner': 'Dinner',
    'snack': 'Snacks',
  };
  static const _directions = {
    'lose': 'Lose weight',
    'maintain': 'Maintain weight',
    'gain': 'Gain weight',
  };
  static const _fieldCopy = {
    'goal.calories': ('Calories', 'kcal'),
    'goal.carbsGrams': ('Carbohydrates', 'g'),
    'goal.proteinGrams': ('Protein', 'g'),
    'goal.fatGrams': ('Fat', 'g'),
    'goal.carbsPercent': ('Carbohydrates', '%'),
    'goal.proteinPercent': ('Protein', '%'),
    'goal.fatPercent': ('Fat', '%'),
    'goal.saturatedFat': ('Saturated fat', 'g'),
    'goal.polyunsaturatedFat': ('Polyunsaturated fat', 'g'),
    'goal.monounsaturatedFat': ('Monounsaturated fat', 'g'),
    'goal.transFat': ('Trans fat', 'g'),
    'goal.cholesterol': ('Cholesterol', 'mg'),
    'goal.sodium': ('Sodium', 'mg'),
    'goal.potassium': ('Potassium', 'mg'),
    'goal.fiber': ('Fiber', 'g'),
    'goal.sugar': ('Sugar', 'g'),
    'goal.vitaminAMcg': ('Vitamin A', 'mcg RAE'),
    'goal.vitaminCMg': ('Vitamin C', 'mg'),
    'goal.calciumMg': ('Calcium', 'mg'),
    'goal.ironMg': ('Iron', 'mg'),
    'goal.magnesium': ('Magnesium', 'mg'),
    'goal.phosphorus': ('Phosphorus', 'mg'),
    'waterMl': ('Water', 'ml'),
    'weightKg': ('Goal weight', 'kg'),
    'weightDirection': ('Goal', ''),
    'weightTargetDate': ('Target date', ''),
    'weeklyPaceKg': ('Weekly goal', 'kg/wk'),
    'steps': ('Steps', ''),
  };
}
