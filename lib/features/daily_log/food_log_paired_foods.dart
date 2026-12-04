part of 'food_log_page.dart';

Widget _foodLogPairedChoices(
  BuildContext context, {
  required Future<List<Food>> options,
  required Map<int, Food> selection,
  required ValueChanged<Food> onToggle,
}) => FutureBuilder<List<Food>>(
  future: options,
  builder: (context, snapshot) {
    final foods = snapshot.data;
    if (foods == null || foods.isEmpty) return const SizedBox.shrink();
    final copy = context.strings;
    final theme = Theme.of(context);
    final localeTag = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final title = nutritionEntryText(
      context,
      'Often logged together',
      'أطعمة تسجّلها معًا غالبًا',
    );
    return Padding(
      key: const Key('food-log-serving-paired-foods'),
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          for (final food in foods)
            CheckboxListTile(
              key: ValueKey('food-log-serving-pair-${food.id}'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                FoodPresentationLocalizer.foodName(
                  name: food.name,
                  arabicName: food.arabicName,
                  localeTag: localeTag,
                  isCustom: food.isCustom,
                  source: food.source,
                ),
              ),
              subtitle: Text(
                FoodPresentationLocalizer.servingText(
                  amount: copy.number(food.servingSize),
                  unit: food.servingUnit,
                  localeTag: localeTag,
                ),
              ),
              secondary: switch (SavedNutritionPickerRow(
                food,
              ).knownValue(FoodNutrient.calories)) {
                final calories? => Text(
                  '${copy.number(calories.round())} ${copy.text('kcal')}',
                  style: theme.textTheme.labelMedium,
                ),
                null => null,
              },
              value: selection.containsKey(food.id),
              onChanged: (_) => onToggle(food),
            ),
        ],
      ),
    );
  },
);

extension _FoodLogPairedFoods on _FoodLogPageState {
  Future<void> _saveReviewedFoodDestinations({
    required BuildContext context,
    required MealRepository meals,
    required FoodRepository foodRepository,
    required _FoodBasket basket,
    required List<DateTime> dates,
    required String meal,
    required bool explicitDates,
    required int voiceRevision,
    required _FoodLogRowOrigin? origin,
    required bool multiAdd,
    required Food anchor,
    required ReviewedMealBatchItem mainPortion,
    required double mainEntered,
    required String mainUnit,
    required List<Food> paired,
    required bool Function() isCurrent,
  }) async {
    final choices =
        <
          ({
            Food food,
            ReviewedMealBatchItem portion,
            double entered,
            String unit,
          })
        >[
          (
            food: anchor,
            portion: mainPortion,
            entered: mainEntered,
            unit: mainUnit,
          ),
          for (final food in paired)
            (
              food: food,
              portion: (
                foodId: food.id,
                quantity: food.servingSize,
                quantityInGrams: false,
                documentedCount: null,
              ),
              entered: food.servingSize,
              unit: food.servingUnit,
            ),
        ];
    if (multiAdd) {
      final rows = await Future.wait([
        for (final choice in choices)
          meals
              .previewReviewedFoodCalories(
                foodId: choice.portion.foodId,
                quantity: choice.portion.quantity,
                quantityInGrams: choice.portion.quantityInGrams,
                documentedCount: choice.portion.documentedCount,
              )
              .then(
                (calories) => _BasketRow(
                  food: choice.food,
                  entered: choice.entered,
                  unit: choice.unit,
                  quantity: choice.portion.quantity,
                  quantityInGrams: choice.portion.quantityInGrams,
                  documentedCount: choice.portion.documentedCount,
                  calories: calories,
                ),
              ),
      ]);
      if (!isCurrent()) return;
      await basket.addAll(rows);
      if (isCurrent() && voiceDraft.isCurrent(voiceRevision)) {
        voiceDraft.invalidate();
      }
      return;
    }

    final occurredAt = ref.read(dailyLogCalendarClockProvider)();
    final container = ProviderScope.containerOf(context, listen: false);
    final database = ref.read(databaseProvider);
    final targets = <ReviewedMealBatchDayTarget>[];
    for (final date in dates) {
      if (!isCurrent()) return;
      final DiaryDayEvidence? evidence;
      if (explicitDates) {
        final assignment = await resolveDiaryCaptureDay(
          container: container,
          database: database,
          isCurrent: isCurrent,
          enteredAt: occurredAt,
          explicitDate: date,
        );
        if (assignment == null || !isCurrent()) return;
        evidence = await captureLocalDiaryDayEvidence(
          assignment,
          occurredAt: occurredAt,
        );
      } else {
        evidence = await captureSelectedDiaryDayEvidence(
          ref,
          diaryDate: date,
          occurredAt: occurredAt,
        );
      }
      targets.add((date: date, dayEvidence: evidence));
    }
    if (!isCurrent()) return;
    final receipts = await meals.checkoutReviewedMealBatchForDays(
      operationId: const Uuid().v4(),
      mealType: meal,
      items: [for (final choice in choices) choice.portion],
      targets: targets,
      isCurrent: isCurrent,
    );
    if (!isCurrent() || !context.mounted) return;
    if (voiceDraft.isCurrent(voiceRevision)) voiceDraft.invalidate();
    if (identical(origin?.visit, _foodRowVisit)) {
      _heldBrowseRows ??= origin?.browseRows;
    }
    for (final choice in choices) {
      unawaited(_recordFoodLogRecent(foodRepository, choice.food.id));
    }
    ref.invalidate(dailyMealsProvider);
    final locale = Localizations.localeOf(context);
    final localeTag = BilLocalePolicy.canonicalTag(locale);
    final byId = {for (final choice in choices) choice.food.id: choice.food};
    _showSavedMealReceipt(
      date: dates.first,
      reviewedDates: dates,
      mealType: meal,
      items: [
        for (final item in receipts.values.first.items)
          if (byId[item.foodId] case final food?)
            SavedMealFoodSummary.fromMealItem(
              item: item,
              name: FoodPresentationLocalizer.foodName(
                name: food.name,
                arabicName: food.arabicName,
                localeTag: localeTag,
                isCustom: food.isCustom,
                source: food.source,
              ),
              portion: MealItemEvidencePresenter.quantityLabel(
                item: item,
                languageCode: locale.languageCode,
              ),
            ),
      ],
    );
  }
}
