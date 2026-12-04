part of 'food_log_page.dart';

extension _FoodLogActions on _FoodLogPageState {
  Future<void> _addFood(
    BuildContext context,
    Food food, {
    double? barcodeServingMl,
    bool quick = false,
    _FoodLogRowOrigin? origin,
  }) async {
    if (!addingFoodIds.add(food.id)) return;
    if (origin != null) _addingFoodRows[food.id] = origin.row;
    _updateState(() {});
    final preferences = ref.read(preferencesRepositoryProvider);
    final meals = ref.read(mealRepositoryProvider);
    final foods = ref.read(foodRepositoryProvider);
    final date = ref.read(selectedLogDateProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final requestedMeal = mealType;
    final basket = ref.read(_foodBasketProvider(_basketScope));
    final voicePortion = voiceDraft.massFor(
      query: search.text,
      foodServingUnit: food.servingUnit,
    );
    final typedServing =
        voicePortion == null && origin?.row.$1 == _FoodLogRowGroup.search
        ? FoodServingSearchIntent.parse(
            search.text,
            localeTag: Localizations.localeOf(context).toLanguageTag(),
          )
        : null;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final voiceRevision = voiceDraft.revision;
    final initialQuantity = food.servingUnit == 'ml'
        ? barcodeServingMl ?? food.servingSize
        : food.servingSize;
    final quickEntry =
        quick &&
        !_tourVisible &&
        voicePortion == null &&
        typedServing == null &&
        initialQuantity.isFinite &&
        initialQuantity > 0 &&
        initialQuantity <= 100000;
    bool ownerIsCurrent() =>
        mounted &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        identical(meals, ref.read(mealRepositoryProvider)) &&
        identical(preferences, ref.read(preferencesRepositoryProvider)) &&
        (typedServing == null ||
            (identical(origin?.visit, _foodRowVisit) &&
                identical(
                  authority,
                  ref.read(foodRuntimeSearchAuthorityProvider),
                )));
    try {
      await basket.ready;
      if (!ownerIsCurrent()) return;
      if (!writableDiaryMealSlotIds(
        ref.read(diaryMealSlotsProvider),
      ).contains(requestedMeal)) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_t(context, 'Could not add food'))),
          );
        }
        return;
      }
      if (basket.busy || basket.loadFailed || basket.needsRepair) {
        if ((basket.loadFailed || basket.needsRepair) && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_t(context, 'Could not add food'))),
          );
        }
        return;
      }
      final bool multiAdd;
      try {
        multiAdd =
            basket.rows.isNotEmpty ||
            (_multiAddOverride ??
                await ref.read(_multiAddByDefaultProvider.future));
      } on Object {
        if (context.mounted && ownerIsCurrent()) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_t(context, 'Could not add food'))),
          );
        }
        return;
      }
      if (!context.mounted ||
          !ownerIsCurrent() ||
          date != ref.read(selectedLogDateProvider) ||
          requestedMeal != mealType) {
        return;
      }
      final countServing = quickEntry
          ? null
          : await authority.documentedDiaryServingFor(food);
      if (!context.mounted ||
          !ownerIsCurrent() ||
          (!quickEntry &&
              !identical(
                authority,
                ref.read(foodRuntimeSearchAuthorityProvider),
              )) ||
          date != ref.read(selectedLogDateProvider) ||
          requestedMeal != mealType) {
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      final errorCopy = _t(context, 'Could not add food');
      final useTypedGrams =
          typedServing?.unit == FoodSearchServingUnit.grams &&
          FoodUnitEngine.tryParse(food.servingUnit) != null;
      var usesCount =
          typedServing?.unit == FoodSearchServingUnit.piece &&
          countServing?.measure.unit == 'item';
      final unavailableUnit =
          typedServing != null && !usesCount && !useTypedGrams
          ? typedServing.unit
          : null;
      final servingUnit = useTypedGrams
          ? 'g'
          : voicePortion?.unit ?? food.servingUnit;
      final massUnit = useTypedGrams
          ? FoodMassUnit.gram
          : voicePortion == null
          ? null
          : FoodUnitEngine.tryParse(voicePortion.unit);
      final proposedQuantity = typedServing == null
          ? voicePortion?.amount ?? initialQuantity
          : usesCount
          ? typedServing.requiresAmount
                ? null
                : typedServing.amount ?? 1.0
          : useTypedGrams
          ? typedServing.amount
          : null;
      var enteredQuantity = proposedQuantity?.toString() ?? '';
      var showQuantityGuide = _tourVisible && !multiAdd;
      var quantityEdited = false;
      var dialogSubmitted = false;
      String? quantityError;
      double committedAmount(double amount, {required bool counted}) => counted
          ? amount * countServing!.measure.grams
          : massUnit == null
          ? amount
          : FoodUnitEngine.toGrams(amount, massUnit);
      bool validServingAmount(double amount) =>
          amount.isFinite &&
          amount > 0 &&
          amount <= 100000 &&
          (!usesCount || amount >= .001) &&
          committedAmount(amount, counted: usesCount) <= 100000;

      Map<TrackedNutrient, double> servingNutrition(double amount) {
        try {
          return meals.previewServingNutrition(
            food: food,
            quantity: committedAmount(amount, counted: usesCount),
            quantityInGrams: massUnit != null || usesCount,
            documentedCount: usesCount
                ? (serving: countServing!, count: amount)
                : null,
          );
        } on FormatException {
          return const {};
        } on StateError {
          return const {};
        } on CoachMealConflict {
          return const {};
        }
      }

      final chosenPairs = <int, Food>{};
      var reviewedMeal = requestedMeal;
      var reviewedDays = <DateTime>{date};
      DateTime goalPreviewDay() {
        final days = reviewedDays.toList()..sort();
        return days.first;
      }

      final pairingOptions = quickEntry
          ? null
          : meals.frequentFoodsPairedWith(foodId: food.id, beforeDay: date);
      final review = quickEntry
          ? (
              amount: initialQuantity,
              counted: false,
              paired: const <Food>[],
              meal: requestedMeal,
              days: [date],
            )
          : await _showServingReview<
              ({
                double amount,
                bool counted,
                List<Food> paired,
                String meal,
                List<DateTime> days,
              })
            >(
              context: context,
              diaryVisit: diaryVisit,
              builder: (dialogContext) => StatefulBuilder(
                builder: (dialogContext, refreshDialog) {
                  final quantityGuide = showQuantityGuide && !quantityEdited
                      ? _foodLogServingQuantityGuide(
                          dialogContext,
                          onSkip: () {
                            refreshDialog(() => showQuantityGuide = false);
                            _dismissFoodTour();
                          },
                        )
                      : null;
                  final saveGuide = showQuantityGuide && quantityEdited
                      ? _foodLogServingSaveGuide(
                          dialogContext,
                          onSkip: () {
                            refreshDialog(() => showQuantityGuide = false);
                            _dismissFoodTour();
                          },
                        )
                      : null;
                  final printedLabelAmount = parseNutritionNumber(
                    enteredQuantity,
                  );
                  final foodName = FoodPresentationLocalizer.foodName(
                    name: food.name,
                    localeTag: Localizations.localeOf(
                      dialogContext,
                    ).toLanguageTag(),
                    arabicName: food.arabicName,
                    isCustom: food.isCustom,
                    source: food.source,
                  );
                  return BilPearlAlertDialog(
                    title: Text(_t(dialogContext, 'Add Food')),
                    content: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            foodName,
                            style: Theme.of(
                              dialogContext,
                            ).textTheme.titleMedium,
                          ),
                          DocumentedFoodServingAttribution(
                            serving: countServing,
                          ),
                          const SizedBox(height: 12),
                          if (countServing != null)
                            DropdownButtonFormField<bool>(
                              key: const Key('food-log-serving-unit-field'),
                              initialValue: usesCount,
                              isExpanded: true,
                              items: [
                                DropdownMenuItem(
                                  value: false,
                                  child: Text(servingUnit),
                                ),
                                DropdownMenuItem(
                                  value: true,
                                  child: Text(
                                    documentedCountServingLabel(
                                      dialogContext,
                                      countServing,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (value) {
                                if (value == null || value == usesCount) return;
                                final amount = parseNutritionNumber(
                                  enteredQuantity,
                                );
                                refreshDialog(() {
                                  if (amount != null &&
                                      amount >= 0 &&
                                      amount <= 100000) {
                                    final grams = committedAmount(
                                      amount,
                                      counted: usesCount,
                                    );
                                    enteredQuantity =
                                        formatNutritionPortionInput(
                                          value
                                              ? grams /
                                                    countServing.measure.grams
                                              : massUnit == null
                                              ? grams
                                              : FoodUnitEngine.fromGrams(
                                                  grams,
                                                  massUnit,
                                                ),
                                        );
                                  }
                                  usesCount = value;
                                  quantityError = null;
                                });
                              },
                            ),
                          FirstUseTargetGuide(
                            preferBelow: false,
                            guide: quantityGuide,
                            child: KeyedSubtree(
                              key: ValueKey(usesCount),
                              child: TextFormField(
                                onChanged: (value) {
                                  enteredQuantity = value;
                                  refreshDialog(() {
                                    quantityEdited = true;
                                    quantityError = null;
                                  });
                                },
                                key: const Key(
                                  'food-log-serving-quantity-field',
                                ),
                                initialValue: enteredQuantity,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText: usesCount
                                      ? countServing?.measure.unit == 'item'
                                            ? nutritionEntryText(
                                                dialogContext,
                                                'Date count',
                                                'عدد الحبات',
                                              )
                                            : _t(dialogContext, 'Servings')
                                      : '$servingUnit ${_t(dialogContext, 'Quantity')}',
                                  helperText: unavailableUnit == null
                                      ? null
                                      : unsupportedSearchServingLabel(
                                          dialogContext,
                                          unavailableUnit,
                                        ),
                                  error: quantityError == null
                                      ? null
                                      : Text(
                                          quantityError!,
                                          key: const Key(
                                            'food-log-serving-error',
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                          if (!multiAdd)
                            FoodServingDestinationPicker(
                              anchorDay: date,
                              mealType: reviewedMeal,
                              mealLabels: {
                                for (final type in writableDiaryMealSlotIds(
                                  ref.read(diaryMealSlotsProvider),
                                ))
                                  type: _mealTitle(dialogContext, type),
                              },
                              selectedDays: reviewedDays,
                              onMealChanged: (type) =>
                                  refreshDialog(() => reviewedMeal = type),
                              onDaysChanged: (days) =>
                                  refreshDialog(() => reviewedDays = days),
                            ),
                          ConfirmedPrintedLabelFacts(
                            food: food,
                            quantity: usesCount && printedLabelAmount != null
                                ? printedLabelAmount *
                                      countServing!.measure.grams
                                : printedLabelAmount,
                            unit: usesCount ? 'g' : servingUnit,
                          ),
                          if (printedLabelAmount != null &&
                              validServingAmount(printedLabelAmount))
                            Consumer(
                              builder: (context, dialogRef, _) {
                                final schedule = dialogRef.watch(
                                  nutritionGoalScheduleProvider,
                                );
                                final defaultGoal = dialogRef.watch(
                                  defaultNutritionGoalTargetProvider,
                                );
                                return FoodServingNutritionPreview(
                                  name: foodName,
                                  showName: false,
                                  goalDay: reviewedDays.length > 1
                                      ? goalPreviewDay()
                                      : null,
                                  nutrients: servingNutrition(
                                    printedLabelAmount,
                                  ),
                                  goal: schedule.isLoading || schedule.hasError
                                      ? null
                                      : resolveDailyNutritionGoal(
                                          schedule: schedule.asData!.value,
                                          date: goalPreviewDay(),
                                          defaultGoal: defaultGoal,
                                        ),
                                );
                              },
                            ),
                          _foodLogPairedChoices(
                            dialogContext,
                            options: pairingOptions!,
                            selection: chosenPairs,
                            onToggle: (paired) => refreshDialog(() {
                              if (chosenPairs.remove(paired.id) == null) {
                                chosenPairs[paired.id] = paired;
                              }
                            }),
                          ),
                          FoodReportButton(food: food),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () {
                          if (dialogSubmitted) return;
                          dialogSubmitted = true;
                          Navigator.pop(dialogContext);
                        },
                        child: Text(_t(dialogContext, 'Cancel')),
                      ),
                      FirstUseTargetGuide(
                        preferBelow: false,
                        guide: saveGuide,
                        child: FilledButton(
                          key: const Key('food-log-serving-confirm'),
                          onPressed: () {
                            if (dialogSubmitted || !ownerIsCurrent()) return;
                            final value = parseNutritionNumber(enteredQuantity);
                            if (value == null || !validServingAmount(value)) {
                              refreshDialog(() {
                                quantityError = nutritionEntryText(
                                  dialogContext,
                                  'Enter a quantity greater than 0 and at most 100000.',
                                  'أدخل كمية أكبر من صفر ولا تتجاوز 100000.',
                                );
                              });
                              return;
                            }
                            dialogSubmitted = true;
                            Navigator.pop(dialogContext, (
                              amount: value,
                              counted: usesCount,
                              paired: List<Food>.unmodifiable(
                                chosenPairs.values,
                              ),
                              meal: reviewedMeal,
                              days: List<DateTime>.unmodifiable(
                                reviewedDays.toList()..sort(),
                              ),
                            ));
                          },
                          child: Text(_t(dialogContext, 'Add')),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
      if (!mounted || !context.mounted || review == null) return;
      if (!ownerIsCurrent() ||
          date != ref.read(selectedLogDateProvider) ||
          requestedMeal != mealType ||
          (voicePortion != null && !voiceDraft.isCurrent(voiceRevision))) {
        return;
      }
      final changedDestination =
          review.meal != requestedMeal ||
          review.days.length != 1 ||
          !DateUtils.isSameDay(review.days.single, date);
      if (review.paired.isNotEmpty || changedDestination) {
        bool pairingIsCurrent() =>
            ownerIsCurrent() &&
            date == ref.read(selectedLogDateProvider) &&
            requestedMeal == mealType &&
            (voicePortion == null || voiceDraft.isCurrent(voiceRevision));
        try {
          await _saveReviewedFoodDestinations(
            context: context,
            meals: meals,
            foodRepository: foods,
            basket: basket,
            dates: review.days,
            meal: review.meal,
            explicitDates:
                review.days.length != 1 ||
                !DateUtils.isSameDay(review.days.single, date),
            voiceRevision: voiceRevision,
            origin: origin,
            multiAdd: multiAdd,
            anchor: food,
            mainPortion: (
              foodId: food.id,
              quantity: committedAmount(review.amount, counted: review.counted),
              quantityInGrams: massUnit != null || review.counted,
              documentedCount: review.counted
                  ? (serving: countServing!, count: review.amount)
                  : null,
            ),
            mainEntered: review.amount,
            mainUnit: servingUnit,
            paired: review.paired,
            isCurrent: pairingIsCurrent,
          );
        } on Object {
          if (context.mounted && pairingIsCurrent()) {
            messenger.showSnackBar(SnackBar(content: Text(errorCopy)));
          }
        }
        return;
      }
      if (multiAdd) {
        final selected = review.counted
            ? (serving: countServing!, count: review.amount)
            : null;
        final quantity = committedAmount(
          review.amount,
          counted: review.counted,
        );
        try {
          final calories = await meals.previewReviewedFoodCalories(
            foodId: food.id,
            quantity: quantity,
            quantityInGrams: massUnit != null || review.counted,
            documentedCount: selected,
          );
          if (!ownerIsCurrent() ||
              basket.busy ||
              basket.loadFailed ||
              basket.needsRepair ||
              date != ref.read(selectedLogDateProvider) ||
              requestedMeal != mealType ||
              (voicePortion != null && !voiceDraft.isCurrent(voiceRevision))) {
            return;
          }
          await basket.add(
            _BasketRow(
              food: food,
              entered: review.amount,
              unit: servingUnit,
              quantity: quantity,
              quantityInGrams: massUnit != null || review.counted,
              documentedCount: selected,
              calories: calories,
            ),
          );
          if (ownerIsCurrent()) voiceDraft.invalidate();
        } on Object {
          if (context.mounted && ownerIsCurrent()) {
            messenger.showSnackBar(SnackBar(content: Text(errorCopy)));
          }
        }
        return;
      }
      final recordMealCommit = bilLocalLaunchPreviewSupported
          ? ref.read(bilLocalLaunchPreviewProvider)?.expectMealCommit()
          : null;
      final MealItem savedItem;
      try {
        final visit = ref.read(diaryDateVisitProvider);
        final evidence = await captureSelectedDiaryDayEvidence(
          ref,
          diaryDate: date,
          occurredAt: ref.read(dailyLogCalendarClockProvider)(),
        );
        if (!context.mounted ||
            !ownerIsCurrent() ||
            !identical(visit, ref.read(diaryDateVisitProvider)) ||
            date != ref.read(selectedLogDateProvider) ||
            requestedMeal != mealType ||
            (voicePortion != null && !voiceDraft.isCurrent(voiceRevision))) {
          return;
        }
        savedItem = await meals.addReviewedFoodAtomically(
          date: date,
          mealType: requestedMeal,
          foodId: food.id,
          quantity: committedAmount(review.amount, counted: review.counted),
          quantityInGrams: massUnit != null || review.counted,
          documentedCount: review.counted
              ? (serving: countServing!, count: review.amount)
              : null,
          dayEvidence: evidence,
        );
      } on Object {
        if (ownerIsCurrent() &&
            context.mounted &&
            date == ref.read(selectedLogDateProvider) &&
            requestedMeal == mealType) {
          messenger.showSnackBar(SnackBar(content: Text(errorCopy)));
        }
        return;
      }
      recordMealCommit?.call();
      if (ownerIsCurrent() && voiceDraft.isCurrent(voiceRevision)) {
        voiceDraft.invalidate();
      }
      if (!ownerIsCurrent() ||
          !context.mounted ||
          date != ref.read(selectedLogDateProvider) ||
          requestedMeal != mealType) {
        unawaited(_recordFoodLogRecent(foods, food.id));
        return;
      }
      final activeOrigin =
          origin != null && identical(origin.visit, _foodRowVisit)
          ? origin
          : null;
      final useInlineFeedback =
          quickEntry ||
          (!_tourVisible && origin?.row.$1 == _FoodLogRowGroup.recent);
      if (activeOrigin?.browseRows case final rows? when useInlineFeedback) {
        _heldBrowseRows ??= rows;
      }
      // Record recency durably without promoting the visible row mid-visit.
      unawaited(_recordFoodLogRecent(foods, food.id));
      ref.invalidate(dailyMealsProvider);
      if (useInlineFeedback && activeOrigin == null) return;
      final locale = Localizations.localeOf(context);
      final localeTag = BilLocalePolicy.canonicalTag(locale);
      final summary = SavedMealFoodSummary.fromMealItem(
        item: savedItem,
        name: FoodPresentationLocalizer.foodName(
          name: food.name,
          arabicName: food.arabicName,
          localeTag: localeTag,
          isCustom: food.isCustom,
          source: food.source,
        ),
        portion: review.counted
            ? MealItemEvidencePresenter.quantityLabel(
                item: savedItem,
                languageCode: locale.languageCode,
              )
            : FoodPresentationLocalizer.servingText(
                amount: formatNutritionPortionInput(review.amount),
                unit: servingUnit,
                localeTag: localeTag,
              ),
      );
      if (useInlineFeedback) {
        _showInlineSavedFood(activeOrigin!.row, summary);
        if (quickEntry) return;
      } else {
        _showSavedMealReceipt(
          date: date,
          mealType: requestedMeal,
          highlightedFoodIds: [food.id],
          items: [summary],
        );
      }
      if (_tourVisible) {
        await _dismissFoodTour(completed: true);
      }
      if (!context.mounted) return;
      await FirstMealCelebration.showIfPending(
        context,
        preferences,
        ownerIsCurrent: ownerIsCurrent,
        targetContext: _foodTargets[activeOrigin?.row]?.currentContext,
        onFinished: () {
          if (!ownerIsCurrent()) return;
          _updateState(() {
            _postSaveOwner = preferences.localOwnerId;
            _postSaveGuide = true;
          });
        },
      );
    } finally {
      addingFoodIds.remove(food.id);
      _addingFoodRows.remove(food.id);
      if (mounted) _updateState(() {});
    }
  }

  Future<void> _recordFoodLogRecent(FoodRepository foods, int foodId) async {
    try {
      await foods.recordRecent(foodId);
      if (mounted && identical(foods, ref.read(foodRepositoryProvider))) {
        ref.invalidate(foodLogPopularFoodsProvider);
      }
    } on Object {
      // Ranking metadata cannot invalidate an already committed diary entry.
    }
  }
}
