part of 'daily_log_page.dart';

bool dailyLogShouldExportNutritionSample({
  required DateTime selectedDate,
  required DateTime now,
}) => !DateUtils.dateOnly(selectedDate).isAfter(DateUtils.dateOnly(now));

extension _DailyLogMutationActions on _DailyLogPageState {
  Future<void> _save() async {
    if (logSaving || mealSaving) return;
    final date = ref.read(selectedLogDateProvider);
    final repository = ref.read(dailyLogRepositoryProvider);
    bool current() =>
        mounted &&
        identical(ref.read(dailyLogRepositoryProvider), repository) &&
        DateUtils.isSameDay(ref.read(selectedLogDateProvider), date);
    _updateState(() => logSaving = true);
    try {
      final existing = await repository.getForDay(date);
      final ledger = await repository.readLedger(date);
      if (!current()) return;
      final exerciseNotesWereEdited =
          exerciseNotesDraftDate != null &&
          DateUtils.isSameDay(exerciseNotesDraftDate, date);
      final nextExerciseNotes = exerciseNotesWereEdited
          ? DailyExerciseNotesCodec.decode(
              existing?.exerciseNotes,
            ).compose(manualText: exerciseNotes.text)
          : existing?.exerciseNotes;
      // The exercise field is an explicit draft. Preserve the repository value
      // when it was not touched, and merge edits with structured workout rows
      // instead of replacing them with the text controller.
      // Save/Done acknowledges this day. It does not implicitly reopen it.
      if (ledger.state == DayLifecycleState.closed && exerciseNotesWereEdited) {
        if (mounted && current()) {
          _message(
            _tr(
              'Reopen the completed diary before making changes.',
              'أعد فتح اليوميات المكتملة قبل إجراء تغييرات.',
            ),
          );
        }
        return;
      }
      if (ledger.state != DayLifecycleState.closed) {
        await repository.saveNotesAtomically(
          date: date,
          expectedNotes: existing?.notes,
          expectedExerciseNotes: existing?.exerciseNotes,
          notes: existing?.notes,
          exerciseNotes: nextExerciseNotes,
        );
        if (!current()) return;
        final committed = await repository.getForDay(date);
        if (!current()) return;
        if (committed == null ||
            committed.notes != existing?.notes ||
            committed.exerciseNotes != nextExerciseNotes) {
          throw StateError('diary_save_readback_mismatch');
        }
        if (exerciseNotesWereEdited &&
            DateUtils.isSameDay(exerciseNotesDraftDate, date)) {
          exerciseNotesDraftDate = null;
        }
      }
      if (!mounted || !current()) return;
      ref.invalidate(selectedDailyLedgerProvider);
      ref.invalidate(selectedDailyLogProvider);
      context.go('/dashboard');
    } on Object {
      if (current()) {
        _message(
          _tr(
            'Could not confirm the save. Your saved entries are unchanged; retry.',
            'تعذر تأكيد الحفظ. بقيت مدخلاتك المحفوظة كما هي؛ أعد المحاولة.',
          ),
        );
      }
    } finally {
      if (mounted) _updateState(() => logSaving = false);
    }
  }

  Future<void> _saveMeal() async {
    if (mealSaving ||
        !writableDiaryMealSlotIds(
          ref.read(diaryMealSlotsProvider),
        ).contains(mealType)) {
      return;
    }
    final food = selectedFood;
    final diaryVisit = selectedFoodVisit;
    if (food == null ||
        !identical(diaryVisit, ref.read(diaryDateVisitProvider))) {
      return;
    }
    final amount = _parseDiaryPortion(quantity.text);
    final portion = _reviewFoodPortion(food, amount);
    if (portion == null) {
      _message(_tr('Enter a valid quantity.', 'أدخل كمية صالحة.'));
      return;
    }
    final committedMealType = mealType;
    final committedDate = ref.read(selectedLogDateProvider);
    final meals = ref.read(mealRepositoryProvider);
    final foods = ref.read(foodRepositoryProvider);
    final voiceRevision = selectedVoiceDraftRevision;
    final countServing = selectedFoodCountServing;
    final documentedCount =
        countServing != null && mealQuantityUnit == countServing.measure.unit
        ? (serving: countServing, count: amount!)
        : null;
    if (voiceRevision != null && !voiceDraft.isCurrent(voiceRevision)) return;
    bool currentOwner() =>
        mounted && identical(meals, ref.read(mealRepositoryProvider));
    bool currentDiary() =>
        currentOwner() &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        DateUtils.isSameDay(committedDate, ref.read(selectedLogDateProvider)) &&
        committedMealType == mealType;
    _updateState(() => mealSaving = true);
    try {
      if (!await _ensureDiaryOpen() ||
          !currentDiary() ||
          (voiceRevision != null && !voiceDraft.isCurrent(voiceRevision))) {
        return;
      }
      final dayEvidence = await captureSelectedDiaryDayEvidence(
        ref,
        diaryDate: committedDate,
        occurredAt: ref.read(dailyLogCalendarClockProvider)(),
      );
      if (!currentDiary() ||
          (voiceRevision != null && !voiceDraft.isCurrent(voiceRevision))) {
        return;
      }
      final mealId = await meals.addReviewedMealItemsAtomically(
        date: committedDate,
        mealType: committedMealType,
        items: [(foodId: food.id, quantity: portion.quantity)],
        quantitiesInGrams: portion.quantityInGrams,
        documentedCount: documentedCount,
        dayEvidence: dayEvidence,
      );
      final savedItems = await readSavedMealReceiptItems(
        meals,
        mealId,
        expectedCount: 1,
      );
      if (!mounted || !currentDiary()) return;
      ref.invalidate(selectedDailyLedgerProvider);
      // A successful atomic write may finish before a table-watched join
      // publishes its next UI snapshot. Explicitly refresh the authoritative
      // meal list so the saved food becomes visible in this same meal.
      // Never refresh or show a success state before the repository commits.
      ref.invalidate(dailyMealsProvider);
      final savedItem = savedItems.single;
      _showSavedMealReceipt(
        date: committedDate,
        mealType: committedMealType,
        items: [
          _savedFoodSummary(
            food,
            portion: documentedCount == null
                ? '${formatNutritionPortionInput(amount!)} $mealQuantityUnit'
                : savedItem == null
                ? FoodPresentationLocalizer.servingUnit('unknown', _mealLocale)
                : MealItemEvidencePresenter.quantityLabel(
                    item: savedItem,
                    languageCode: Localizations.localeOf(context).languageCode,
                  ),
            item: savedItem,
          ),
        ],
      );
      if (mounted) {
        _updateState(() {
          if (selectedFood?.id == food.id) selectedFood = null;
          // A successful save completes this query. It must not reopen the
          // separate search or displace the saved meal list.
          voiceDraft.invalidate();
          foodSearch.clear();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !scrollController.hasClients) return;
          scrollController.jumpTo(0);
        });
      }
      // These tasks occur only after the local commit and do not hold back
      // navigation or keep the diary in a saving state.
      unawaited(foods.recordRecent(food.id).catchError((Object _) {}));
      unawaited(
        _exportFoodToConnectedHealth(
          food: food,
          servingFactor: portion.servingFactor,
          mealId: mealId,
          committedMealType: committedMealType,
          committedDate: committedDate,
          ownerIsCurrent: currentOwner,
        ),
      );
      unawaited(
        FirstMealCelebration.showIfPending(
          context,
          ref.read(preferencesRepositoryProvider),
          ownerIsCurrent: currentDiary,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _message(
        context.strings.text('Your saved data was not changed. Try again.'),
      );
    } finally {
      if (mounted) _updateState(() => mealSaving = false);
    }
  }

  Future<void> _exportFoodToConnectedHealth({
    required Food food,
    required double servingFactor,
    required int mealId,
    required String committedMealType,
    required DateTime committedDate,
    required bool Function() ownerIsCurrent,
  }) async {
    // A future diary entry is a plan, not evidence that food was consumed.
    // Keep it in BIL, but never export it as a measured nutrition sample.
    if (!dailyLogShouldExportNutritionSample(
      selectedDate: committedDate,
      now: DateTime.now(),
    )) {
      return;
    }
    try {
      if (!ownerIsCurrent()) return;
      final preference = FoodNameHealthSyncPreferenceRepository(
        ref.read(preferencesRepositoryProvider),
      );
      final status = await preference.watch().first;
      if (!status.active || !ownerIsCurrent()) return;
      final host = GlobalNativeIntegrationHost.instance;
      await host.initialize();
      final flows = host.productFlows;
      if (flows == null || !ownerIsCurrent()) return;
      final scale = servingFactor;
      final now = DateTime.now();
      await flows.healthConnect.export(
        signals: <GlobalHealthSignal>[
          GlobalHealthSignal(
            key: 'nutrition',
            canonicalValue: food.calories * scale,
            canonicalUnit: 'kcal',
            attributes: <String, Object?>{
              'foodName': food.name,
              'mealType': switch (committedMealType) {
                'breakfast' => 1,
                'lunch' => 2,
                'dinner' => 3,
                'snack' => 4,
                _ => 0,
              },
              'proteinGrams': food.protein * scale,
              'carbohydrateGrams': food.carbs * scale,
              'fatGrams': food.fats * scale,
            },
            provenance: GlobalProvenance(
              providerId: 'manual',
              sourceId: 'bil_diary',
              recordId: 'meal-$mealId-food-${food.id}',
              observedAt: now,
              confidence: 1,
              timeZoneId: now.timeZoneName,
            ),
          ),
        ],
        consent: GlobalConsentGrant(
          scope: 'health_connect_nutrition_write',
          state: GlobalConsentState.granted,
          updatedAt: now,
        ),
      );
    } on Object catch (_) {
      // The diary remains the source of truth; native sync can be retried later.
    }
  }

  void _message(String localizedMessage, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(localizedMessage), action: action));
  }

  bool _mealActionIsCurrent(Object visit, MealRepository repository) =>
      mounted &&
      identical(visit, ref.read(diaryDateVisitProvider)) &&
      identical(repository, ref.read(mealRepositoryProvider));

  Future<void> _deleteMealItem(MealItem item, String foodName) async {
    final visit = ref.read(diaryDateVisitProvider);
    final repository = ref.read(mealRepositoryProvider);
    if (!await _ensureDiaryOpen() ||
        !mounted ||
        !_mealActionIsCurrent(visit, repository)) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => BilPearlMaterialAlertDialog(
        title: Text(context.strings.text('Remove meal item?')),
        content: Text(
          '${context.strings.text('Remove')} $foodName ${context.strings.text('from this meal?')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.strings.text('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.strings.text('Remove')),
          ),
        ],
      ),
    );
    if (confirmed == true && _mealActionIsCurrent(visit, repository)) {
      await repository.deleteMealItem(item.id);
    }
  }

  Future<void> _editMealItem(MealItem item, Food food) async {
    final visit = ref.read(diaryDateVisitProvider);
    final repository = ref.read(mealRepositoryProvider);
    if (!await _ensureDiaryOpen() ||
        !mounted ||
        !_mealActionIsCurrent(visit, repository)) {
      return;
    }
    final unit = FoodPresentationLocalizer.servingUnit(
      item.servingUnitSnapshot,
      _mealLocale,
    );
    var quantityText = item.quantity.toString();
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => BilPearlMaterialAlertDialog(
        title: Text('${context.strings.text('Edit')} ${food.name}'),
        content: TextFormField(
          initialValue: quantityText,
          onChanged: (value) => quantityText = value,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: '${context.strings.text('Quantity')} ($unit)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.strings.text('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, quantityText),
            child: Text(context.strings.text('Update')),
          ),
        ],
      ),
    );
    if (updated == null || !_mealActionIsCurrent(visit, repository)) return;
    final normalizedUpdated = _parsePositiveQuantity(updated);
    if (normalizedUpdated == null) return;
    await repository.updateMealItem(id: item.id, quantity: normalizedUpdated);
  }

  Future<void> _showItemActions(MealItem item, Food? food) async {
    final visit = ref.read(diaryDateVisitProvider);
    final repository = ref.read(mealRepositoryProvider);
    final foodRepository = ref.read(foodRepositoryProvider);
    bool isCurrent() =>
        _mealActionIsCurrent(visit, repository) &&
        identical(foodRepository, ref.read(foodRepositoryProvider));

    if (!await _ensureDiaryOpen() || !mounted || !isCurrent()) return;
    final foodName = food?.name ?? context.strings.text('Historical food');
    final activeFood = food != null && food.deletedAt == null;
    final favorite = activeFood
        ? await foodRepository.isFavorite(food.id)
        : false;
    if (!mounted || !isCurrent()) return;
    final itemSlot = ref
        .read(dailyMealsProvider)
        .asData
        ?.value
        .where((bucket) => bucket.meal.id == item.mealId)
        .firstOrNull
        ?.meal
        .type;
    final canDuplicate =
        itemSlot == null ||
        writableDiaryMealSlotIds(
          ref.read(diaryMealSlotsProvider),
        ).contains(itemSlot);
    final action = await showBilPearlBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const BilSemanticIconBadge(
                kind: BilSemanticIconKind.notes,
              ),
              enabled: activeFood,
              title: Text(_tr('Edit quantity', 'تعديل الكمية')),
              onTap: () => Navigator.pop(sheetContext, 'edit'),
            ),
            ListTile(
              enabled: canDuplicate,
              leading: const BilSemanticIconBadge(
                kind: BilSemanticIconKind.notes,
                iconOverride: Icons.copy_outlined,
                appleIconOverride: Icons.copy_outlined,
              ),
              title: Text(_tr('Duplicate item', 'تكرار العنصر')),
              subtitle: Text(
                _tr(
                  'Copies the same quantity and saved nutrition snapshot.',
                  'يُنسخ نفس المقدار ولقطة التغذية المحفوظة.',
                ),
              ),
              onTap: canDuplicate
                  ? () => Navigator.pop(sheetContext, 'duplicate')
                  : null,
            ),
            ListTile(
              leading: Icon(favorite ? Icons.favorite : Icons.favorite_border),
              enabled: activeFood,
              title: Text(
                favorite
                    ? _tr('Remove favorite', 'إزالة من المفضلة')
                    : _tr('Add favorite', 'إضافة إلى المفضلة'),
              ),
              onTap: () => Navigator.pop(sheetContext, 'favorite'),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(_tr('Delete from meal', 'حذف من الوجبة')),
              onTap: () => Navigator.pop(sheetContext, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!isCurrent()) return;
    switch (action) {
      case 'edit':
        await _editMealItem(item, food!);
      case 'duplicate':
        try {
          await repository.duplicateMealItem(item.id);
        } on UnavailableDiaryMealSlot {
          if (mounted && isCurrent()) {
            _message(context.strings.text('Could not add food'));
          }
        }
      case 'favorite':
        await foodRepository.setFavorite(food!.id, !favorite);
      case 'delete':
        await _deleteMealItem(item, foodName);
    }
  }
}
