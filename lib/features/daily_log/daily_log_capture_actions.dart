part of 'daily_log_page.dart';

extension _DailyLogCaptureActions on _DailyLogPageState {
  void _initializeEntryCapture() {
    if (widget.initialMealType case final type? when isDiaryMealSlotId(type)) {
      mealType = type;
    }
    if (widget.focusMealEntry) {
      mealSearchActive = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusMealEntry();
      });
    }
    if (widget.initialAction != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _applyInitialAction(),
      );
    }
  }

  void _updateEntryCapture(DailyLogPage oldWidget) {
    final actionChanged = oldWidget.initialAction != widget.initialAction;
    if (!oldWidget.focusMealEntry && widget.focusMealEntry) {
      mealFocusApplied = false;
      mealSearchActive = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusMealEntry();
      });
    }
    if (widget.initialAction != null && actionChanged) {
      initialActionApplied = false;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _applyInitialAction(),
      );
    }
  }

  Future<FoodCameraPermissionResult> _foodCameraPermission({
    required bool Function() isCurrent,
    String? galleryLabel,
  }) => requestFoodCameraPermission(
    context,
    policy: ref.read(dailyLogRuntimePermissionPolicyProvider),
    isCurrent: isCurrent,
    galleryLabel: galleryLabel,
  );

  Future<void> _resolveBarcode(
    String rawBarcode, {
    required bool Function() isCurrent,
  }) async {
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final customFoodRepository = ref.read(foodRepositoryProvider);
    final outcome = await authority.lookupBarcodeJourney(rawBarcode);
    if (!mounted || !isCurrent()) return;
    final reviewed = await showDiaryBarcodeLookupReview(
      context,
      outcome: outcome,
      isCurrent: isCurrent,
      customFoodRepository: customFoodRepository,
    );
    if (reviewed == null || !isCurrent()) return;

    voiceDraft.invalidate();
    pendingResultReturn = null;
    selectedResultOffset = 0;
    final lookup = _prepareFoodSelection(
      reviewed,
      barcodeServingMl: outcome.volume?.servingMl,
    );
    foodSearch.text = reviewed.name;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isCurrent() && identical(lookup, countServingLookup)) {
        _focusMealEntry();
      }
    });
    await _loadDocumentedCountServing(reviewed, authority, lookup);
  }

  Future<void> _scanBarcode() async {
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

    if (!await requestPremiumBarcodeAccess(context, ref) || !current()) return;
    final camera = await _foodCameraPermission(isCurrent: current);
    if (camera != FoodCameraPermissionResult.camera || !mounted || !current()) {
      return;
    }
    final barcode = await ref.read(dailyLogBarcodeScannerLauncherProvider)(
      context,
    );
    if (barcode != null && current()) {
      await _resolveBarcode(barcode, isCurrent: current);
    }
  }

  Future<void> _captureMealPhrase({bool typed = false}) async {
    if (mealPhraseBusy) return;
    mealPhraseBusy = true;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final voiceRevision = voiceDraft.beginCapture();
    final date = ref.read(selectedLogDateProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final destination = mealType;
    final repository = ref.read(mealRepositoryProvider);
    var committedItems = <SavedMealFoodSummary>[];
    final localeTag = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    bool current() =>
        mounted &&
        voiceDraft.isCurrent(voiceRevision) &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        identical(repository, ref.read(mealRepositoryProvider)) &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        date == ref.read(selectedLogDateProvider) &&
        destination == mealType;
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
        committedItems = [
          for (final item in items)
            _savedFoodSummary(
              item.food,
              portion:
                  '${formatNutritionPortionInput(item.amount)} ${FoodPresentationLocalizer.servingUnit(item.unit, localeTag)}',
              item: item.committedItem,
            ),
        ];
      },
    );
    try {
      var useTyped = typed;
      String? typedDraft;
      final result = typed
          ? null
          : await MealVoiceInputService(SpeechToText()).capture(
              context: context,
              // Keep the script and region for on-device recognition.
              localeId: BilLocalePolicy.canonicalTag(
                Localizations.localeOf(context),
              ),
              arabic: _arabic,
              onUnavailable: (draft) {
                useTyped = true;
                typedDraft = draft;
              },
            );
      if (!mounted || !current()) return;
      if (useTyped || result?.hasMealReview == true) {
        final saved = useTyped
            ? await showTypedMealReview(
                context,
                initialText: typedDraft ?? foodSearch.text,
                isCurrent: current,
                review: review,
              )
            : await review(result!);
        if (saved && mounted && current()) {
          if (useTyped && foodSearch.isAttached && foodSearch.isOpen) {
            foodSearch.closeView(null);
          }
          ref.invalidate(selectedDailyLedgerProvider);
          ref.invalidate(dailyMealsProvider);
          _showSavedMealReceipt(
            date: date,
            mealType: destination,
            items: committedItems,
          );
          await FirstMealCelebration.showIfPending(
            context,
            ref.read(preferencesRepositoryProvider),
            ownerIsCurrent: current,
          );
        }
        return;
      }
      if (result == null || result.foodQuery.isEmpty) return;

      foodSearch.text = result.foodQuery;
      voiceDraft.accept(voiceRevision, result);
      _updateState(() {
        selectedFood = null;
        mealSearchActive = true;
      });
      // Spoken food queries enter the very same inline search as typing.
      _openFoodSearchAfterBuild();
    } finally {
      mealPhraseBusy = false;
    }
  }

  Future<void> _analyzeMealImage({
    bool recoveredOnly = false,
    bool directCamera = false,
  }) async {
    if (mealImageBusy) return;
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
    _updateState(() => mealImageBusy = true);
    try {
      final visionCopy = MealVisionUiCopy.ofLocale(
        Localizations.localeOf(context),
      );
      final hasVisionTokens = await ref.read(
        aiBoostVisionAccessProvider.future,
      );
      if ((!mounted || estimateVisit?.current == false)) return;
      if (!hasVisionTokens) {
        await explainVisionAccess(context, ref);
        return;
      }
      final service = MealImageAnalysisService(
        requestedLocale: Localizations.localeOf(context).languageCode,
      );
      if (!service.configured) {
        await showDialog<void>(
          context: context,
          builder: (context) => BilPearlAlertDialog(
            title: Text(visionCopy.text('unavailable')),
            content: Text(
              const MealImageAnalysisException(
                MealImageAnalysisFailure.notConfigured,
              ).message(
                arabic: _arabic,
                languageCode: Localizations.localeOf(context).languageCode,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(visionCopy.text('ok')),
              ),
            ],
          ),
        );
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
      XFile? image;
      try {
        if (recoveredOnly) {
          // Startup already verified the owner and paid Vision access. Take
          // only the Android result; a stale one-shot route must never open a
          // new picker after the file has been consumed or rejected.
          image = await BilRecoverableImagePicker.instance.takeRecoveredImage(
            BilImagePickerPurpose.mealPhoto,
          );
        } else {
          final selectedSource = directCamera
              ? ImageSource.camera
              : await showBilModalBottomSheet<ImageSource>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => const MealPhotoSourceChoices(),
                );
          if (selectedSource == null || !mounted || !currentPhoto()) return;
          var imageSource = selectedSource;
          if (imageSource == ImageSource.camera) {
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
              imageSource = ImageSource.gallery;
            }
          }
          image = await openMealPhotoDraft(
            context,
            source: imageSource,
            isCurrent: currentPhoto,
          );
        }
      } catch (_) {
        if (!mounted || !currentPhoto()) return;
        _message(visionCopy.text('camera_failed'));
        return;
      }
      if (image == null || !mounted || !currentPhoto()) {
        return;
      }
      try {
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
          var estimateReceipt = <SavedMealFoodSummary>[];
          final saved = await reviewGeminiVisionForDiary(
            context,
            analysis: analysis,
            visit: estimateVisit,
            day: estimateDay,
            mealType: estimateMealType,
            imagePath: image.path,
            beforeSave: _ensureDiaryOpen,
            onSaved: (items, rows) {
              estimateReceipt = [
                for (final (index, item) in items.indexed)
                  _geminiEstimateSummary(
                    item,
                    rows.length == items.length ? rows[index] : null,
                  ),
              ];
            },
          );
          if (saved && mounted && estimateVisit.current) {
            ref.invalidate(selectedDailyLedgerProvider);
            ref.invalidate(dailyMealsProvider);
            _showSavedMealReceipt(
              date: estimateDay,
              mealType: estimateMealType,
              items: estimateReceipt,
            );
          }
          return;
        }
        final selections = await showMealImageReviewDialog(
          context,
          analysis: analysis,
          imagePath: image.path,
          mealType: estimateMealType,
          photographedAt: DateTime.now(),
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
            foodSearch.text = selection.candidate.name;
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
          if (reviewed != null) {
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
                    '${selection.candidate.name}: '
                    '${visionCopy.text('unit_mismatch')} '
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
        }
        if (confirmed.isEmpty || !currentPhoto()) return;
        if (!await _ensureDiaryOpen() || !currentPhoto()) return;
        final repository = ref.read(mealRepositoryProvider);
        final foodRepository = ref.read(foodRepositoryProvider);
        final evidence = await captureSelectedDiaryDayEvidence(
          ref,
          diaryDate: estimateDay,
          occurredAt: ref.read(dailyLogCalendarClockProvider)(),
        );
        if (!mounted || !currentPhoto()) return;
        final mealId = await repository.addReviewedVisionItemsAtomically(
          date: estimateDay,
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
            // The atomic diary commit already succeeded. Recency is a
            // best-effort ranking signal and must never make a saved meal look
            // like a failed operation that the user should repeat.
          }
        }
        if (!mounted || !currentPhoto()) return;
        ref.invalidate(selectedDailyLedgerProvider);
        ref.invalidate(dailyMealsProvider);
        final savedItems = await readSavedMealReceiptItems(
          repository,
          mealId,
          expectedCount: confirmed.length,
        );
        if (!mounted || !currentPhoto()) return;
        _showSavedMealReceipt(
          date: estimateDay,
          mealType: estimateMealType,
          items: [
            for (final (index, item) in confirmed.indexed)
              _savedFoodSummary(
                item.food,
                portion: item.portionLabel,
                item: savedItems[index]?.foodId == item.food.id
                    ? savedItems[index]
                    : null,
              ),
          ],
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
                arabic: _arabic,
                languageCode: Localizations.localeOf(context).languageCode,
              ),
            ),
          ),
        );
      } catch (_) {
        if (!mounted || !currentPhoto()) return;
        const failure = MealImageAnalysisException(
          MealImageAnalysisFailure.serviceUnavailable,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failure.message(
                arabic: _arabic,
                languageCode: Localizations.localeOf(context).languageCode,
              ),
            ),
          ),
        );
      }
    } finally {
      estimateVisit?.dispose();
      if (mounted) {
        ref.invalidate(aiVisionCreditStateProvider);
        ref.invalidate(aiBoostVisionAccessProvider);
        _updateState(() => mealImageBusy = false);
      }
    }
  }
}
