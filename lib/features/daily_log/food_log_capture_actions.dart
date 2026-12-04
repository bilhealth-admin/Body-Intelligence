part of 'food_log_page.dart';

extension _FoodLogCaptureActions on _FoodLogPageState {
  Future<bool> _scanBarcode() async {
    if (barcodeBusy) return true;
    barcodeBusy = true;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final repository = ref.read(mealRepositoryProvider);
    final customFoodRepository = ref.read(foodRepositoryProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final date = ref.read(selectedLogDateProvider);
    final destination = mealType;
    bool current() =>
        mounted &&
        identical(repository, ref.read(mealRepositoryProvider)) &&
        identical(customFoodRepository, ref.read(foodRepositoryProvider)) &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        date == ref.read(selectedLogDateProvider) &&
        destination == mealType;
    try {
      if (!await requestPremiumBarcodeAccess(context, ref) || !current()) {
        return false;
      }
      final camera = await _foodCameraPermission(isCurrent: current);
      if (camera != FoodCameraPermissionResult.camera ||
          !mounted ||
          !current()) {
        return false;
      }
      final barcode = await ref.read(dailyLogBarcodeScannerLauncherProvider)(
        context,
      );
      if (barcode == null || !current()) return false;
      final outcome = await authority.lookupBarcodeJourney(barcode);
      if (!mounted || !current()) return true;
      final reviewed = await showDiaryBarcodeLookupReview(
        context,
        outcome: outcome,
        isCurrent: current,
        customFoodRepository: customFoodRepository,
      );
      if (reviewed != null && mounted && current()) {
        voiceDraft.invalidate();
        await _addFood(
          context,
          reviewed,
          barcodeServingMl: outcome.volume?.servingMl,
        );
      }
      return true;
    } finally {
      barcodeBusy = false;
    }
  }

  Future<bool> _captureMealPhrase({bool typed = false}) async {
    if (mealPhraseBusy) return true;
    mealPhraseBusy = true;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final voiceRevision = voiceDraft.beginCapture();
    final date = ref.read(selectedLogDateProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final destination = mealType;
    final repository = ref.read(mealRepositoryProvider);
    bool current() =>
        mounted &&
        voiceDraft.isCurrent(voiceRevision) &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        identical(repository, ref.read(mealRepositoryProvider)) &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        date == ref.read(selectedLogDateProvider) &&
        destination == mealType;
    List<SavedMealFoodSummary> committedVoiceReceipt = [];
    var committedVoiceFoodIds = <int>[];
    Future<bool> review(MealVoiceCandidate result) => showVoiceMealReview(
      context,
      candidate: result,
      date: date,
      mealType: destination,
      repository: repository,
      isCurrent: current,
      captureDayEvidence: () => captureSelectedDiaryDayEvidence(
        ref,
        diaryDate: date,
        occurredAt: ref.read(dailyLogCalendarClockProvider)(),
      ),
      onCommitted: (items) {
        committedVoiceFoodIds = [for (final item in items) item.food.id];
        final localeTag = BilLocalePolicy.canonicalTag(
          Localizations.localeOf(context),
        );
        committedVoiceReceipt = [
          for (final item in items)
            SavedMealFoodSummary.fromMealItem(
              item: item.committedItem,
              name: FoodPresentationLocalizer.foodName(
                name: item.food.name,
                arabicName: item.food.arabicName,
                localeTag: localeTag,
                isCustom: item.food.isCustom,
                source: item.food.source,
              ),
              portion:
                  '${formatNutritionPortionInput(item.amount)} ${FoodPresentationLocalizer.servingUnit(item.unit, localeTag)}',
            ),
        ];
      },
    );
    try {
      var useTyped = typed;
      String? typedDraft;
      final localeTag = BilLocalePolicy.canonicalTag(
        Localizations.localeOf(context),
      );
      final result = typed
          ? null
          : await MealVoiceInputService(SpeechToText()).capture(
              context: context,
              localeId: localeTag,
              arabic: localeTag == 'ar',
              onUnavailable: (draft) {
                useTyped = true;
                typedDraft = draft;
              },
            );
      if (!mounted || !current()) return false;
      if (useTyped || result?.hasMealReview == true) {
        final saved = useTyped
            ? await showTypedMealReview(
                context,
                initialText: typedDraft ?? search.text,
                isCurrent: current,
                review: review,
              )
            : await review(result!);
        if (saved && mounted && current()) {
          ref.invalidate(dailyMealsProvider);
          if (useTyped) ref.invalidate(selectedDailyLedgerProvider);
          _showSavedMealReceipt(
            date: date,
            mealType: destination,
            items: committedVoiceReceipt,
            highlightedFoodIds: committedVoiceFoodIds,
          );
          if (_tourVisible) await _dismissFoodTour(completed: true);
          if (mounted && current()) {
            await FirstMealCelebration.showIfPending(
              context,
              ref.read(preferencesRepositoryProvider),
              ownerIsCurrent: current,
            );
          }
        }
        return !useTyped || saved;
      }
      if (result == null || result.foodQuery.trim().isEmpty) return false;

      search.text = result.foodQuery.trim();
      voiceDraft.accept(voiceRevision, result);
      _scheduleSearch(search.text);
      return true;
    } finally {
      mealPhraseBusy = false;
    }
  }
}
