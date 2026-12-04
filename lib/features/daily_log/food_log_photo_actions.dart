part of 'food_log_page.dart';

extension _FoodLogPhotoActions on _FoodLogPageState {
  Future<FoodCameraPermissionResult> _foodCameraPermission({
    required bool Function() isCurrent,
    String? galleryLabel,
  }) => requestFoodCameraPermission(
    context,
    policy: ref.read(dailyLogRuntimePermissionPolicyProvider),
    isCurrent: isCurrent,
    galleryLabel: galleryLabel,
  );

  Future<void> _analyzeMealImage({
    bool directCamera = false,
    XFile? initialImage,
    DateTime? initialOccurredAt,
  }) async {
    if (mealPhotoRequestInFlight) return;
    final estimateDatabase = ref.read(databaseProvider);
    final estimateDay = ref.read(selectedLogDateProvider);
    final estimateMealType = mealType;
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final estimateVisit = MealVisionEstimateVisit.capture(
      database: estimateDatabase,
      isCurrentDatabase: () =>
          mounted &&
          identical(ref.read(databaseProvider), estimateDatabase) &&
          identical(ref.read(diaryDateVisitProvider), diaryVisit) &&
          mealType == estimateMealType,
    );
    if (const bool.fromEnvironment('BIL_GEMINI_PHOTO_ESTIMATES_V2') &&
        estimateVisit == null) {
      return;
    }
    mealPhotoRequestInFlight = true;
    try {
      await _analyzeMealImageWithSource(
        directCamera: directCamera,
        initialImage: initialImage,
        initialOccurredAt: initialOccurredAt,
        estimateVisit: estimateVisit,
        estimateDay: estimateDay,
        estimateMealType: estimateMealType,
      );
    } finally {
      estimateVisit?.dispose();
      mealPhotoRequestInFlight = false;
    }
  }

  Future<void> _analyzeMealImageWithSource({
    required bool directCamera,
    XFile? initialImage,
    DateTime? initialOccurredAt,
    MealVisionEstimateVisit? estimateVisit,
    required DateTime estimateDay,
    required String estimateMealType,
  }) async {
    // Leave the existing Log Food form mounted while checking access,
    // presenting camera/gallery and confirming a selected image.
    final visionCopy = MealVisionUiCopy.ofLocale(
      Localizations.localeOf(context),
    );
    late final bool hasVisionTokens;
    try {
      hasVisionTokens = await ref.read(aiBoostVisionAccessProvider.future);
    } on Object {
      if ((!mounted || estimateVisit?.current == false)) return;
      _updateState(() => mealImageBusy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(visionCopy.text('camera_failed'))));
      return;
    }
    if ((!mounted || estimateVisit?.current == false)) return;
    if (!hasVisionTokens) {
      try {
        await explainVisionAccess(context, ref);
      } finally {
        if (mounted) _updateState(() => mealImageBusy = false);
      }
      return;
    }
    final service = MealImageAnalysisService(
      requestedLocale: BilLocalePolicy.canonicalTag(
        Localizations.localeOf(context),
      ),
    );
    if (!service.configured) {
      try {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => BilPearlAlertDialog(
            title: Text(visionCopy.text('unavailable')),
            content: Text(
              const MealImageAnalysisException(
                MealImageAnalysisFailure.notConfigured,
              ).message(
                arabic:
                    BilLocalePolicy.canonicalTag(
                      Localizations.localeOf(context),
                    ) ==
                    'ar',
                languageCode: BilLocalePolicy.canonicalTag(
                  Localizations.localeOf(context),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(visionCopy.text('ok')),
              ),
            ],
          ),
        );
      } finally {
        if (mounted) _updateState(() => mealImageBusy = false);
      }
      return;
    }
    if (!mounted || estimateVisit == null || !estimateVisit.current) return;
    final consent = service.usesGeminiEstimates
        ? await ensureMealVisionEstimateConsent(
            context,
            isCurrent: () => estimateVisit.current,
          )
        : await ensureMealVisionConsent(context);
    if (!consent || !mounted || !estimateVisit.current) return;
    bool currentPhoto() => estimateVisit.current;
    XFile? image = initialImage;
    final clock = ref.read(dailyLogCalendarClockProvider);
    var occurredAt = initialOccurredAt;
    try {
      // Quick Add already captured before mounting this form.
      if (image == null) {
        final selectedSource = directCamera
            ? ImageSource.camera
            : await showBilPearlBottomSheet<ImageSource>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => const MealPhotoSourceChoices(),
              );
        if (selectedSource == null || !mounted || !currentPhoto()) return;
        var source = selectedSource;
        if (source == ImageSource.camera) {
          final access = await _foodCameraPermission(
            isCurrent: currentPhoto,
            galleryLabel: visionCopy.text('choose'),
          );
          if (!mounted ||
              !currentPhoto() ||
              access == FoodCameraPermissionResult.cancelled) {
            return;
          }
          if (access == FoodCameraPermissionResult.gallery) {
            source = ImageSource.gallery;
          }
        }
        image = await openMealPhotoDraft(
          context,
          source: source,
          isCurrent: currentPhoto,
          onPhotoSelected: (_) => occurredAt = clock().toUtc(),
        );
      }
      if (image == null || !mounted || !currentPhoto()) {
        return;
      }
      // The analysis indicator belongs to AI work AFTER image selection, not
      // to the photo source chooser or the camera/gallery permission flow.
      _updateState(() => mealImageBusy = true);
      final analysis = await service.analyzeForOwner(
        image,
        isCurrent: currentPhoto,
      );
      if (!mounted || !currentPhoto()) return;
      if (analysis.candidates.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(visionCopy.text('none'))));
        return;
      }
      if (analysis.schemaVersion == 2) {
        if (!mounted || !estimateVisit.current) return;
        List<SavedMealFoodSummary> estimateReceipt = [];
        final saved = await reviewGeminiVisionForDiary(
          context,
          analysis: analysis,
          visit: estimateVisit,
          day: estimateDay,
          mealType: estimateMealType,
          occurredAt: occurredAt,
          imagePath: image.path,
          onSaved: (items, rows) {
            final localeTag = BilLocalePolicy.canonicalTag(
              Localizations.localeOf(context),
            );
            estimateReceipt = [
              for (final (index, item) in items.indexed)
                SavedMealFoodSummary.fromMealItem(
                  item: rows.length == items.length ? rows[index] : null,
                  name: item.estimate.name,
                  portion:
                      '${formatNutritionPortionInput(item.amount)} ${FoodPresentationLocalizer.servingUnit(item.unit, localeTag)}',
                  sourceLabel: nutritionEntryText(
                    context,
                    'Photo estimate',
                    'تقدير الصورة',
                  ),
                ),
            ];
          },
        );
        if (saved && mounted && estimateVisit.current) {
          ref.invalidate(foodLogPopularFoodsProvider);
          ref.invalidate(dailyMealsProvider);
          _showSavedMealReceipt(
            date: estimateDay,
            mealType: estimateMealType,
            items: estimateReceipt,
          );
          if (_tourVisible) await _dismissFoodTour(completed: true);
          if (mounted && estimateVisit.current) {
            await FirstMealCelebration.showIfPending(
              context,
              ref.read(preferencesRepositoryProvider),
            );
          }
        }
        return;
      }
      final selections = await showMealImageReviewDialog(
        context,
        analysis: analysis,
        imagePath: image.path,
        mealType: estimateMealType,
        photographedAt: occurredAt?.toLocal() ?? clock(),
        lifetime: estimateVisit.lifetime,
      );
      if (selections == null ||
          selections.isEmpty ||
          !mounted ||
          !currentPhoto()) {
        return;
      }
      final confirmed =
          <
            ({
              Food food,
              double quantity,
              bool quantityInGrams,
              String portionLabel,
            })
          >[];
      for (final selection in selections) {
        final authority = ref.read(foodRuntimeSearchAuthorityProvider);
        final exactId = selection.candidate.verifiedFoodRecordId;
        final exact = exactId == null
            ? null
            : await authority.findExact(exactId);
        final requiresExact =
            selection.candidate.nutritionResolution ==
            MealNutritionResolution.verifiedFoodRecord;
        final foods = requiresExact
            ? exact != null && exact.verified
                  ? <Food>[exact]
                  : const <Food>[]
            : (await authority.search(
                selection.candidate.name,
                limit: 10,
              )).where((food) => food.verified).toList(growable: false);
        if (!mounted || !currentPhoto()) return;
        if (foods.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${selection.candidate.name}: ${visionCopy.text('no_match')}',
              ),
            ),
          );
          continue;
        }
        final reviewed = await showReviewedVisionFoodMatchDialog(
          context,
          recognizedName: selection.candidate.name,
          foods: foods,
          reviewedAmount: selection.amount,
          reviewedUnit: selection.unit,
          lifetime: estimateVisit.lifetime,
          imagePath: image.path,
        );
        if (!mounted || !currentPhoto()) return;
        if (reviewed == null) {
          continue;
        }
        final portion = mealImageReviewedQuantity(
          amount: reviewed.amount,
          unit: reviewed.unit,
          servingSize: reviewed.food.servingSize,
          servingUnit: reviewed.food.servingUnit,
        );
        if (portion == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${selection.candidate.name}: ${visionCopy.text('unit_mismatch')} '
                '(${reviewed.food.servingUnit})',
              ),
            ),
          );
          continue;
        }
        confirmed.add((
          food: reviewed.food,
          quantity: portion.quantity,
          quantityInGrams: portion.quantityInGrams,
          portionLabel:
              '${formatNutritionPortionInput(reviewed.amount)} ${reviewed.unit}',
        ));
      }
      if (confirmed.isEmpty || !mounted || !currentPhoto()) {
        return;
      }
      final repository = ref.read(mealRepositoryProvider);
      final foodRepository = ref.read(foodRepositoryProvider);
      final evidence = await captureSelectedDiaryDayEvidence(
        ref,
        diaryDate: estimateDay,
        occurredAt: occurredAt ?? clock(),
      );
      if (!mounted || !currentPhoto()) return;
      final mealId = await repository.addReviewedVisionItemsAtomically(
        date: estimateDay,
        occurredAt: occurredAt,
        mealType: estimateMealType,
        visionRequestId: analysis.requestId,
        isCurrent: currentPhoto,
        dayEvidence: evidence,
        items: [
          for (final item in confirmed)
            (
              foodId: item.food.id,
              quantity: item.quantity,
              quantityInGrams: item.quantityInGrams,
            ),
        ],
      );
      for (final item in confirmed) {
        if (!mounted || !currentPhoto()) return;
        try {
          await foodRepository.recordRecent(item.food.id);
        } on Object {
          // The diary write is authoritative; recency is best effort.
        }
      }
      if (!mounted || !currentPhoto()) return;
      ref.invalidate(foodLogPopularFoodsProvider);
      ref.invalidate(dailyMealsProvider);
      final savedItems = await readSavedMealReceiptItems(
        repository,
        mealId,
        expectedCount: confirmed.length,
      );
      if (mounted &&
          currentPhoto() &&
          identical(repository, ref.read(mealRepositoryProvider))) {
        final localeTag = BilLocalePolicy.canonicalTag(
          Localizations.localeOf(context),
        );
        _showSavedMealReceipt(
          date: estimateDay,
          mealType: estimateMealType,
          highlightedFoodIds: [for (final item in confirmed) item.food.id],
          items: [
            for (final (index, item) in confirmed.indexed)
              SavedMealFoodSummary.fromMealItem(
                item: savedItems[index]?.foodId == item.food.id
                    ? savedItems[index]
                    : null,
                name: FoodPresentationLocalizer.foodName(
                  name: item.food.name,
                  arabicName: item.food.arabicName,
                  localeTag: localeTag,
                  isCustom: item.food.isCustom,
                  source: item.food.source,
                ),
                portion: item.portionLabel,
              ),
          ],
        );
      }
      // Show the same one-time first-food celebration after a fully reviewed,
      // atomic photo log. A cancelled or rejected image never reaches here.
      if (!mounted || !currentPhoto()) return;
      if (_tourVisible) await _dismissFoodTour(completed: true);
      if (!mounted || !currentPhoto()) return;
      await FirstMealCelebration.showIfPending(
        context,
        ref.read(preferencesRepositoryProvider),
      );
    } on MealImageAnalysisException catch (error) {
      if (!mounted || !currentPhoto()) return;
      if (error.failure == MealImageAnalysisFailure.boostRequired) {
        ref.invalidate(aiVisionCreditStateProvider);
        ref.invalidate(aiBoostVisionAccessProvider);
        await explainVisionAccess(context, ref);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message(
              arabic:
                  BilLocalePolicy.canonicalTag(
                    Localizations.localeOf(context),
                  ) ==
                  'ar',
              languageCode: BilLocalePolicy.canonicalTag(
                Localizations.localeOf(context),
              ),
            ),
          ),
        ),
      );
    } on Object {
      if (!mounted || !currentPhoto()) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(visionCopy.text('camera_failed'))));
    } finally {
      if (mounted) {
        _updateState(() => mealImageBusy = false);
        ref.invalidate(aiVisionCreditStateProvider);
        ref.invalidate(aiBoostVisionAccessProvider);
      }
    }
  }
}
