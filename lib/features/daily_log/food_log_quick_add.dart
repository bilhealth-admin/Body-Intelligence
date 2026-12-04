part of 'food_log_page.dart';

extension _FoodLogQuickAdd on _FoodLogPageState {
  Future<void> _showQuickAdd() async {
    if (quickAddBusy) return;
    quickAddBusy = true;
    final locale = Localizations.localeOf(context);
    String copy(String english, String arabic) =>
        locale.languageCode.toLowerCase() == 'ar' ? arabic : english;
    try {
      final date = ref.read(selectedLogDateProvider);
      final visit = ref.read(diaryDateVisitProvider);
      final destination = mealType;
      final repository = ref.read(mealRepositoryProvider);
      bool current() =>
          mounted &&
          identical(repository, ref.read(mealRepositoryProvider)) &&
          identical(visit, ref.read(diaryDateVisitProvider)) &&
          date == ref.read(selectedLogDateProvider) &&
          destination == mealType;
      QuickMacroDraft? committedDraft;
      final saved = await showQuickMacroEntryDialog(
        context: context,
        copy: copy,
        mealLabel: _mealTitle(context, mealType),
        onSave: (draft) async {
          if (!current()) throw StateError('Quick Add diary visit changed');
          final occurredAt = DateTime(
            date.year,
            date.month,
            date.day,
            draft.time.hour,
            draft.time.minute,
          );
          final dayEvidence = await captureSelectedDiaryDayEvidence(
            ref,
            diaryDate: date,
            occurredAt: occurredAt,
          );
          if (!current()) throw StateError('Quick Add diary visit changed');
          await repository.addQuickMacroEntry(
            date: date,
            mealType: destination,
            calories: draft.calories,
            protein: draft.protein,
            carbohydrates: draft.carbohydrates,
            fat: draft.fat,
            caloriesKnown: draft.caloriesKnown,
            proteinKnown: draft.proteinKnown,
            carbohydratesKnown: draft.carbohydratesKnown,
            fatKnown: draft.fatKnown,
            occurredAt: occurredAt,
            dayEvidence: dayEvidence,
          );
          committedDraft = draft;
        },
      );
      if (saved != true || !mounted || !current()) return;
      ref.invalidate(dailyMealsProvider);
      final draft = committedDraft;
      if (draft != null) {
        _showSavedMealReceipt(
          date: date,
          mealType: destination,
          items: [
            SavedMealFoodSummary(
              name: _t(context, 'Quick Add'),
              portion: _t(context, 'Manual entry'),
              detailLabel:
                  '${_t(context, 'Time')}: ${draft.time.format(context)}',
              calories: draft.caloriesKnown ? draft.calories : null,
              carbohydrates: draft.carbohydratesKnown
                  ? draft.carbohydrates
                  : null,
              protein: draft.proteinKnown ? draft.protein : null,
              fat: draft.fatKnown ? draft.fat : null,
            ),
          ],
        );
      }
      // Quick Add writes a real diary snapshot. Only the repository milestone
      // may arm the effect, and cancellation never claims it.
      if (_tourVisible) await _dismissFoodTour(completed: true);
      if (!mounted) return;
      await FirstMealCelebration.showIfPending(
        context,
        ref.read(preferencesRepositoryProvider),
      );
    } finally {
      quickAddBusy = false;
    }
  }
}
