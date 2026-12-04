part of 'wellness_tools_pages.dart';

final _sleepFoodDiaryProvider = StreamProvider.autoDispose
    .family<List<MealWithItems>, DateTime>(
      (ref, date) => ref.watch(mealRepositoryProvider).watchMealsForDate(date),
    );

class _SleepFoodDiary extends ConsumerWidget {
  const _SleepFoodDiary({
    required this.date,
    required this.lastDate,
    required this.onDayChanged,
  });

  final DateTime date;
  final DateTime lastDate;
  final ValueChanged<DateTime> onDayChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String copy(String english, String arabic) =>
        wellnessCopy(context, english, arabic);
    final meals = ref.watch(_sleepFoodDiaryProvider(date));
    final configuredMeals = ref.watch(diaryMealNamesProvider);
    final mealNames = configuredMeals.isLoading || configuredMeals.hasError
        ? null
        : configuredMeals.value;
    final material = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final groups = <String, List<MealWithItems>>{};
    if (!meals.isLoading && !meals.hasError) {
      for (final meal in meals.value ?? const <MealWithItems>[]) {
        if (meal.items.isEmpty) continue;
        (groups[meal.meal.type] ??= []).add(meal);
      }
    }

    return BilPearlMaterialCard(
      key: const Key('sleep-food-diary'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                copy('Foods logged', 'الأطعمة المسجّلة'),
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              copy(
                'Meals in your diary on this date.',
                'وجبات يومياتك في هذا التاريخ.',
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('sleep-food-diary-date'),
                onPressed: () async {
                  final picked = await showBilCrystalDatePicker(
                    context: context,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: lastDate,
                  );
                  if (context.mounted && picked != null) {
                    onDayChanged(DateUtils.dateOnly(picked));
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(material.formatMediumDate(date)),
              ),
            ),
            if (meals.isLoading)
              Text(copy('Loading food diary…', 'جارٍ تحميل يوميات الطعام…'))
            else if (meals.hasError) ...[
              Text(copy('Food diary unavailable', 'يوميات الطعام غير متاحة')),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () =>
                      ref.invalidate(_sleepFoodDiaryProvider(date)),
                  child: Text(copy('Retry', 'إعادة المحاولة')),
                ),
              ),
            ] else if (groups.isEmpty)
              Text(
                copy(
                  'No food logged on this date.',
                  'لم يُسجّل أي طعام في هذا التاريخ.',
                ),
              )
            else
              for (final type in [
                ...foodLogMealTypes.where(groups.containsKey),
                ...groups.keys.where(
                  (type) => !foodLogMealTypes.contains(type),
                ),
              ])
                _SleepDiaryMeal(
                  type: type,
                  meals: groups[type]!,
                  name: _configuredName(type, mealNames),
                ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('sleep-food-diary-add'),
              onPressed: () {
                final day = DiaryRouteDay(
                  date: date,
                  database: ref.read(databaseProvider),
                );
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => DiaryRouteDay.wrap(
                      day,
                      const FoodLogPage(preferNavigatorPop: true),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(copy('Add food', 'إضافة طعام')),
            ),
          ],
        ),
      ),
    );
  }

  String? _configuredName(String type, List<String?>? names) {
    final index = foodLogMealTypes.indexOf(type);
    if (index < 0 || names == null || index >= names.length) return null;
    final name = names[index]?.trim();
    return name == null || name.isEmpty ? null : name;
  }
}

class _SleepDiaryMeal extends StatelessWidget {
  const _SleepDiaryMeal({required this.type, required this.meals, this.name});

  final String type;
  final List<MealWithItems> meals;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final tag = BilLocalePolicy.canonicalTag(locale);
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final label =
        name ??
        (switch (type) {
          'breakfast' => wellnessCopy(context, 'Breakfast', 'الإفطار'),
          'lunch' => wellnessCopy(context, 'Lunch', 'الغداء'),
          'dinner' => wellnessCopy(context, 'Dinner', 'العشاء'),
          'snack' => wellnessCopy(context, 'Snack', 'وجبة خفيفة'),
          _ => meals.first.meal.name,
        });
    final totals = DailyLogNutritionEvidence.forMeals(meals);
    final macroFormat = NumberFormat.decimalPattern(tag)
      ..maximumFractionDigits = 1;
    final portionFormat = NumberFormat.decimalPattern(tag)
      ..maximumFractionDigits = 6;
    String macro(String label, TrackedNutrient nutrient) {
      final value = totals.total(nutrient);
      final amount = value == null
          ? '—'
          : FoodPresentationLocalizer.servingText(
              amount: macroFormat.format(value),
              unit: 'g',
              localeTag: tag,
            );
      return '$label $amount';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.titleMedium),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                macro(
                  wellnessCopy(context, 'Carbs', 'كربوهيدرات'),
                  TrackedNutrient.carbohydrates,
                ),
                style: secondary,
              ),
              Text(
                macro(
                  wellnessCopy(context, 'Fat', 'دهون'),
                  TrackedNutrient.fat,
                ),
                style: secondary,
              ),
              Text(
                macro(
                  wellnessCopy(context, 'Protein', 'بروتين'),
                  TrackedNutrient.protein,
                ),
                style: secondary,
              ),
            ],
          ),
          for (final meal in meals)
            for (final item in meal.items)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_itemName(context, meal, item, tag)),
                    Text(
                      _itemPortion(
                        item,
                        meal.ownerKey,
                        locale.languageCode,
                        tag,
                        portionFormat,
                      ),
                      style: secondary,
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  String _itemName(
    BuildContext context,
    MealWithItems meal,
    MealItem item,
    String tag,
  ) {
    final evidence = MealFoodEvidence.read(item, ownerKey: meal.ownerKey);
    final captured = evidence.foodName;
    if (captured != null) return captured;
    final food = meal.foodsById[item.foodId];
    if (evidence.isModern || food == null) {
      return wellnessCopy(context, 'Historical food', 'طعام محفوظ سابقًا');
    }
    return FoodPresentationLocalizer.foodName(
      name: food.name,
      arabicName: food.arabicName,
      localeTag: tag,
      isCustom: food.isCustom,
      source: food.source,
    );
  }

  String _itemPortion(
    MealItem item,
    String? ownerKey,
    String languageCode,
    String tag,
    NumberFormat formatter,
  ) {
    final serving = FoodPresentationLocalizer.servingText(
      amount: formatter.format(item.quantity),
      unit: item.servingUnitSnapshot,
      localeTag: tag,
    );
    final count = MealItemEvidencePresenter.documentedCountLabel(
      MealFoodEvidence.read(item, ownerKey: ownerKey),
      languageCode,
    );
    return count == null ? serving : '$count · $serving';
  }
}
