part of 'food_log_page.dart';

extension _FoodLogActions on _FoodLogPageState {
  Future<void> _addPreviewFood(
    BuildContext context,
    NutritionPickerSearchRow row, {
    required bool quick,
  }) async {
    if (_openingPreview != null) return;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final date = ref.read(selectedLogDateProvider);
    final destination = mealType;
    final generation = _searchGeneration;
    final voiceRevision = voiceDraft.revision;
    final pending = (id: row.id, token: Object());
    _updateState(() => _openingPreview = pending);
    bool ownsSelection() => identical(_openingPreview?.token, pending.token);
    bool current() =>
        mounted &&
        context.mounted &&
        ownsSelection() &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        date == ref.read(selectedLogDateProvider) &&
        destination == mealType &&
        generation == _searchGeneration &&
        voiceRevision == voiceDraft.revision &&
        (ModalRoute.of(context)?.isCurrent ?? true);

    try {
      final food = await authority.resolvePickerRow(row, isCurrent: current);
      if (!context.mounted || !current()) return;
      if (food == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t(context, 'Could not add food'))),
        );
        return;
      }
      _updateState(() => _openedPreviewFoods[row.id] = food);
      await _addFood(context, food, quick: quick);
    } finally {
      if (mounted && ownsSelection()) {
        _updateState(() => _openingPreview = null);
      }
    }
  }

  Future<void> _addFood(
    BuildContext context,
    Food food, {
    double? barcodeServingMl,
    bool quick = false,
  }) async {
    if (!addingFoodIds.add(food.id)) return;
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
    final voiceRevision = voiceDraft.revision;
    final initialQuantity = food.servingUnit == 'ml'
        ? barcodeServingMl ?? food.servingSize
        : food.servingSize;
    final quickEntry =
        quick &&
        !_tourVisible &&
        voicePortion == null &&
        initialQuantity.isFinite &&
        initialQuantity > 0 &&
        initialQuantity <= 100000;
    bool ownerIsCurrent() =>
        mounted &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        identical(meals, ref.read(mealRepositoryProvider)) &&
        identical(preferences, ref.read(preferencesRepositoryProvider));
    try {
      if (basket.busy) return;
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
          : await ref
                .read(foodRuntimeSearchAuthorityProvider)
                .documentedCountServingFor(food);
      if (!context.mounted ||
          !ownerIsCurrent() ||
          date != ref.read(selectedLogDateProvider) ||
          requestedMeal != mealType) {
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      final errorCopy = _t(context, 'Could not add food');
      final servingUnit = voicePortion?.unit ?? food.servingUnit;
      final massUnit = voicePortion == null
          ? null
          : FoodUnitEngine.tryParse(voicePortion.unit);
      var enteredQuantity = (voicePortion?.amount ?? initialQuantity)
          .toString();
      var showQuantityGuide = _tourVisible && !multiAdd;
      var quantityEdited = false;
      var dialogSubmitted = false;
      var usesCount = false;
      String? quantityError;
      double committedAmount(double amount, {required bool counted}) => counted
          ? amount * countServing!.measure.grams
          : massUnit == null
          ? amount
          : FoodUnitEngine.toGrams(amount, massUnit);
      final review = quickEntry
          ? (amount: initialQuantity, counted: false)
          : await _showServingReview<({double amount, bool counted})>(
              context: context,
              diaryVisit: diaryVisit,
              builder: (dialogContext) => StatefulBuilder(
                builder: (dialogContext, refreshDialog) {
                  final quantityGuide = showQuantityGuide && !quantityEdited
                      ? FirstUseContextCoachmark(
                          key: const Key('food-log-quantity-guide'),
                          compact: true,
                          title: _foodTourText(
                            dialogContext,
                            en: 'Make it accurate',
                            ar: 'خلّي الكمية دقيقة',
                            fr: 'Soyez précis',
                            es: 'Ajusta la cantidad',
                            tr: 'Miktarı doğru gir',
                          ),
                          message: _foodTourText(
                            dialogContext,
                            en: 'Adjust the serving size, then confirm below. No food is saved until you press Add.',
                            ar: 'عدّل حجم الحصة ثم أكّد بالأسفل. لن نحفظ شيئًا قبل الضغط على إضافة.',
                            fr: 'Ajustez la portion et confirmez avec Ajouter.',
                            es: 'Ajusta la porción y confirma con Añadir.',
                            tr: 'Porsiyonu ayarla ve Ekle ile onayla.',
                          ),
                          icon: Icons.scale_rounded,
                          accent: const Color(0xFFFFDB95),
                          onSkip: () {
                            refreshDialog(() => showQuantityGuide = false);
                            _dismissFoodTour();
                          },
                          skipKey: const Key('food-log-quantity-guide-skip'),
                        )
                      : null;
                  final saveGuide = showQuantityGuide && quantityEdited
                      ? FirstUseContextCoachmark(
                          key: const Key('food-log-save-guide'),
                          compact: true,
                          title: _foodTourText(
                            dialogContext,
                            en: 'Ready to save?',
                            ar: 'جاهز لحفظ وجبتك؟',
                            fr: 'Prêt à enregistrer ?',
                            es: '¿Listo para guardar?',
                            tr: 'Kaydetmeye hazır mısın?',
                          ),
                          message: _foodTourText(
                            dialogContext,
                            en: 'Review your portion, then tap Add. Your meal is saved only after confirmation.',
                            ar: 'راجع الكمية ثم اضغط إضافة. نحفظ وجبتك بعد تأكيدك فقط.',
                            fr: 'Vérifiez la portion, puis appuyez sur Ajouter.',
                            es: 'Revisa la porción y pulsa Añadir.',
                            tr: 'Porsiyonu kontrol et ve Ekle’ye dokun.',
                          ),
                          icon: Icons.check_circle_outline_rounded,
                          onSkip: () {
                            refreshDialog(() => showQuantityGuide = false);
                            _dismissFoodTour();
                          },
                          skipKey: const Key('food-log-save-guide-skip'),
                        )
                      : null;
                  return BilPearlAlertDialog(
                    title: Text(_t(dialogContext, 'Choose a serving')),
                    content: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (countServing != null)
                            DropdownButtonFormField<bool>(
                              key: const Key('food-log-serving-unit-field'),
                              initialValue: false,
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
                                autofocus: !showQuantityGuide,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText: usesCount
                                      ? nutritionEntryText(
                                          dialogContext,
                                          'Date count',
                                          'عدد الحبات',
                                        )
                                      : '$servingUnit ${_t(dialogContext, 'Quantity')}',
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
                            if (value == null ||
                                value <= 0 ||
                                value > 100000 ||
                                (usesCount && value < .001) ||
                                committedAmount(value, counted: usesCount) >
                                    100000) {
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
      if (!mounted || review == null) return;
      if (!ownerIsCurrent() ||
          date != ref.read(selectedLogDateProvider) ||
          requestedMeal != mealType ||
          (voicePortion != null && !voiceDraft.isCurrent(voiceRevision))) {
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
              date != ref.read(selectedLogDateProvider) ||
              requestedMeal != mealType ||
              (voicePortion != null && !voiceDraft.isCurrent(voiceRevision))) {
            return;
          }
          basket.add(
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
          voiceDraft.invalidate();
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
        savedItem = await meals.addReviewedFoodAtomically(
          date: date,
          mealType: requestedMeal,
          foodId: food.id,
          quantity: committedAmount(review.amount, counted: review.counted),
          quantityInGrams: massUnit != null || review.counted,
          documentedCount: review.counted
              ? (serving: countServing!, count: review.amount)
              : null,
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
      unawaited(_recordFoodLogRecent(foods, food.id));
      if (!ownerIsCurrent() ||
          !context.mounted ||
          date != ref.read(selectedLogDateProvider) ||
          requestedMeal != mealType) {
        return;
      }
      ref.invalidate(dailyMealsProvider);
      final locale = Localizations.localeOf(context);
      final localeTag = BilLocalePolicy.canonicalTag(locale);
      _showSavedMealReceipt(
        date: date,
        mealType: requestedMeal,
        highlightedFoodIds: [food.id],
        inlineOnly: quickEntry,
        items: [
          SavedMealFoodSummary.fromMealItem(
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
          ),
        ],
      );
      if (quickEntry) {
        if (ModalRoute.of(context)?.isCurrent ?? true) {
          messenger
            ..removeCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                key: const Key('food-log-inline-confirmation'),
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 2),
                content: Text(_t(context, 'Added to diary')),
              ),
            );
        }
        return;
      }
      if (_tourVisible) {
        await _dismissFoodTour(completed: true);
      }
      if (!context.mounted) return;
      await FirstMealCelebration.showIfPending(
        context,
        preferences,
        ownerIsCurrent: ownerIsCurrent,
        targetContext: _foodTargets[food.id]?.currentContext,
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

  Future<T?> _showServingReview<T>({
    required BuildContext context,
    required Object diaryVisit,
    required WidgetBuilder builder,
  }) async {
    // Food Log can sit inside a nested navigator beneath this root dialog.
    _updateState(() => _activeServingReviews++);
    try {
      return await showDialog<T>(
        context: context,
        builder: (context) => Consumer(
          builder: (context, ref, child) {
            if (identical(diaryVisit, ref.watch(diaryDateVisitProvider))) {
              return child!;
            }
            final route = ModalRoute.of(context);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (route != null && route.isActive) {
                route.navigator?.removeRoute(route);
              }
            });
            return const SizedBox.shrink();
          },
          child: Builder(builder: builder),
        ),
      );
    } finally {
      if (mounted) _updateState(() => _activeServingReviews--);
    }
  }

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
    final destination = mealType;
    final repository = ref.read(mealRepositoryProvider);
    bool current() =>
        mounted &&
        voiceDraft.isCurrent(voiceRevision) &&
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

  Future<FoodCameraPermissionResult> _foodCameraPermission({
    required bool Function() isCurrent,
    String? galleryLabel,
  }) => requestFoodCameraPermission(
    context,
    policy: ref.read(dailyLogRuntimePermissionPolicyProvider),
    isCurrent: isCurrent,
    galleryLabel: galleryLabel,
  );
}
