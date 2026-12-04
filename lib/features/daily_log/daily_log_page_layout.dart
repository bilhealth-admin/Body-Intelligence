part of 'daily_log_page.dart';

extension _DailyLogPageLayout on _DailyLogPageState {
  Widget _buildDiaryPage(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    ref.listen(databaseProvider, (previous, next) {
      if (!identical(previous, next)) {
        voiceDraft.invalidate();
        mealSearchGeneration++;
        _mealSearchVisible = const [];
        _mealResultsAuthority = null;
        _mealPreviewFeedback.value = null;
        foodSearch.clear();
        quantity.clear();
        _updateState(() {
          selectedFood = null;
          selectedFoodVisit = null;
          selectedFoodCountServing = null;
          selectedVoiceDraftRevision = null;
          countServingLookup = null;
          pendingResultReturn = null;
          mealSearchActive = widget.focusMealEntry;
        });
        _clearSavedMealReceipt();
      }
    });
    ref.listen(selectedLogDateProvider, (previous, next) {
      if (previous != next) {
        voiceDraft.invalidate();
        _mealPreviewFeedback.value = null;
        _clearSavedMealReceipt();
      }
    });
    final date = ref.watch(selectedLogDateProvider);
    final mealSlots = ref.watch(diaryMealSlotsProvider);
    final mealNames = ref.watch(diaryMealNamesProvider);
    final focusedTitle =
        configuredFoodLogMealName(
          mealType,
          mealNames.isLoading ? null : mealNames.asData?.value,
          mealSlots.isLoading ? null : mealSlots.asData?.value,
        ) ??
        context.strings.text(foodLogMealTitle(mealType));
    final canAddToFocusedMeal = writableDiaryMealSlotIds(
      mealSlots,
    ).contains(mealType);
    final weekDays = !mealSearchActive && !widget.focusMealEntry
        ? ref.watch(diaryWeekFoodDaysProvider(date))
        : null;
    final meals = ref.watch(dailyMealsProvider);
    final waterEntries = ref.watch(dailyWaterProvider);
    final ledger = ref.watch(selectedDailyLedgerProvider);
    final goalSchedule =
        ref.watch(nutritionGoalScheduleProvider).value ??
        const NutritionGoalSchedule();
    final dailyGoal = resolveDailyNutritionGoal(
      schedule: goalSchedule,
      date: date,
      defaultGoal: ref.watch(defaultNutritionGoalTargetProvider),
    );
    // Consume the owner-scoped access view, which retains a still-valid
    // server grant during a same-account refresh. Reading the raw future here
    // temporarily downgraded Premium/admin accounts every 30 seconds.
    final verifiedSubscription = ref.watch(verifiedSubscriptionAccessProvider);
    final premiumMealFeatures =
        verifiedSubscription.value?.grants(
          CommerceEntitlement.advancedIntelligence,
        ) ??
        false;
    final customMealGoalsUnlocked =
        premiumMealFeatures &&
        verifiedSubscription.asData?.value.authority ==
            EntitlementAuthority.verifiedServer &&
        verifiedSubscription.asData?.value.plan != CommercePlan.free;
    final mealGoals = {
      ...goalSchedule.mealTargets,
      if (customMealGoalsUnlocked) ...goalSchedule.customMealTargetsFor(date),
    };
    final focusedGoal = mealGoals[mealType];
    final AsyncValue<Map<String, double>> mealCalorieState = premiumMealFeatures
        ? ref.watch(mealCalorieGoalsProvider)
        : const AsyncData(<String, double>{});
    // Display preferences own layout, independently of commercial access.
    // PremiumNutritionFieldsGroup still protects the values and actions.
    final mealMacroState = ref.watch(mealMacroDisplayProvider);
    final mealCalorieGoals = mealCalorieState.value ?? const <String, double>{};
    final mealMacroDisplay = mealMacroState.value;
    final showFoodInsights =
        ref.watch(dailyLogPreferenceProvider('diary.foodInsights')).value ??
        true;
    final showAllMeals =
        ref.watch(dailyLogPreferenceProvider('diary.showAllMeals')).value ??
        true;
    final showFoodTimestamps =
        ref
            .watch(dailyLogPreferenceProvider('diary.showFoodTimestamps'))
            .value ??
        false;
    final useNetCarbs =
        ref.watch(dailyLogPreferenceProvider('diary.useNetCarbs')).value ??
        false;
    final alwaysShowWater =
        ref.watch(dailyLogPreferenceProvider('diary.alwaysShowWater')).value ??
        true;
    final selectedDailyLog = ref.watch(selectedDailyLogProvider);
    final exerciseNotesView = DailyExerciseNotesCodec.decode(
      selectedDailyLog.value?.exerciseNotes,
    );
    ref.listen(selectedDailyLogProvider, (_, next) {
      next.whenData((log) {
        final value = log?.notes ?? '';
        if (notes.text != value) notes.text = value;
        final exerciseValue = DailyExerciseNotesCodec.decode(
          log?.exerciseNotes,
        ).manualText;
        final selectedDate = DateUtils.dateOnly(
          ref.read(selectedLogDateProvider),
        );
        final draftIsForSelectedDate =
            exerciseNotesDraftDate != null &&
            DateUtils.isSameDay(exerciseNotesDraftDate, selectedDate);
        if (!draftIsForSelectedDate && exerciseNotes.text != exerciseValue) {
          exerciseNotes.text = exerciseValue;
        }
      });
    });
    final mutationBusy = mealSaving || logSaving;
    final today = _calendarToday;
    final streak = weekDays == null
        ? null
        : ref.watch(dailyLogFoodStreakProvider(today));
    final latestPlannableDate = DateTime(
      today.year + 1,
      today.month,
      today.day,
    );
    final mealRows = meals.value ?? const <MealWithItems>[];
    final visibleWaterEntries = waterEntries.isLoading
        ? const AsyncLoading<List<WaterEntry>>()
        : waterEntries;
    MealWithItems? focusedMeal;
    for (final row in mealRows) {
      if (row.meal.type == mealType) {
        focusedMeal = row;
        break;
      }
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || mutationBusy) return;
        if (selectedFood != null) {
          _returnFromSelectedFoodToSearch();
          return;
        }
        if (mealSearchActive || widget.focusMealEntry) {
          _leaveMealDetail();
          return;
        }
        context.go(widget.returnPath ?? '/dashboard');
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            ),
        child: Scaffold(
          // Keep focused meal/search pages on the established neutral canvas.
          // The Today-only reference treatment is painted by
          // DailyLogTodayBackground when that surface is active.
          backgroundColor: dark
              ? theme.colorScheme.surfaceContainerLowest
              : const Color(0xFFF5F5F8),
          body: DailyLogTodayBackground(
            enabled:
                selectedFood == null &&
                !mealSearchActive &&
                !widget.focusMealEntry,
            child: SafeArea(
              bottom: false,
              child: Semantics(
                container: true,
                child: Builder(
                  builder: (context) {
                    // The food catalog and premium display preferences are
                    // entry-point dependencies, not dependencies of the Today
                    // shell. Keeping them out of the page-level loading branch
                    // prevents a date change from replacing the whole surface
                    // with a spinner. Search handles catalog loading when the
                    // user opens a meal; the diary remains usable meanwhile.
                    if (widget.focusMealEntry && !mealFocusApplied) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _focusMealEntry(),
                      );
                    }
                    if (selectedFood != null) {
                      return ListView(
                        key: const Key('daily-log-focused-food-detail'),
                        controller: scrollController,
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          0,
                          16,
                          48,
                        ),
                        children: [
                          if (savedMealReceipt case final receipt?) ...[
                            SavedMealConfirmationCard(
                              receipt: receipt,
                              onDismiss: _clearSavedMealReceipt,
                            ),
                            const SizedBox(height: 12),
                          ],
                          SizedBox(
                            height: 56,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: BilCrystalArrow(
                                child: BackButton(
                                  onPressed: mutationBusy
                                      ? null
                                      : _returnFromSelectedFoodToSearch,
                                ),
                              ),
                            ),
                          ),
                          _buildMealEntry(dailyGoal),
                        ],
                      );
                    }
                    if (mealSearchActive || widget.focusMealEntry) {
                      return ListView(
                        key: const Key('daily-log-focused-meal-page'),
                        controller: scrollController,
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          0,
                          16,
                          48,
                        ),
                        children: [
                          if (savedMealReceipt case final receipt?) ...[
                            SavedMealConfirmationCard(
                              receipt: receipt,
                              onDismiss: _clearSavedMealReceipt,
                            ),
                            const SizedBox(height: 12),
                          ],
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 64),
                            child: Row(
                              children: [
                                dailyLogSecondaryBackButton(
                                  key: const Key('daily-meal-detail-back'),
                                  onPressed: mutationBusy
                                      ? null
                                      : _leaveMealDetail,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        key: const Key(
                                          'daily-meal-detail-title',
                                        ),
                                        focusedTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: -0.5,
                                            ),
                                      ),
                                      Text(
                                        intl.DateFormat.yMMMd(
                                          _mealLocale,
                                        ).format(date),
                                        maxLines: 1,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                DailyMealPlannerAction(
                                  mealType: mealType,
                                  onPressed: mutationBusy
                                      ? null
                                      : () => context.push('/meal-planner'),
                                ),
                              ],
                            ),
                          ),
                          if (canAddToFocusedMeal) _buildMealEntry(dailyGoal),
                          const SizedBox(height: 12),
                          DailyMealDetailSummary(
                            meal: focusedMeal,
                            mealGoal: focusedGoal,
                            mealCalorieGoal: mealCalorieGoals[mealType],
                            onEditMealGoal:
                                mutationBusy ||
                                    !(legacyDiaryMealSlotIds.contains(
                                          mealType,
                                        ) ||
                                        (customMealGoalsUnlocked &&
                                            isCustomDiaryMealSlotId(mealType) &&
                                            canAddToFocusedMeal))
                                ? null
                                : () => context.push(
                                    Uri(
                                      path:
                                          focusedGoal == null &&
                                              mealCalorieGoals[mealType] != null
                                          ? '/settings/nutrition-meal-calorie-goals'
                                          : '/settings/nutrition-goal-schedule',
                                      queryParameters: {
                                        'meal': mealType,
                                        if (isCustomDiaryMealSlotId(mealType))
                                          'date': dayKeyFor(date),
                                      },
                                    ).toString(),
                                  ),
                            calorieGoal:
                                focusedGoal?.calories ??
                                mealCalorieGoals[mealType],
                            carbsGoal: focusedGoal?.carbsGrams,
                            proteinGoal: focusedGoal?.proteinGrams,
                            fatGoal: focusedGoal?.fatGrams,
                            macroDisplay: mealMacroDisplay,
                          ),
                          const SizedBox(height: 12),
                          DailyMealDetailItems(
                            meal: focusedMeal,
                            onAddFood: mutationBusy || !canAddToFocusedMeal
                                ? null
                                : _openFoodSearchAfterBuild,
                            onEdit: _editMealItem,
                            onActions: _showItemActions,
                            showFoodTimestamps: showFoodTimestamps,
                            showFoodInsights: showFoodInsights,
                            useNetCarbs: useNetCarbs,
                          ),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _buildDateNavigator(
                            date,
                            today,
                            mutationBusy,
                            latestPlannableDate,
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            key: const ValueKey('daily-log-today-scroll'),
                            controller: scrollController,
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              16,
                              0,
                              16,
                              196,
                            ),
                            children: [
                              if (savedMealReceipt case final receipt?) ...[
                                SavedMealConfirmationCard(
                                  receipt: receipt,
                                  onDismiss: _clearSavedMealReceipt,
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (!widget.focusMealEntry) ...[
                                FirstFoodDaysGuide(
                                  child: DailyLogWeekStrip(
                                    date: date,
                                    today: today,
                                    loggingStreak: streak?.isLoading == false
                                        ? streak?.asData?.value
                                        : null,
                                    loggedFoodDays: weekDays?.isLoading == false
                                        ? weekDays?.asData?.value ?? const {}
                                        : const {},
                                    firstDate: DateTime(2000),
                                    lastDate: latestPlannableDate,
                                    onSelected: mutationBusy
                                        ? null
                                        : (selected) {
                                            ref
                                                    .read(
                                                      selectedLogDateProvider
                                                          .notifier,
                                                    )
                                                    .state =
                                                selected;
                                          },
                                  ),
                                ),
                                const SizedBox(height: 8),
                                // Date navigation must not flash loading
                                // placeholders between two local diary reads.
                                // Clear old-day values immediately, but keep
                                // the normal zero-value summary shell visible.
                                DailyLogSnapshot(
                                  key: const Key('daily-log-today-summary'),
                                  arabic: _arabic,
                                  meals: meals.isLoading
                                      ? const []
                                      : meals.value ?? const [],
                                  water: waterEntries.isLoading
                                      ? const []
                                      : waterEntries.value ?? const [],
                                  calorieGoal: dailyGoal?.calories,
                                  carbsGoal: dailyGoal?.carbsGrams,
                                  proteinGoal: dailyGoal?.proteinGrams,
                                  fatGoal: dailyGoal?.fatGrams,
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  key: const Key('daily-log-action-row'),
                                  children: [
                                    Expanded(
                                      child: KeyedSubtree(
                                        key: const Key(
                                          'daily-log-copy-previous-day',
                                        ),
                                        child: _DiaryActionButton(
                                          key: const Key(
                                            'daily-log-action-copy',
                                          ),
                                          kind: BilSemanticIconKind.calendar,
                                          label: _tr('Copy from', 'نسخ من'),
                                          onPressed: mutationBusy
                                              ? null
                                              : _showDiaryCopyOptions,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: KeyedSubtree(
                                        key: const Key(
                                          'daily-log-edit-settings',
                                        ),
                                        child: _DiaryActionButton(
                                          key: const Key(
                                            'daily-log-action-edit',
                                          ),
                                          kind: BilSemanticIconKind.preferences,
                                          label: _tr('Edit', 'تعديل'),
                                          onPressed: mutationBusy
                                              ? null
                                              : () => context.push(
                                                  '/settings/diary',
                                                ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SafeFreeAdAnchor(
                                  key: Key('daily-log-free-ad-slot'),
                                  surface: SafeFreeAdSurface.dailyLog,
                                ),
                                const SizedBox(height: 12),
                              ] else
                                SizedBox(
                                  height: 56,
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: BilCrystalArrow(
                                      child: BackButton(
                                        onPressed: mutationBusy
                                            ? null
                                            : () {
                                                if (context.canPop()) {
                                                  context.pop();
                                                } else {
                                                  context.go(
                                                    widget.returnPath ??
                                                        '/dashboard',
                                                  );
                                                }
                                              },
                                      ),
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  context.strings.text('Meals'),
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                              DailyMealsList(
                                arabic: _arabic,
                                compactRows: true,
                                // Keep Breakfast/Lunch/Dinner/Snack cards
                                // mounted while a newly selected date resolves.
                                // Never reuse the previous date's rows.
                                meals: meals.isLoading
                                    ? const AsyncData<List<MealWithItems>>(
                                        <MealWithItems>[],
                                      )
                                    : meals,
                                showEmptyMealSlots: showAllMeals,
                                previousMealCopyDate:
                                    !mutationBusy &&
                                        !meals.isLoading &&
                                        meals.asData != null &&
                                        !ledger.isLoading &&
                                        ledger.asData != null &&
                                        ledger.asData!.value.state !=
                                            DayLifecycleState.closed
                                    ? date
                                    : null,
                                showFoodInsights: showFoodInsights,
                                showFoodTimestamps: showFoodTimestamps,
                                useNetCarbs: useNetCarbs,
                                dailyGoal: dailyGoal,
                                mealGoals: mealGoals,
                                mealCalorieGoals: mealCalorieGoals,
                                mealMacroDisplay: mealMacroDisplay,
                                onAdd: _openDiaryMeal,
                                onQuickAdd: mutationBusy
                                    ? null
                                    : (type) {
                                        _openDiaryMeal(type);
                                        _openFoodSearchAfterBuild(
                                          preferBasket: true,
                                        );
                                      },
                                onQuickMacroAdd: mutationBusy
                                    ? null
                                    : (type, title) => _quickAddMacros(
                                        meal: type,
                                        mealLabel: title,
                                      ),
                                onEdit: _editMealItem,
                                onActions: _showItemActions,
                              ),
                              const SizedBox(
                                height: PremiumDesignTokens.spaceSm,
                              ),
                              Text(
                                dailyLogHabitsTitle(context),
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 10),
                              DailyLogTodayCard(
                                key: const Key('daily-log-healthy-habits'),
                                child: Column(
                                  children: [
                                    if (alwaysShowWater ||
                                        (!waterEntries.isLoading &&
                                            (waterEntries.value?.isNotEmpty ??
                                                false))) ...[
                                      DailyWaterShortcut(
                                        embedded: true,
                                        entries: visibleWaterEntries,
                                        onTap: () => context.push(
                                          '/daily-log/water?from=${Uri.encodeComponent('/daily-log')}',
                                          extra: DiaryRouteDay.fromSelection(
                                            context,
                                            ref,
                                          ),
                                        ),
                                      ),
                                      const Divider(height: 1),
                                    ],
                                    DailyExerciseSection(
                                      key: exerciseSectionKey,
                                      arabic: _arabic,
                                      controller: exerciseNotes,
                                      onNotesChanged: (_) {
                                        exerciseNotesDraftDate =
                                            DateUtils.dateOnly(
                                              ref.read(selectedLogDateProvider),
                                            );
                                      },
                                      structuredExerciseNames:
                                          exerciseNotesView.displayNames,
                                      compact: true,
                                      onBrowseWorkouts: () {
                                        final repository = ref.read(
                                          dailyLogRepositoryProvider,
                                        );
                                        final ownerVisit = ref.read(
                                          verifiedEntitlementOwnerVisitProvider,
                                        );
                                        context.push(
                                          '/wellness/workouts',
                                          extra: (
                                            date: ref.read(
                                              selectedLogDateProvider,
                                            ),
                                            isCurrent: () =>
                                                mounted &&
                                                ref.read(
                                                      verifiedEntitlementOwnerVisitProvider,
                                                    ) ==
                                                    ownerVisit &&
                                                identical(
                                                  ref.read(
                                                    dailyLogRepositoryProvider,
                                                  ),
                                                  repository,
                                                ),
                                          ),
                                        );
                                      },
                                    ),
                                    const Divider(height: 1),
                                    DailyLogStepsShortcut(date: date),
                                  ],
                                ),
                              ),
                              DailyLogWeightShortcut(date: date),
                              const DailyLogNotesShortcut(),
                              const SizedBox(height: 8),
                              DailyLogTodayCard(
                                child: ListTile(
                                  key: const Key('daily-log-progress'),
                                  leading: const Icon(Icons.insights_outlined),
                                  title: Text(context.strings.text('Progress')),
                                  trailing: const DailyLogSecondaryArrow(
                                    child: Icon(Icons.chevron_right_rounded),
                                  ),
                                  onTap: () => context.push(
                                    '/history?view=overview&date=${dayKeyFor(date)}',
                                  ),
                                ),
                              ),
                              const SizedBox(
                                height: PremiumDesignTokens.spaceSm,
                              ),
                              _diaryStatus(ledger),
                              const SizedBox(
                                height: PremiumDesignTokens.spaceLg,
                              ),
                              Semantics(
                                button: true,
                                label: context.strings.text('Save log'),
                                child: FilledButton(
                                  key: const Key(
                                    'daily_log_save_primary_action',
                                  ),
                                  onPressed: logSaving ? null : _save,
                                  child: Text(context.strings.text('Save log')),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
