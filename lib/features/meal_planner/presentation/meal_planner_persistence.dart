part of 'meal_planner_page.dart';

extension _MealPlannerPersistence on _MealPlannerPageState {
  bool _isActiveRepository(PreferencesRepository repository) {
    if (!mounted ||
        !identical(ref.read(preferencesRepositoryProvider), repository)) {
      return false;
    }
    final reference = widget.draftReference;
    if (reference != null &&
        (repository.localOwnerId != reference.ownerId ||
            !reference.isOwnerCurrent())) {
      return false;
    }
    if (!AppEnvironment.supabaseRuntimeReady) return true;
    final activeOwner = Supabase.instance.client.auth.currentUser?.id.trim();
    final normalized = activeOwner == null || activeOwner.isEmpty
        ? null
        : activeOwner;
    return repository.localOwnerId == normalized;
  }

  bool _isCurrent(int epoch, PreferencesRepository repository) =>
      mounted &&
      _loadEpoch == epoch &&
      identical(_boundRepository, repository) &&
      _isActiveRepository(repository);

  void _adoptRepository(PreferencesRepository next) {
    if (!mounted ||
        identical(next, _boundRepository) ||
        !identical(ref.read(preferencesRepositoryProvider), next)) {
      return;
    }
    // The previous owner's asynchronous work must never populate this page.
    _updateMealPlannerState(() {
      _loadEpoch++;
      _boundRepository = next;
      _readSnapshot = null;
      _preferences = const MealPlanPreferences();
      _planPreferences = const MealPlanPreferences();
      _dietaryPreferences = const DietaryPreferences();
      _plan = null;
      _draftSchedule = null;
      _releasedDetails = {};
      _checkedGrocery.clear();
      _pantryGrocery.clear();
      _homeInventory = null;
      _recipeGroceries = {};
      _loadInFlight = false;
      _grocerySaveInFlight = false;
      _loading = true;
      _saving = false;
      _loadError = null;
      _saveError = null;
    });
    _load();
  }

  Future<void> _load({bool retry = false}) async {
    if (_loadInFlight) return;
    final repository = _boundRepository;
    if (repository == null || !_isActiveRepository(repository)) return;
    final epoch = ++_loadEpoch;
    _loadInFlight = true;
    if (retry) {
      _updateMealPlannerState(() {
        _loading = _plan == null;
        _loadError = null;
      });
    }
    try {
      final values = await Future.wait([
        repository.get(_MealPlannerPageState._preferencesKey),
        repository.get(_MealPlannerPageState._planKey),
        repository.get(_MealPlannerPageState._groceryChecksKey),
        repository.get(DietaryPreferences.storageKey),
        repository.get('dietApproach'),
        repository.get(_MealPlannerPageState._pantryKey),
        repository.get(_MealPlannerPageState._recipeGroceriesKey),
        repository.get(PlannerHomeInventory.storageKey),
      ]).timeout(_MealPlannerPageState._readTimeout);
      // Decode everything before one commit. A malformed final key cannot
      // partially install a new plan, dietary values, or grocery checks.
      final preferences = values[0] == null
          ? const MealPlanPreferences()
          : MealPlanPreferences.fromJson(
              jsonDecode(values[0]!) as Map<String, dynamic>,
            );
      final plan = values[1] == null ? null : WeeklyMealPlan.decode(values[1]!);
      final checks = values[2] == null
          ? <String>{}
          : (jsonDecode(values[2]!) as List).cast<String>().toSet();
      final pantryRecord = values[5] == null
          ? null
          : jsonDecode(values[5]!) as Map<String, dynamic>;
      // Older installations can regenerate a week without knowing the pantry key.
      final pantry = pantryRecord != null && pantryRecord['week'] == values[1]
          ? (pantryRecord['items'] as List).cast<String>().toSet()
          : <String>{};
      pantry.removeAll(checks);
      final recipeGroceries = _decodeRecipeGroceries(values[6], plan);
      final ownerKey = LocalDatabaseScope.keyForOwner(repository.localOwnerId);
      final inventory = values[7] == null
          ? PlannerHomeInventory.empty(ownerKey)
          : PlannerHomeInventory.decode(values[7]!, expectedOwnerKey: ownerKey);
      final dietary = DietaryPreferences.decode(
        values[3],
        legacyApproach: values[4],
      );
      final details = await _release.reopen(plan, dietary);
      if (!_isCurrent(epoch, repository)) return;
      _updateMealPlannerState(() {
        _preferences = preferences;
        _planPreferences = preferences;
        _plan = plan;
        _draftSchedule = plan?.schedule;
        _releasedDetails = details;
        _checkedGrocery
          ..clear()
          ..addAll(checks);
        _pantryGrocery = pantry;
        _homeInventory = inventory;
        _recipeGroceries = recipeGroceries;
        _dietaryPreferences = dietary;
        _readSnapshot = {
          _MealPlannerPageState._preferencesKey: values[0],
          _MealPlannerPageState._planKey: values[1],
          _MealPlannerPageState._groceryChecksKey: values[2],
          _MealPlannerPageState._pantryKey: values[5],
          _MealPlannerPageState._recipeGroceriesKey: values[6],
          PlannerHomeInventory.storageKey: values[7],
          DietaryPreferences.storageKey: values[3],
          'dietApproach': values[4],
        };
        _loading = false;
        _loadError = null;
        _saveError = null;
      });
    } catch (_) {
      if (_isCurrent(epoch, repository)) {
        _updateMealPlannerState(() {
          _loading = false;
          _loadError = 'loadFailed';
        });
      }
    } finally {
      if (_loadEpoch == epoch) {
        _loadInFlight = false;
        if (mounted) _updateMealPlannerState(() {});
      }
    }
  }

  Future<bool> _saveHomeInventory(
    PlannerHomeInventory before,
    PlannerHomeInventory next,
    _PlannerCopy copy,
  ) async {
    final repository = _boundRepository;
    if (repository == null ||
        !_canEditGroceries ||
        !_isActiveRepository(repository) ||
        !identical(before, _homeInventory)) {
      return false;
    }
    final epoch = _loadEpoch;
    const key = PlannerHomeInventory.storageKey;
    final expected = _readSnapshot![key];
    _updateMealPlannerState(() => _grocerySaveInFlight = true);
    try {
      final encoded = next.encode();
      final committed = await repository.mutateIfUnchanged(
        expected: {key: expected},
        set: {key: encoded},
        isCurrent: () => _isCurrent(epoch, repository),
      );
      if (!_isCurrent(epoch, repository)) return false;
      if (!committed) {
        _updateMealPlannerState(() => _loadError = 'loadFailed');
        _showWeekEditMessage(copy.text('changeFailed'));
        return false;
      }
      _updateMealPlannerState(() {
        _homeInventory = next;
        _readSnapshot = {..._readSnapshot!, key: encoded};
      });
      return true;
    } catch (_) {
      if (_isCurrent(epoch, repository)) {
        _showWeekEditMessage(copy.text('changeFailed'));
      }
      return false;
    } finally {
      if (_isCurrent(epoch, repository)) {
        _updateMealPlannerState(() => _grocerySaveInFlight = false);
      }
    }
  }

  Future<void> _generate() async {
    if (_saving ||
        _grocerySaveInFlight ||
        _loadInFlight ||
        _loadError != null ||
        _saveError == 'planChanged' ||
        _readSnapshot == null) {
      return;
    }
    final repository = _boundRepository;
    if (repository == null || !_isActiveRepository(repository)) return;
    final epoch = _loadEpoch;
    final preferences = _preferences;
    final dietaryPreferences = _dietaryPreferences;
    final schedule = _draftSchedule;
    final expected = Map<String, String?>.from(_readSnapshot!);
    _updateMealPlannerState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final generated = await _release.generate(
        preferences,
        dietaryPreferences,
        schedule: schedule,
        previousIds: {
          for (final meal in _plan?.meals ?? const <PlannedMeal>[])
            meal.recipeId,
        },
      );
      final plan = generated.plan;
      if (!_isCurrent(epoch, repository)) return;
      final storedPreferences = jsonEncode(preferences.toJson());
      final storedPlan = plan.encode();
      // One owner-guarded transaction compares the entire read snapshot
      // before atomically installing a new week and resetting grocery checks.
      // A failed write leaves the previous saved week intact.
      final committed = await repository.mutateIfUnchanged(
        expected: expected,
        set: {
          _MealPlannerPageState._preferencesKey: storedPreferences,
          _MealPlannerPageState._planKey: storedPlan,
        },
        remove: [
          _MealPlannerPageState._groceryChecksKey,
          _MealPlannerPageState._pantryKey,
        ],
        isCurrent: () => _isCurrent(epoch, repository),
      );
      if (!_isCurrent(epoch, repository)) return;
      if (!committed) {
        _updateMealPlannerState(() => _saveError = 'planChanged');
        return;
      }
      _updateMealPlannerState(() {
        _plan = plan;
        _releasedDetails = generated.details;
        _planPreferences = preferences;
        _checkedGrocery.clear();
        _pantryGrocery.clear();
        _recipeGroceries = {};
        _readSnapshot = {
          ...expected,
          _MealPlannerPageState._preferencesKey: storedPreferences,
          _MealPlannerPageState._planKey: storedPlan,
          _MealPlannerPageState._groceryChecksKey: null,
          _MealPlannerPageState._pantryKey: null,
        };
        _saveError = null;
      });
    } catch (_) {
      if (_isCurrent(epoch, repository)) {
        _updateMealPlannerState(() => _saveError = 'generateFailed');
      }
    } finally {
      if (_isCurrent(epoch, repository)) {
        _updateMealPlannerState(() => _saving = false);
      }
    }
  }

  Future<void> _reviewPlanRecipe(
    _PlannerCopy copy, {
    required PlannedMeal? meal,
    String? proposedRecipeId,
    DateTime? proposalDay,
  }) async {
    if (meal == null && proposalDay == null) return;
    bool sameProposal() =>
        proposedRecipeId == null ||
        (widget.proposalRecipeId == proposedRecipeId &&
            _proposalDay == proposalDay);
    final action = meal != null
        ? copy.text('replaceRecipe')
        : CoachTodayRecipeCopy.text(
            CoachTodayRecipeLabel.planRecipe,
            copy.language,
          );
    await _editSavedWeek(
      copy,
      (plan, repository, epoch) async {
        if (meal != null && !plan.meals.contains(meal)) return null;
        final day = proposalDay == null
            ? meal!.day
            : plan.offsetFor(proposalDay);
        if (meal != null && meal.day != day) return null;
        if (meal == null && plan.meals.any((item) => item.day == day)) {
          return null;
        }
        if (!sameProposal()) return null;
        final detail =
            await (proposedRecipeId == null
                    ? _release.findAlternative(
                        _planPreferences,
                        _dietaryPreferences,
                        replaced: meal!,
                        excludedIds: plan.meals
                            .map((item) => item.recipeId)
                            .toSet(),
                      )
                    : _release.findProposedRecipe(
                        proposedRecipeId,
                        _planPreferences,
                        _dietaryPreferences,
                      ))
                .timeout(_MealPlannerPageState._readTimeout);
        if (!_isCurrent(epoch, repository) || !mounted || !sameProposal()) {
          return null;
        }
        if (detail == null) {
          _showWeekEditMessage(
            meal != null
                ? copy.text('noReplacement')
                : CoachTodayRecipeCopy.text(
                    CoachTodayRecipeLabel.unavailableRecipes,
                    copy.language,
                  ),
          );
          return null;
        }
        final confirm = await showDialog<bool>(
          context: context,
          builder: (dialog) => BilPearlMaterialAlertDialog(
            scrollable: true,
            title: Text(action),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(detail.summary.titleFor(copy.language)),
                if (proposalDay != null)
                  Text(
                    MaterialLocalizations.of(
                      dialog,
                    ).formatFullDate(proposalDay),
                  ),
                const SizedBox(height: 8),
                Text(copy.text('safety')),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
              ),
              FilledButton(
                key: Key(
                  meal == null
                      ? 'confirm-plan-proposed-recipe'
                      : 'confirm-planned-recipe-replacement',
                ),
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(action),
              ),
            ],
          ),
        );
        if (confirm != true ||
            !_isCurrent(epoch, repository) ||
            !sameProposal()) {
          return null;
        }
        final details = {..._releasedDetails, detail.summary.id: detail};
        final chosen = PlannedMeal(
          day: day,
          recipeId: detail.summary.id,
          releaseFingerprint: detail.summary.fingerprint,
        );
        final meals = [
          for (final item in plan.meals) identical(item, meal) ? chosen : item,
          if (meal == null) chosen,
        ];
        if (meal == null) {
          meals.sort((left, right) => left.day.compareTo(right.day));
        }
        final updated = WeeklyMealPlan(
          createdAt: plan.createdAt,
          meals: meals,
          schedule: plan.schedule,
        );
        if (meal != null &&
            !updated.meals.any((item) => item.recipeId == meal.recipeId)) {
          details.remove(meal.recipeId);
        }
        return (plan: updated, preferences: _planPreferences, details: details);
      },
      startIfEmpty: meal == null ? proposalDay : null,
      isStillApplicable: sameProposal,
    );
  }

  Future<void> _applyServings(_PlannerCopy copy) => _editSavedWeek(
    copy,
    (plan, _, _) async => (
      plan: plan,
      preferences: MealPlanPreferences(
        diet: _planPreferences.diet,
        budget: _planPreferences.budget,
        maxMinutes: _planPreferences.maxMinutes,
        servings: _preferences.servings,
      ),
      details: _releasedDetails,
    ),
  );

  void _showWeekEditMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editSavedWeek(
    _PlannerCopy copy,
    Future<
      ({
        WeeklyMealPlan plan,
        MealPlanPreferences preferences,
        Map<String, RecipeCatalogDetail> details,
      })?
    >
    Function(WeeklyMealPlan, PreferencesRepository, int)
    edit, {
    DateTime? startIfEmpty,
    bool Function()? isStillApplicable,
  }) async {
    final plan =
        _plan ??
        (startIfEmpty == null
            ? null
            : WeeklyMealPlan(createdAt: startIfEmpty, meals: const []));
    final repository = _boundRepository;
    if (!_canEditPlan ||
        plan == null ||
        repository == null ||
        !_isActiveRepository(repository)) {
      return;
    }
    final epoch = _loadEpoch;
    final expected = Map<String, String?>.from(_readSnapshot!);
    bool canCommit() =>
        _isCurrent(epoch, repository) && (isStillApplicable?.call() ?? true);
    _updateMealPlannerState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final next = await edit(plan, repository, epoch);
      if (next == null || !canCommit()) return;
      final previousItems = {
        for (final item in _groceryItems(
          plan,
          _planPreferences,
          _releasedDetails,
          copy.language,
        ))
          item.key: item,
      };
      final unchangedItems = <String>{};
      for (final item in _groceryItems(
        next.plan,
        next.preferences,
        next.details,
        copy.language,
      )) {
        final previous = previousItems[item.key];
        if (previous != null &&
            previous.grams == item.grams &&
            (previous.amount - item.amount).abs() < 0.0000001) {
          unchangedItems.add(item.key);
        }
      }
      final checks = _checkedGrocery.intersection(unchangedItems);
      final atHome = _pantryGrocery.intersection(unchangedItems);
      final encodedPlan = next.plan.encode();
      final pantryKey = _MealPlannerPageState._pantryKey;
      final changes = {
        _MealPlannerPageState._planKey: encodedPlan,
        _MealPlannerPageState._preferencesKey: jsonEncode(
          next.preferences.toJson(),
        ),
        _MealPlannerPageState._groceryChecksKey: jsonEncode(
          checks.toList()..sort(),
        ),
        if (atHome.isNotEmpty)
          pantryKey: jsonEncode({
            'week': encodedPlan,
            'items': atHome.toList()..sort(),
          }),
      };
      final committed = await repository.mutateIfUnchanged(
        expected: expected,
        set: changes,
        remove: [if (atHome.isEmpty) pantryKey],
        isCurrent: canCommit,
      );
      if (!_isCurrent(epoch, repository)) return;
      if (!committed) {
        _updateMealPlannerState(() => _saveError = 'planChanged');
        _showWeekEditMessage(copy.text('planChanged'));
        return;
      }
      _updateMealPlannerState(() {
        _plan = next.plan;
        _planPreferences = next.preferences;
        _releasedDetails = next.details;
        _checkedGrocery = checks;
        _pantryGrocery = atHome;
        _readSnapshot = {
          ...expected,
          ...changes,
          pantryKey: changes[pantryKey],
        };
      });
    } catch (_) {
      if (canCommit()) {
        _showWeekEditMessage(copy.text('changeFailed'));
      }
    } finally {
      if (_isCurrent(epoch, repository)) {
        _updateMealPlannerState(() => _saving = false);
      }
    }
  }

  Future<void> _setGroceryStatus(
    String key,
    PlannerGroceryStatus status,
  ) async {
    if (_saving ||
        _grocerySaveInFlight ||
        _loadInFlight ||
        _loadError != null ||
        _readSnapshot == null) {
      return;
    }
    final repository = _boundRepository;
    if (repository == null || !_isActiveRepository(repository)) return;
    final epoch = _loadEpoch;
    final before = _checkedGrocery;
    final beforePantry = _pantryGrocery;
    final expected = Map<String, String?>.from(_readSnapshot!);
    final nextChecks = Set<String>.from(before);
    final nextPantry = Set<String>.from(beforePantry);
    nextChecks.remove(key);
    nextPantry.remove(key);
    if (status == PlannerGroceryStatus.purchased) nextChecks.add(key);
    if (status == PlannerGroceryStatus.atHome) nextPantry.add(key);
    final encoded = jsonEncode(nextChecks.toList()..sort());
    final pantryKey = _MealPlannerPageState._pantryKey;
    final pantry = nextPantry.isEmpty
        ? null
        : jsonEncode({
            'week': expected[_MealPlannerPageState._planKey],
            'items': nextPantry.toList()..sort(),
          });
    _updateMealPlannerState(() {
      _grocerySaveInFlight = true;
      _checkedGrocery = nextChecks;
      _pantryGrocery = nextPantry;
    });
    try {
      // One in-flight write and a CAS on week + checks prevent out-of-order
      // taps from restoring an old grocery list or a replaced plan.
      final committed = await repository.mutateIfUnchanged(
        expected: {
          _MealPlannerPageState._planKey:
              expected[_MealPlannerPageState._planKey],
          _MealPlannerPageState._groceryChecksKey:
              expected[_MealPlannerPageState._groceryChecksKey],
          pantryKey: expected[pantryKey],
          _MealPlannerPageState._recipeGroceriesKey:
              expected[_MealPlannerPageState._recipeGroceriesKey],
        },
        set: {
          _MealPlannerPageState._groceryChecksKey: encoded,
          pantryKey: ?pantry,
        },
        remove: [if (pantry == null) pantryKey],
        isCurrent: () => _isCurrent(epoch, repository),
      );
      if (!_isCurrent(epoch, repository)) return;
      if (!committed) {
        _updateMealPlannerState(() {
          _checkedGrocery = before;
          _pantryGrocery = beforePantry;
          _loadError = 'loadFailed';
        });
        return;
      }
      _updateMealPlannerState(() {
        _readSnapshot = {
          ...expected,
          _MealPlannerPageState._groceryChecksKey: encoded,
          pantryKey: pantry,
        };
      });
    } catch (_) {
      if (!_isCurrent(epoch, repository)) return;
      _updateMealPlannerState(() {
        _checkedGrocery = before;
        _pantryGrocery = beforePantry;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _PlannerCopy(
              Localizations.localeOf(context).languageCode,
            ).text('saveFailed'),
          ),
        ),
      );
    } finally {
      if (_isCurrent(epoch, repository)) {
        _updateMealPlannerState(() => _grocerySaveInFlight = false);
      }
    }
  }
}
