part of 'daily_log_page.dart';

extension _DailyLogMealSelection on _DailyLogPageState {
  Future<void> _selectMealSearchRow(
    NutritionPickerSearchRow row,
    SearchController controller,
    String displayName,
    bool Function() isSearchCurrent,
  ) async {
    if (!isSearchCurrent() || !controller.isAttached || !controller.isOpen) {
      return;
    }
    final scrollPosition = foodResultScroll.positions.singleOrNull;
    final resultContext = scrollPosition?.context.notificationContext;
    if (scrollPosition == null || resultContext == null) return;
    final route = ModalRoute.of(resultContext);
    if (route is! PopupRoute<dynamic> || !route.isCurrent) return;

    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final date = ref.read(selectedLogDateProvider);
    final meal = mealType;
    final voiceRevision = voiceDraft.revision;
    final query = controller.text.trim();
    final generation = mealSearchGeneration;
    final offset = scrollPosition.pixels;
    final previous = _mealPreviewFeedback.value;
    if (previous != null &&
        !previous.unavailable &&
        previous.generation == generation &&
        identical(previous.diaryVisit, diaryVisit) &&
        identical(previous.route, route)) {
      return;
    }
    if (row case SavedNutritionPickerRow(:final food)) {
      if (food.deletedAt == null) {
        await _selectFood(food, controller, displayName, route, offset);
      }
      return;
    }

    final token = Object();
    _MealPreviewFeedback feedback({required bool unavailable}) => (
      route: route,
      generation: generation,
      diaryVisit: diaryVisit,
      foodId: row.id,
      token: token,
      unavailable: unavailable,
    );
    bool attemptIsActive() =>
        identical(_mealPreviewFeedback.value?.token, token);
    bool current() =>
        mounted &&
        attemptIsActive() &&
        isSearchCurrent() &&
        controller.isAttached &&
        controller.isOpen &&
        controller.text.trim() == query &&
        route.isCurrent &&
        generation == mealSearchGeneration &&
        meal == mealType &&
        voiceRevision == voiceDraft.revision &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        date == ref.read(selectedLogDateProvider);

    _mealPreviewFeedback.value = feedback(unavailable: false);
    try {
      final food = await authority.resolvePickerRow(row, isCurrent: current);
      if (!current()) return;
      if (food == null) {
        _mealPreviewFeedback.value = feedback(unavailable: true);
        return;
      }
      _mealPreviewFeedback.value = null;
      await _selectFood(food, controller, displayName, route, offset);
    } finally {
      if (mounted &&
          attemptIsActive() &&
          _mealPreviewFeedback.value?.unavailable != true) {
        _mealPreviewFeedback.value = null;
      }
    }
  }

  Future<void> _selectFood(
    Food food,
    SearchController controller,
    String displayName,
    PopupRoute<dynamic> route,
    double returnOffset,
  ) async {
    final returnQuery = controller.text.trim();
    selectedResultOffset = returnOffset;
    pendingResultReturn = null;
    final voicePortion = voiceDraft.massFor(
      query: returnQuery,
      foodServingUnit: food.servingUnit,
    );
    final typedServing = voicePortion == null
        ? FoodServingSearchIntent.parse(
            returnQuery,
            localeTag: Localizations.localeOf(context).toLanguageTag(),
          )
        : null;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final lookup = _prepareFoodSelection(
      food,
      voicePortion: voicePortion,
      typedServing: typedServing,
    );
    controller.closeView(returnQuery.isEmpty ? displayName : returnQuery);
    await route.completed;
    if (!mounted ||
        selectedFood != food ||
        !identical(lookup, countServingLookup) ||
        !identical(selectedFoodVisit, ref.read(diaryDateVisitProvider))) {
      return;
    }
    if (typedServing?.unit == FoodSearchServingUnit.grams &&
        mealQuantityUnit != 'g') {
      _message(
        unsupportedSearchServingLabel(context, FoodSearchServingUnit.grams),
      );
    }
    _focusMealEntry();
    await _loadDocumentedCountServing(
      food,
      authority,
      lookup,
      preferredCount:
          typedServing?.requiresAmount != true &&
              typedServing?.unit == FoodSearchServingUnit.piece
          ? typedServing?.amount ?? 1
          : null,
    );
  }

  Object _prepareFoodSelection(
    Food food, {
    ({double amount, String unit})? voicePortion,
    double? barcodeServingMl,
    FoodServingSearchIntent? typedServing,
  }) {
    final lookup = Object();
    final diaryVisit = ref.read(diaryDateVisitProvider);
    _updateState(() {
      selectedFood = food;
      selectedFoodVisit = diaryVisit;
      selectedFoodCountServing = null;
      countServingLookup = lookup;
      selectedVoiceDraftRevision = voicePortion == null
          ? null
          : voiceDraft.revision;
      if (voicePortion != null) {
        mealQuantityUnit = voicePortion.unit;
        quantity.text = voicePortion.amount.toString();
        return;
      }
      final initialQuantity = food.servingUnit == 'ml'
          ? barcodeServingMl ?? food.servingSize
          : food.servingSize;
      final labelPortion = _reviewFoodPortion(
        food,
        initialQuantity,
        unit: food.servingUnit,
      );
      final usesMass = labelPortion?.quantityInGrams ?? false;
      mealQuantityUnit = usesMass ? 'g' : food.servingUnit;
      if (typedServing != null) {
        final grams =
            typedServing.unit == FoodSearchServingUnit.grams && usesMass
            ? typedServing.amount
            : null;
        quantity.text = grams == null ? '' : _foodPortionInputText(grams);
        return;
      }
      quantity.text = _foodPortionInputText(
        usesMass ? labelPortion!.quantity : initialQuantity,
      );
    });
    return lookup;
  }

  Future<void> _loadDocumentedCountServing(
    Food food,
    FoodRuntimeSearchAuthority authority,
    Object lookup, {
    double? preferredCount,
  }) async {
    final serving = preferredCount == null
        ? await authority.documentedDiaryServingFor(food)
        : await authority.documentedCountServingFor(food);
    if (!mounted ||
        !identical(lookup, countServingLookup) ||
        selectedFood != food ||
        !identical(selectedFoodVisit, ref.read(diaryDateVisitProvider)) ||
        !identical(authority, ref.read(foodRuntimeSearchAuthorityProvider))) {
      return;
    }
    if (serving == null) {
      if (preferredCount != null) {
        _message(
          unsupportedSearchServingLabel(context, FoodSearchServingUnit.piece),
        );
      }
      return;
    }
    _updateState(() {
      selectedFoodCountServing = serving;
      if (preferredCount != null && quantity.text.isEmpty) {
        mealQuantityUnit = serving.measure.unit;
        quantity.text = _foodPortionInputText(preferredCount);
      }
    });
  }
}
