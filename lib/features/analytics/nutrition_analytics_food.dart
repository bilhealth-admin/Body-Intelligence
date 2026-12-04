part of 'nutrition_analytics_page.dart';

const _foodAnalysisRangePreference = 'analytics.foodAnalysis.lastRange.v1';

final _foodAnalysisMealsProvider = StreamProvider.autoDispose
    .family<List<MealWithItems>, DateTimeRange>((ref, range) {
      return ref
          .watch(mealRepositoryProvider)
          .watchMealsForDayRange(range.start, range.end);
    });

class _FoodAnalysisTab extends ConsumerStatefulWidget {
  const _FoodAnalysisTab({super.key});

  @override
  ConsumerState<_FoodAnalysisTab> createState() => _FoodAnalysisTabState();
}

class _FoodAnalysisTabState extends ConsumerState<_FoodAnalysisTab>
    with AutomaticKeepAliveClientMixin<_FoodAnalysisTab> {
  TrackedNutrient selected = TrackedNutrient.protein;
  DateTimeRange? _range;
  bool _choosingRange = false;

  @override
  bool get wantKeepAlive => true;

  static const choices = <TrackedNutrient>[
    TrackedNutrient.calories,
    TrackedNutrient.protein,
    TrackedNutrient.carbohydrates,
    TrackedNutrient.fat,
    TrackedNutrient.fiber,
    TrackedNutrient.sugar,
    TrackedNutrient.sodium,
    TrackedNutrient.potassium,
  ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final today = DateUtils.dateOnly(
      ref.watch(currentDiaryDayResolverProvider)().localDisplayDate,
    );
    final range = _range;
    final activeRange = range != null && !range.end.isAfter(today)
        ? range
        : null;
    final labels = MaterialLocalizations.of(context);
    final meals = activeRange == null
        ? ref.watch(dailyMealsProvider)
        : ref.watch(_foodAnalysisMealsProvider(activeRange));
    return ListView(
      key: const Key('nutrition-food-analysis-tab'),
      padding: const EdgeInsets.all(20),
      children: [
        if (activeRange == null) const _DayHeader(),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const Key('nutrition-food-analysis-range'),
              onPressed: _choosingRange ? null : _chooseRange,
              icon: const Icon(Icons.date_range_outlined),
              label: Text(labels.dateRangePickerHelpText),
            ),
            if (activeRange != null)
              TextButton(
                key: const Key('nutrition-food-analysis-day-view'),
                onPressed: () => setState(() => _range = null),
                child: Text(_t(context, 'Day view')),
              ),
          ],
        ),
        if (activeRange != null)
          Text(
            '${labels.dateRangeStartLabel} · '
            '${labels.formatFullDate(activeRange.start)}\n'
            '${labels.dateRangeEndLabel} · '
            '${labels.formatFullDate(activeRange.end)}',
            key: const Key('nutrition-food-analysis-selected-range'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        const SizedBox(height: 18),
        ...meals.when(
          loading: () => [const Center(child: BilFeatureWelcomeStatus())],
          error: (_, _) => [
            Center(
              child: FilledButton(
                onPressed: () {
                  if (activeRange == null) {
                    ref.invalidate(dailyMealsProvider);
                  } else {
                    ref.invalidate(_foodAnalysisMealsProvider(activeRange));
                  }
                },
                child: Text(_t(context, 'Try again')),
              ),
            ),
          ],
          data: (value) => _analysisChildren(context, value),
        ),
      ],
    );
  }

  Future<void> _chooseRange() async {
    final visit = ref.read(diaryDateVisitProvider);
    final database = ref.read(databaseProvider);
    bool isCurrent() =>
        mounted &&
        identical(database, ref.read(databaseProvider)) &&
        identical(visit, ref.read(diaryDateVisitProvider));

    final today = DateUtils.dateOnly(
      ref.read(currentDiaryDayResolverProvider)().localDisplayDate,
    );
    final earliest = DateTime(2000);
    final selectedDay = DateUtils.dateOnly(ref.read(selectedLogDateProvider));
    final preferences = PreferencesRepository(database);
    setState(() => _choosingRange = true);
    try {
      final previous = _range ?? await _readRange(preferences);
      if (!mounted || !isCurrent()) return;
      final labels = MaterialLocalizations.of(context);
      DateTime within(DateTime date, DateTime lower) => date.isBefore(lower)
          ? lower
          : date.isAfter(today)
          ? today
          : date;
      final first = await showBilCrystalDatePicker(
        context: context,
        initialDate: within(previous?.start ?? selectedDay, earliest),
        firstDate: earliest,
        lastDate: today,
        currentDate: today,
        helpText: labels.dateRangeStartLabel,
        fieldLabelText: labels.dateRangeStartLabel,
      );
      if (!mounted || first == null || !isCurrent()) return;
      final last = await showBilCrystalDatePicker(
        context: context,
        initialDate: within(previous?.end ?? selectedDay, first),
        firstDate: first,
        lastDate: today,
        currentDate: today,
        helpText: labels.dateRangeEndLabel,
        fieldLabelText: labels.dateRangeEndLabel,
      );
      if (last == null || !isCurrent()) return;
      final currentDay = DateUtils.dateOnly(
        ref.read(currentDiaryDayResolverProvider)().localDisplayDate,
      );
      if (first.isBefore(earliest) ||
          last.isBefore(first) ||
          last.isAfter(currentDay)) {
        return;
      }
      setState(() => _range = DateTimeRange(start: first, end: last));
      try {
        await preferences.update(
          _foodAnalysisRangePreference,
          (_) => '${dayKeyFor(first)}/${dayKeyFor(last)}',
          isCurrent: isCurrent,
        );
      } catch (_) {
        if (mounted && isCurrent()) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_t(context, 'Could not save changes.'))),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _choosingRange = false);
    }
  }

  Future<DateTimeRange?> _readRange(PreferencesRepository preferences) async {
    try {
      final parts = (await preferences.get(
        _foodAnalysisRangePreference,
      ))?.split('/');
      if (parts == null || parts.length != 2) return null;
      final first = DateTime.tryParse(parts.first);
      final last = DateTime.tryParse(parts.last);
      if (first == null || last == null || last.isBefore(first)) return null;
      if (dayKeyFor(first) != parts.first || dayKeyFor(last) != parts.last) {
        return null;
      }
      return DateTimeRange(start: first, end: last);
    } catch (_) {
      return null;
    }
  }

  List<Widget> _analysisChildren(
    BuildContext context,
    List<MealWithItems> meals,
  ) {
    final snapshots = <FoodAnalysisItemSnapshot>[
      for (final meal in meals)
        for (final item in meal.items)
          FoodAnalysisItemSnapshot.fromMealEvidence(
            MealFoodEvidence.read(item, ownerKey: meal.ownerKey),
            legacyFoodName:
                meal.foodsById[item.foodId]?.name ??
                _t(context, 'Unknown food'),
          ),
    ];
    final analysis = FoodAnalysisEngine.analyze(
      items: snapshots,
      nutrient: selected,
    );
    final unit = _unitFor(selected);
    return [
      Text(
        _t(context, 'Choose a nutrient'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      DropdownButtonFormField<TrackedNutrient>(
        initialValue: selected,
        items: [
          for (final nutrient in choices)
            DropdownMenuItem(
              value: nutrient,
              child: Text(_t(context, _nutrientKey(nutrient))),
            ),
        ],
        onChanged: (value) {
          if (value != null) setState(() => selected = value);
        },
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: _t(context, 'Nutrient'),
        ),

        icon: const BilCrystalArrow(
          extent: 36,
          child: Icon(Icons.keyboard_arrow_down_rounded),
        ),
      ),
      const SizedBox(height: 20),
      Text(
        _t(context, 'Top contributors'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 6),
      Text(
        _coverageText(context, analysis),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 12),
      if (analysis.contributors.isEmpty)
        BilPearlMaterialCard(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Text(_t(context, 'No evidenced values are available.')),
          ),
        )
      else
        for (final contributor in analysis.contributors)
          BilPearlMaterialCard(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          contributor.foodName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        '${contributor.value.round()} $unit · '
                        '${(contributor.share * 100).round()}%',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  BilStripedProgress(
                    child: LinearProgressIndicator(value: contributor.share),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${_t(context, 'Logged entries')}: '
                    '${contributor.entryCount} · '
                    '${contributor.allSnapshotsVerified ? _t(context, 'Verified snapshot') : _t(context, 'Unverified snapshot')}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
      const SizedBox(height: 12),
      BilPearlMaterialCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _t(
              context,
              'This analysis describes recorded nutrient contributions. It does not label foods as good or bad.',
            ),
          ),
        ),
      ),
    ];
  }

  String _coverageText(BuildContext context, FoodNutrientAnalysis analysis) {
    if (analysis.coverage == FoodAnalysisCoverage.none) {
      return _t(context, 'No logged item has evidence for this nutrient.');
    }
    final base =
        '${_t(context, 'Known total')}: '
        '${analysis.knownTotal.round()} ${_unitFor(selected)}';
    if (analysis.unknownEntryCount == 0) return base;
    return '$base · ${_t(context, 'Entries with unknown values')}: '
        '${analysis.unknownEntryCount}';
  }
}

String _unitFor(TrackedNutrient nutrient) => switch (nutrient) {
  TrackedNutrient.calories => 'kcal',
  TrackedNutrient.sodium ||
  TrackedNutrient.potassium ||
  TrackedNutrient.calcium ||
  TrackedNutrient.magnesium ||
  TrackedNutrient.phosphorus => 'mg',
  _ => 'g',
};

String _nutrientKey(TrackedNutrient nutrient) => switch (nutrient) {
  TrackedNutrient.calories => 'Calories',
  TrackedNutrient.protein => 'Protein',
  TrackedNutrient.carbohydrates => 'Carbohydrates',
  TrackedNutrient.fat => 'Fat',
  TrackedNutrient.fiber => 'Fiber',
  TrackedNutrient.sugar => 'Sugar',
  TrackedNutrient.sodium => 'Sodium',
  TrackedNutrient.potassium => 'Potassium',
  TrackedNutrient.calcium => 'Calcium',
  TrackedNutrient.magnesium => 'Magnesium',
  TrackedNutrient.phosphorus => 'Phosphorus',
};
