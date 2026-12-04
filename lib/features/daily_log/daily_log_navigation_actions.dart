part of 'daily_log_page.dart';

extension _DailyLogNavigationActions on _DailyLogPageState {
  Widget _buildDateNavigator(
    DateTime date,
    DateTime today,
    bool mutationBusy,
    DateTime latestPlannableDate,
  ) => DiaryCalendarNavigation(
    lastDate: latestPlannableDate,
    busy: mutationBusy,
    date: date,
    today: today,
    arabic: _arabic,
    todayHeader: true,
    onProfile: () => GoRouter.maybeOf(context)?.push('/profile-settings'),
    onBack: mutationBusy
        ? null
        : () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(widget.returnPath ?? '/dashboard');
            }
          },
  );

  void _returnFromSelectedFoodToSearch() {
    if (selectedFood == null) return;
    if (selectedResultOffset > 0 && foodSearch.text.trim().isNotEmpty) {
      pendingResultReturn = (
        query: foodSearch.text.trim(),
        offset: selectedResultOffset,
      );
    }
    _updateState(() {
      selectedFood = null;
      mealSearchActive = true;
    });
    _openFoodSearchAfterBuild();
  }

  void _focusMealEntry() {
    if (!mounted) return;
    if (widget.focusMealEntry) {
      // This route is already the meal page. Scrolling its search card to the
      // viewport top hides the preceding title/back row on taller summaries.
      // The ordinary diary still focuses its entry card below.
      if (!scrollController.hasClients) return;
      mealFocusApplied = true;
      scrollController.jumpTo(0);
      return;
    }
    final mealContext = mealEntryKey.currentContext;
    if (mealContext == null) return;
    mealFocusApplied = true;
    Scrollable.ensureVisible(
      mealContext,
      alignment: 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _leaveMealDetail() {
    if (widget.focusMealEntry) {
      if (widget.initialAction == 'food') {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/meal-planner');
        }
        return;
      }
      context.go(widget.returnPath ?? '/daily-log');
      return;
    }
    final offset = diaryReturnOffset;
    _updateState(() {
      selectedFood = null;
      mealSearchActive = false;
      diaryReturnOffset = null;
    });
    if (offset == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || mealSearchActive || !scrollController.hasClients) return;
      final position = scrollController.position;
      position.jumpTo(
        offset
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble(),
      );
    });
  }

  void _openDiaryMeal(String type) {
    if (!mealSearchActive && scrollController.hasClients) {
      diaryReturnOffset = scrollController.offset;
    }
    _updateState(() {
      mealType = type;
      selectedFood = null;
      selectedVoiceDraftRevision = null;
      voiceDraft.invalidate();
      mealSearchActive = true;
      foodSearch.clear();
    });
  }

  void _openFoodSearchView() {
    if (!mounted ||
        mealSaving ||
        selectedFood != null ||
        !mealSearchActive ||
        !foodSearch.isAttached ||
        foodSearch.isOpen) {
      return;
    }
    foodSearch.openView();
  }

  Future<void> _openPreferredFoodSearch() async {
    if (!mounted ||
        preferredFoodSearchOpening ||
        mealSaving ||
        selectedFood != null ||
        !mealSearchActive ||
        !foodSearch.isAttached ||
        foodSearch.isOpen) {
      return;
    }
    final visit = ref.read(diaryDateVisitProvider);
    final destination = mealType;
    bool current() =>
        mounted &&
        identical(visit, ref.read(diaryDateVisitProvider)) &&
        destination == mealType &&
        mealSearchActive &&
        selectedFood == null &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    preferredFoodSearchOpening = true;
    try {
      String? enabled;
      try {
        enabled = await ref
            .read(preferencesRepositoryProvider)
            .get('diary.multiAddByDefault');
      } on Object {
        if (current()) _openFoodSearchView();
        return;
      }
      if (!mounted || !current()) return;
      if (enabled != 'true') {
        _openFoodSearchView();
        return;
      }
      final query = foodSearch.text;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => DiaryRouteDay.inheritForOverlay(
            context,
            Consumer(
              builder: (routeContext, routeRef, _) {
                if (!identical(visit, routeRef.watch(diaryDateVisitProvider))) {
                  final route = ModalRoute.of(routeContext);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (route != null && route.isActive) {
                      route.navigator?.removeRoute(route);
                    }
                  });
                  return const SizedBox.shrink();
                }
                return FoodLogPage(
                  initialMealType: destination,
                  initialQuery: query,
                  preferNavigatorPop: true,
                );
              },
            ),
          ),
        ),
      );
    } on Object {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.strings.text('Could not add food'))),
        );
      }
    } finally {
      preferredFoodSearchOpening = false;
    }
  }

  void _openFoodSearchAfterBuild({int attempt = 0, bool preferBasket = false}) {
    if (mealSearchOpenScheduled) return;
    mealSearchOpenScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      mealSearchOpenScheduled = false;
      if (!mounted || selectedFood != null || !mealSearchActive) return;
      if (foodSearch.isAttached) {
        if (preferBasket) {
          _openPreferredFoodSearch();
        } else {
          _openFoodSearchView();
        }
      } else if (attempt < 3) {
        _openFoodSearchAfterBuild(
          attempt: attempt + 1,
          preferBasket: preferBasket,
        );
      }
    });
  }

  Future<void> _applyInitialAction() async {
    if (!mounted || initialActionApplied) return;
    final action = widget.initialAction;
    if (action == null || initialActionInFlight != null) return;
    initialActionApplied = true;
    initialActionInFlight = action;
    try {
      switch (action) {
        case 'food':
          // The planner's recipe title is only a search hint. The user must
          // select a canonical diary food and confirm its portion before save.
          final initialQuery = GoRouterState.of(
            context,
          ).uri.queryParameters['query']?.trim();
          if (initialQuery != null && initialQuery.isNotEmpty) {
            foodSearch.text = initialQuery;
          }
          _updateState(() {
            selectedFood = null;
            mealSearchActive = true;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !mealSearchActive) return;
            _focusMealEntry();
            _openFoodSearchAfterBuild();
          });
        case 'barcode':
          await _scanBarcode();
        case 'voice':
          await _captureMealPhrase();
        case 'photo':
          await _analyzeMealImage(directCamera: widget.directPhotoCapture);
        case 'recovered-photo':
          await _analyzeMealImage(recoveredOnly: true);
        case 'water':
          final origin = Uri.encodeComponent(widget.returnPath ?? '/daily-log');
          context.go(
            '/daily-log/water?from=$origin',
            extra: DiaryRouteDay.fromSelection(context, ref),
          );
        case 'notes':
          final location = Uri(
            path: '/daily-log/body-context',
            queryParameters: {'from': widget.returnPath ?? '/daily-log'},
          ).toString();
          await context.push(
            location,
            extra: DiaryRouteDay.fromSelection(context, ref),
          );
        case 'exercise':
          await _reveal(exerciseSectionKey);
        case 'quick-macros':
          await _quickAddMacros();
      }
    } finally {
      if (initialActionInFlight == action) initialActionInFlight = null;
      if (mounted && widget.initialAction != action) {
        initialActionApplied = false;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _applyInitialAction(),
        );
      } else if (mounted &&
          widget.initialAction == action &&
          const {
            'barcode',
            'voice',
            'photo',
            'recovered-photo',
            'notes',
            'exercise',
            'quick-macros',
          }.contains(action)) {
        // Consume one-shot Quick Add/deep-link actions after their flow has
        // closed. Leaving `action=barcode` (or voice/photo) in the location
        // means selecting the same action again can reuse the same GoRouter
        // page with an unchanged `initialAction`, so didUpdateWidget has no
        // change to dispatch and the user sees only Today. Preserve the safe
        // return destination while clearing the action for the next request.
        final cleanLocation = Uri(
          path: '/daily-log',
          queryParameters: {
            if (widget.returnPath != null) 'from': widget.returnPath!,
          },
        ).toString();
        context.go(
          cleanLocation,
          extra: DiaryRouteDay.fromSelection(context, ref),
        );
      }
    }
  }

  Future<void> _reveal(GlobalKey key) async {
    final target = key.currentContext;
    if (!mounted || target == null) return;
    await Scrollable.ensureVisible(
      target,
      alignment: .08,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _showDiaryCopyOptions() async {
    final selection = await showBilPearlBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const BilSemanticIconBadge(
                kind: BilSemanticIconKind.calendar,
              ),
              title: Text(_tr('Previous day', 'اليوم السابق')),
              subtitle: Text(
                _tr('Copy all meals from yesterday.', 'انسخ جميع وجبات الأمس.'),
              ),
              onTap: () => Navigator.pop(sheetContext, 'previous'),
            ),
            ListTile(
              leading: const BilSemanticIconBadge(
                kind: BilSemanticIconKind.calendar,
              ),
              title: Text(_tr('Choose days', 'اختيار أيام')),
              subtitle: Text(
                _tr(
                  'Copy this diary to one or more dates.',
                  'انسخ هذه اليوميات إلى تاريخ واحد أو أكثر.',
                ),
              ),
              onTap: () => Navigator.pop(sheetContext, 'multiple'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (selection == 'previous') {
      await _copyPreviousDayMeals();
    } else if (selection == 'multiple') {
      await _copyToMultipleDays();
    }
  }
}

final _groupedDiaryQuantity = RegExp(
  r'^[+-]?[0-9٠-٩۰-۹]{1,3}(?:٬[0-9٠-٩۰-۹]{3})+(?:[.,٫][0-9٠-٩۰-۹]+)?$',
);

double? _parsePositiveQuantity(String raw) {
  // The shared normalizer strips Arabic thousands separators. Check their
  // placement first so a malformed grouping cannot silently change quantity.
  if (raw.contains('٬') && !_groupedDiaryQuantity.hasMatch(raw.trim())) {
    return null;
  }
  final value = parseNutritionNumber(raw);
  if (value == null || value < 0.1 || value > 100000) {
    return null;
  }
  return value;
}
