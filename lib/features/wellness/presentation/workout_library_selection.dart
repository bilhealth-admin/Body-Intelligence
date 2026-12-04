part of 'wellness_tools_pages.dart';

extension _WorkoutLibrarySelection on _WorkoutLibraryPageState {
  String _categoryLabel(String value) => switch (value) {
    'Cardio' => tr('Cardio', 'تمارين القلب'),
    'Strength' => tr('Strength', 'تمارين القوة'),
    'Recovery' => tr('Recovery', 'التعافي'),
    _ => value,
  };

  void _toggleMultiMode() {
    _updateState(() {
      multiSelecting = !multiSelecting;
      if (!multiSelecting) multiSelection.clear();
    });
  }

  void _selectLibraryTab(int value) {
    _updateState(() {
      libraryTab = value;
      if (multiSelecting) {
        multiSelecting = false;
        multiSelection.clear();
      }
    });
  }

  void _toggleMulti(String id) {
    _updateState(() {
      if (!multiSelection.add(id)) multiSelection.remove(id);
    });
  }

  Future<void> _reuseHistory(_WorkoutHistoryEntry entry) {
    _Workout? workout;
    for (final item in _WorkoutLibraryPageState.workouts) {
      if (item.id == entry.id) {
        workout = item;
        break;
      }
    }
    return _openWorkout(
      workout ??
          _Workout(
            entry.id,
            entry.name,
            entry.name,
            'Strength',
            'مقاومة',
            Icons.fitness_center_rounded,
          ),
      initialMinutes: entry.minutes.toDouble(),
    );
  }

  String _historyDisplayName(_WorkoutHistoryEntry entry) {
    for (final item in _WorkoutLibraryPageState.workouts) {
      if (item.id == entry.id) return wellnessCopy(context, item.en, item.ar);
    }
    return entry.name;
  }

  Future<void> _saveSelectedWorkouts() async {
    final chosen = <_Workout>[
      ..._WorkoutLibraryPageState.workouts.where(
        (item) => multiSelection.contains(item.id),
      ),
      ...customExercises
          .where((entry) => multiSelection.contains(entry['id']))
          .map(
            (entry) => _Workout(
              entry['id']!,
              entry['name']!,
              entry['name']!,
              entry['category'] ?? 'Strength',
              entry['category'] ?? 'Strength',
              Icons.fitness_center_rounded,
            ),
          ),
    ];
    if (chosen.isEmpty || saving) return;
    final enteredAt = ref.read(dailyLogCalendarClockProvider)();
    final day = await _workoutReviewDay(enteredAt);
    if (!mounted || day == null || !_workoutVisitCurrent) return;
    final date = day.localDisplayDate;
    final showDiaryDay = !DateUtils.isSameDay(date, enteredAt.toLocal());
    final formattedDay = MaterialLocalizations.of(
      context,
    ).formatMediumDate(date);
    final selectedMinutes = <String, double>{
      for (final item in chosen) item.id: 20,
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => BilPearlMaterialAlertDialog(
          title: Text(tr('Review selected workouts', 'راجع التمارين المحددة')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    showDiaryDay
                        ? tr(
                            '${chosen.length} workouts · $formattedDay',
                            '${chosen.length} تمارين · $formattedDay',
                          )
                        : tr(
                            '${chosen.length} workouts for today',
                            '${chosen.length} تمارين لليوم',
                          ),
                  ),
                  const SizedBox(height: 8),
                  for (final item in chosen) ...[
                    Semantics(
                      label: wellnessCopy(context, item.en, item.ar),
                      value: tr(
                        '${selectedMinutes[item.id]!.round()} minutes',
                        '${selectedMinutes[item.id]!.round()} دقيقة',
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              wellnessCopy(context, item.en, item.ar),
                            ),
                          ),
                          Text(
                            tr(
                              '${selectedMinutes[item.id]!.round()} min',
                              '${selectedMinutes[item.id]!.round()} د',
                            ),
                          ),
                        ],
                      ),
                    ),
                    Slider(
                      value: selectedMinutes[item.id]!,
                      min: 5,
                      max: 120,
                      divisions: 23,
                      label: '${selectedMinutes[item.id]!.round()}',
                      onChanged: (value) => setDialogState(
                        () => selectedMinutes[item.id] = value,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Log workouts', 'تسجيل التمارين')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    _updateState(() => saving = true);
    try {
      await _appendWorkouts(
        chosen.map(
          (item) => (workout: item, minutes: selectedMinutes[item.id]!.round()),
        ),
        day: day,
      );
      if (!mounted) return;
      _updateState(() {
        saving = false;
        multiSelecting = false;
        multiSelection.clear();
        libraryTab = 0;
      });
      await _loadHistory();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _diaryEntry == null
                ? tr(
                    '${chosen.length} workouts added to today’s health record.',
                    'تمت إضافة ${chosen.length} تمارين إلى سجل اليوم الصحي.',
                  )
                : tr(
                    '${chosen.length} workouts added to the selected diary day.',
                    'تمت إضافة ${chosen.length} تمارين إلى اليوم المختار في اليومية.',
                  ),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _updateState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Could not save workouts.', 'تعذر حفظ التمارين.')),
        ),
      );
    }
  }

  Future<void> _openWorkout(
    _Workout workout, {
    double initialMinutes = 20,
  }) async {
    final enteredAt = ref.read(dailyLogCalendarClockProvider)();
    final day = await _workoutReviewDay(enteredAt);
    if (!mounted || day == null || !_workoutVisitCurrent) return;
    final date = day.localDisplayDate;
    final showDiaryDay = !DateUtils.isSameDay(date, enteredAt.toLocal());
    _updateState(() {
      selected = workout;
      minutes = initialMinutes.clamp(5, 120);
    });
    await showBilPearlBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: BilPinnedHeaderBody(
            shrinkWrap: true,
            header: Padding(
              key: const Key("workout-selection-pinned-heading"),
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        child: BilNavigationFeedback(child: Icon(workout.icon)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              wellnessCopy(context, workout.en, workout.ar),
                              style: bilPageHeadingStyle(context),
                            ),
                            Text(
                              wellnessCopy(
                                context,
                                workout.categoryEn,
                                workout.categoryAr,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (showDiaryDay)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        MaterialLocalizations.of(
                          context,
                        ).formatMediumDate(date),
                        key: const Key('workout-review-diary-day'),
                      ),
                    ),
                  const SizedBox(height: 22),
                ],
              ),
            ),
            body: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24,
                0,
                24,
                24 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr(
                      'Duration: ${minutes.round()} min',
                      'المدة: ${minutes.round()} دقيقة',
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Slider(
                    value: minutes,
                    min: 5,
                    max: 120,
                    divisions: 23,
                    label: '${minutes.round()}',
                    onChanged: (value) {
                      _updateState(() => minutes = value);
                      setSheetState(() {});
                    },
                  ),
                  Builder(
                    builder: (context) {
                      final estimate = _manualEnergyEstimate(
                        workout,
                        minutes.round(),
                      );
                      if (estimate == null) return const SizedBox.shrink();
                      return ListTile(
                        key: const Key('manual-exercise-calorie-estimate'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.local_fire_department_outlined,
                        ),
                        title: Text(
                          '${estimate.kcal.round()} ${tr('kcal estimated', 'سعرة تقديرية')}',
                        ),
                        subtitle: Text(
                          tr(
                            'MET estimate · does not change today’s calorie allowance',
                            'تقدير MET · لا يغيّر ميزانية سعرات اليوم',
                          ),
                        ),
                        trailing: IconButton(
                          key: const Key('exercise-met-health-sources'),
                          tooltip: tr(
                            'MET sources & methodology',
                            'مصادر ومنهجية MET',
                          ),
                          onPressed: () => context.push(
                            '/health-information-sources?topic=exercise-met',
                          ),
                          icon: const Icon(Icons.menu_book_outlined),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  _SafetyNote(
                    text: tr(
                      'Only the activity and duration you confirm are saved. BIL does not invent calorie burn.',
                      'يُحفظ النشاط والمدة اللذان تؤكدهما فقط. لا يخترع BIL سعرات محروقة.',
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            final pending = _saveWorkout(day);
                            setSheetState(() {});
                            final saved = await pending;
                            if (!sheetContext.mounted) return;
                            if (saved) {
                              Navigator.of(sheetContext).pop();
                            } else {
                              setSheetState(() {});
                            }
                          },
                    icon: const Icon(Icons.check_rounded),
                    label: Text(tr('Log workout', 'تسجيل التمرين')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _saveWorkout(DiaryDayAssignment day) async {
    final workout = selected;
    if (workout == null || saving) return false;
    _updateState(() => saving = true);
    try {
      await _appendWorkouts([
        (workout: workout, minutes: minutes.round()),
      ], day: day);
      if (!mounted) return true;
      await _loadHistory();
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _diaryEntry == null
                ? tr(
                    'Workout added to today’s health record.',
                    'تمت إضافة التمرين إلى سجل اليوم الصحي.',
                  )
                : tr(
                    'Workout added to the selected diary day.',
                    'تمت إضافة التمرين إلى اليوم المختار في اليومية.',
                  ),
          ),
        ),
      );
      return true;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Could not save workout.', 'تعذر حفظ التمرين.')),
        ),
      );
      return false;
    } finally {
      if (mounted) _updateState(() => saving = false);
    }
  }

  Future<DiaryDayAssignment?> _workoutReviewDay(DateTime enteredAt) async {
    if (_resolvingWorkoutDay || !_workoutVisitCurrent) return null;
    _resolvingWorkoutDay = true;
    try {
      return await resolveDiaryCaptureDay(
        container: ProviderScope.containerOf(context, listen: false),
        database: _diaryDatabase,
        isCurrent: () => _workoutVisitCurrent,
        enteredAt: enteredAt,
        explicitDate: _diaryEntry?.date,
      );
    } on Object {
      if (mounted && _workoutVisitCurrent) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'The diary day is unavailable. Try again.',
                'يوم السجل غير متاح الآن. حاول مجددًا.',
              ),
            ),
          ),
        );
      }
      return null;
    } finally {
      _resolvingWorkoutDay = false;
    }
  }

  Future<void> _appendWorkouts(
    Iterable<({int minutes, _Workout workout})> entries, {
    required DiaryDayAssignment day,
  }) async {
    void checkVisit() {
      if (!_workoutVisitCurrent) {
        throw StateError('diary_workout_visit_retired');
      }
    }

    checkVisit();
    final occurredAt = ref.read(dailyLogCalendarClockProvider)();
    final repository = ref.read(dailyLogRepositoryProvider);
    final recordedAt = occurredAt.toUtc().toIso8601String();
    final encoded = entries
        .map((entry) {
          final estimate = _manualEnergyEstimate(entry.workout, entry.minutes);
          return jsonEncode({
            'id': entry.workout.id,
            'name': entry.workout.en,
            'minutes': entry.minutes,
            'recordedAt': recordedAt,
            if (estimate != null) ...{
              'estimatedCaloriesKcal': estimate.kcal.round(),
              'calorieEstimate': 'met',
              'met': estimate.met,
              'affectsCalorieBudget': false,
            },
          });
        })
        .toList(growable: false);
    final evidence = await captureLocalDiaryDayEvidence(
      day,
      occurredAt: occurredAt,
    );
    checkVisit();
    await repository.appendRecordedExerciseNotes(
      date: day.localDisplayDate,
      encodedEntries: encoded,
      evidence: evidence,
      isCurrent: () => _workoutVisitCurrent,
    );
  }

  ExerciseCalorieEstimate? _manualEnergyEstimate(
    _Workout workout,
    int durationMinutes,
  ) {
    final weightKg = ref.read(userProfileProvider).value?.currentWeight;
    if (weightKg == null) return null;
    return ExerciseEnergyEngine.estimate(
      met: ExerciseEnergyEngine.metFor(
        id: workout.id,
        category: workout.categoryEn,
      ),
      weightKg: weightKg,
      durationMinutes: durationMinutes,
    );
  }
}
