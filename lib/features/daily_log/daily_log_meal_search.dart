part of 'daily_log_page.dart';

extension _DailyLogMealSearchPresentation on _DailyLogPageState {
  Widget _searchResultList(Key key, List<Widget> children) =>
      NotificationListener<UserScrollNotification>(
        onNotification: (notification) {
          pendingResultReturn = null;
          return false;
        },
        child: ListView(
          key: key,
          controller: foodResultScroll,
          padding: EdgeInsets.zero,
          children: children,
        ),
      );
  Widget _mealSearchLanding(SearchController controller, String locale) {
    final repository = ref.read(foodRepositoryProvider);
    return Consumer(
      builder: (context, ref, _) {
        List<Food> ready(AsyncValue<List<Food>> foods) => foods.isLoading
            ? const <Food>[]
            : foods.asData?.value ?? const <Food>[];
        final favorites = ready(ref.watch(favoriteFoodsProvider));
        final recents = ready(ref.watch(recentFoodsProvider));
        final seen = <int>{};
        List<Food> visible(List<Food> foods) => foods
            .where(
              (food) =>
                  food.deletedAt == null &&
                  FoodPresentationLocalizer.hasSafeSearchDisplayName(
                    name: food.name,
                    arabicName: food.arabicName,
                    localeTag: locale,
                    isCustom: food.isCustom,
                    source: food.source,
                  ) &&
                  seen.add(food.id),
            )
            .take(5)
            .toList(growable: false);
        final recentFavorites = visible(favorites);
        final recentFoods = visible(recents);
        bool current() =>
            mounted &&
            controller.text.trim().isEmpty &&
            identical(repository, this.ref.read(foodRepositoryProvider));
        Widget section(String label, List<Food> foods) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 2),
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
            for (final food in foods)
              _mealSearchFoodTile(
                food: SavedNutritionPickerRow(food),
                controller: controller,
                languageCode: locale,
                current: current,
              ),
          ],
        );
        return _searchResultList(const Key('daily-meal-search-landing'), [
          ListTile(
            key: const Key('daily-meal-type-phrase'),
            leading: const Icon(Icons.keyboard_alt_outlined),
            title: Text(typedMealLabel(context)),
            onTap: current() ? () => _captureMealPhrase(typed: true) : null,
          ),
          DiarySavedRecipesButton(
            mealType: mealType,
            onSaved: () {
              if (current() && controller.isAttached && controller.isOpen) {
                controller.closeView(null);
              }
            },
          ),
          if (recentFavorites.isNotEmpty)
            section(_tr('Favorites', 'المفضّلة'), recentFavorites),
          if (recentFoods.isNotEmpty)
            section(_tr('Recent foods', 'الأطعمة الأخيرة'), recentFoods),
        ]);
      },
    );
  }

  Iterable<Widget> _mealQuerySuggestions(
    SearchController controller,
    String query,
    String locale,
  ) {
    final generation = ++mealSearchGeneration;
    final effectiveQuery = query.trim();
    if (pendingResultReturn?.query != effectiveQuery) {
      pendingResultReturn = null;
    }
    if (effectiveQuery.isEmpty) return const <Widget>[];
    if (MealVoiceCandidateParser.amountOnlyReviewItem(effectiveQuery) != null) {
      _mealSearchVisible = const [];
      return [
        _searchResultList(const Key('daily-meal-amount-only'), [
          ListTile(
            leading: const Icon(Icons.keyboard_alt_outlined),
            title: Text(_tr('Review amount', 'راجع الكمية')),
            subtitle: Text(
              _tr('Choose a food for this amount.', 'اختر طعامًا لهذه الكمية.'),
            ),
            onTap: () {
              if (mounted &&
                  generation == mealSearchGeneration &&
                  controller.text.trim() == effectiveQuery) {
                _captureMealPhrase(typed: true);
              }
            },
          ),
        ]),
      ];
    }
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final retained = identical(_mealResultsAuthority, authority)
        ? authority.retainPickerMatches(_mealSearchVisible, effectiveQuery)
        : const <NutritionPickerSearchRow>[];
    _mealSearchVisible = retained;
    _mealResultsAuthority = authority;
    bool current() =>
        mounted &&
        generation == mealSearchGeneration &&
        controller.text.trim() == effectiveQuery &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider));
    return <Widget>[
      StreamBuilder<DiaryFoodSearchStatus>(
        key: ValueKey((authority, generation, effectiveQuery)),
        stream: diaryFoodSearchStatuses(
          authority.searchWithPreviewsProgressively(effectiveQuery, limit: 20),
        ),
        builder: (context, snapshot) {
          if (!current()) return const SizedBox.shrink();
          final pending = snapshot.connectionState != ConnectionState.done;
          final incomplete = snapshot.data?.incomplete ?? false;
          final received = snapshot.data?.rows;
          if (received != null) {
            if (!pending && !incomplete) {
              _mealSearchVisible = received;
            } else if (received.isNotEmpty) {
              _mealSearchVisible = mergeRetainedNutritionPreviewRows(
                received,
                retained,
                limit: 20,
              );
            }
          }
          final bookmark = pendingResultReturn;
          if (bookmark != null && snapshot.hasData) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!current() ||
                  pendingResultReturn != bookmark ||
                  foodResultScroll.positions.length != 1) {
                return;
              }
              final position = foodResultScroll.position;
              if (pending && position.maxScrollExtent < bookmark.offset) return;
              pendingResultReturn = null;
              position.jumpTo(
                bookmark.offset.clamp(0.0, position.maxScrollExtent).toDouble(),
              );
            });
          }
          return _searchResultList(const Key('daily-meal-search-results'), [
            DiarySavedRecipesButton(
              key: const Key('daily-log-result-recipes'),
              mealType: mealType,
              searchQuery: effectiveQuery,
              onSaved: () {
                if (current() && controller.isAttached && controller.isOpen) {
                  controller.closeView(null);
                }
              },
            ),
            DiaryRecipeSearchSuggestion(
              key: const Key('daily-log-recipe-suggestion'),
              mealType: mealType,
              query: effectiveQuery,
              isSearchCurrent: current,
              onSaved: () {
                if (current() && controller.isAttached && controller.isOpen) {
                  controller.closeView(null);
                }
              },
            ),
            if (pending) const _DailyMealSearchPending(),
            if (!pending && incomplete) const DiarySearchIncomplete(),
            ..._mealSuggestionTiles(
              controller,
              effectiveQuery,
              locale,
              _mealSearchVisible,
              showEmpty: !pending && !incomplete,
              current: current,
            ),
          ]);
        },
      ),
    ];
  }

  Iterable<Widget> _mealSuggestionTiles(
    SearchController controller,
    String effectiveQuery,
    String locale,
    List<NutritionPickerSearchRow> results, {
    required bool showEmpty,
    required bool Function() current,
  }) {
    final resultLocale = FoodPresentationLocalizer.resultLocaleForQuery(
      query: effectiveQuery,
      interfaceLocaleTag: locale,
    );
    if (results.isEmpty) {
      if (!showEmpty) return const <Widget>[];
      final correction = _DailyLogPageState._searchAssistance
          .explicitCorrectionFor(effectiveQuery);
      return <Widget>[
        if (correction != null)
          ListTile(
            leading: const BilSemanticIconBadge(
              kind: BilSemanticIconKind.foodSearch,
              iconOverride: Icons.auto_fix_high,
              appleIconOverride: Icons.auto_fix_high,
            ),
            title: Text('${_mealCopy('didYouMean')} $correction?'),
            onTap: () {
              controller.text = correction;
              _openFoodSearchView();
            },
          ),
        ListTile(
          leading: const Icon(Icons.search_off_rounded),
          title: Text(_mealCopy('noResult')),
        ),
        ListTile(
          key: const Key('daily-search-open-food-catalog'),
          leading: const BilSemanticIconBadge(
            kind: BilSemanticIconKind.foodSearch,
          ),
          title: Text(_mealCopy('openFoodLibrary')),
          trailing: const BilNavigationFeedback(
            child: Icon(Icons.arrow_forward_ios_rounded, size: 16),
          ),
          onTap: () {
            controller.closeView(effectiveQuery);
            context.push('/foods');
          },
        ),
      ];
    }
    final uniqueResults = <NutritionPickerSearchRow>[];
    final identities = <String>{};
    for (final food in results) {
      if (!FoodPresentationLocalizer.hasSafeSearchDisplayName(
        name: food.name,
        arabicName: food.arabicName,
        localeTag: resultLocale,
        isCustom: food.isCustom,
        source: food.sourceLabel,
      )) {
        continue;
      }
      if (identities.add(food.id)) uniqueResults.add(food);
    }
    if (uniqueResults.isEmpty) {
      if (!showEmpty) return const <Widget>[];
      return <Widget>[
        ListTile(
          leading: const Icon(Icons.translate_rounded),
          title: Text(_mealCopy('noResult')),
        ),
        ListTile(
          key: const Key('daily-search-open-food-catalog'),
          leading: const BilSemanticIconBadge(
            kind: BilSemanticIconKind.foodSearch,
          ),
          title: Text(_mealCopy('openFoodLibrary')),
          trailing: const BilNavigationFeedback(
            child: Icon(Icons.arrow_forward_ios_rounded, size: 16),
          ),
          onTap: () {
            controller.closeView(effectiveQuery);
            context.push('/foods');
          },
        ),
      ];
    }
    return uniqueResults.map(
      (food) => _mealSearchFoodTile(
        food: food,
        controller: controller,
        languageCode: resultLocale,
        current: current,
      ),
    );
  }

  Widget _mealSearchFoodTile({
    required NutritionPickerSearchRow food,
    required SearchController controller,
    required String languageCode,
    required bool Function() current,
  }) {
    final displayName = _displayFoodName(food, languageCode);
    final servingSize = intl.NumberFormat.decimalPattern(
      languageCode,
    ).format(food.servingSize);
    final servingText = FoodPresentationLocalizer.browseServingText(
      amount: servingSize,
      unit: food.servingUnit,
      localeTag: languageCode,
    );
    final caloriesUnit = FoodPresentationLocalizer.servingUnit(
      'kcal',
      languageCode,
    );
    final calories = switch (food) {
      SavedNutritionPickerRow(food: final stored) =>
        NutrientEvidenceMask.contains(
              stored.nutrientEvidenceMask,
              TrackedNutrient.calories,
            )
            ? stored.calories
            : null,
      _ => food.knownValue(FoodNutrient.calories),
    };
    final generation = mealSearchGeneration;
    final nameDirection = intl.Bidi.detectRtlDirectionality(displayName)
        ? TextDirection.rtl
        : TextDirection.ltr;
    final scheme = Theme.of(context).colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(1) >= 1.35;

    Widget foodIdentity({required bool unavailable}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: nameDirection,
          children: [
            Flexible(
              child: GoogleFoodNameText(
                name: food.name,
                arabicName: food.arabicName,
                localeTag: languageCode,
                isCustom: food.isCustom,
                source: food.sourceLabel,
                textDirection: nameDirection,
                maxLines: largeText ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (food.verified) ...[
              const SizedBox(width: 7),
              const KeyedSubtree(
                key: Key('daily-search-verified-food-badge'),
                child: Icon(
                  Icons.verified_rounded,
                  size: 19,
                  color: Color(0xFF56C878),
                ),
              ),
            ],
          ],
        ),
        if (calories != null || servingText != null) ...[
          const SizedBox(height: 3),
          Text(
            '${calories == null ? '' : '${calories.round()} $caloriesUnit'}'
            '${calories != null && servingText != null ? ' · ' : ''}'
            '${servingText ?? ''}',
            maxLines: largeText ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            textDirection: nameDirection,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
        if (unavailable)
          Semantics(
            liveRegion: true,
            child: Text(context.strings.text('Could not add food')),
          ),
      ],
    );

    void select() {
      if (current()) {
        _selectMealSearchRow(food, controller, displayName, current);
      }
    }

    Widget addControl({required bool pending}) => Semantics(
      key: const Key('daily-search-add-food-action'),
      button: true,
      label: _mealCopy('add'),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: pending ? null : select,
          child: SizedBox.square(
            dimension: largeText ? 58 : 54,
            child: pending
                ? const BilFeatureWelcomeStatus()
                : Icon(
                    Icons.add_rounded,
                    size: largeText ? 32 : 30,
                    color: scheme.primary,
                  ),
          ),
        ),
      ),
    );

    return ValueListenableBuilder<_MealPreviewFeedback?>(
      key: ValueKey('daily-search-food-${food.id}'),
      valueListenable: _mealPreviewFeedback,
      builder: (context, feedback, _) {
        final applies =
            feedback != null &&
            feedback.foodId == food.id &&
            feedback.generation == generation &&
            identical(feedback.route, ModalRoute.of(context));
        final unavailable = applies && feedback.unavailable;
        final pending = applies && !feedback.unavailable;
        return BilPearlMaterialCard(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          elevation: 0,
          color: scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: pending ? null : select,
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                18,
                largeText ? 14 : 11,
                12,
                largeText ? 14 : 11,
              ),
              child: largeText
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        foodIdentity(unavailable: unavailable),
                        const SizedBox(height: 10),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: addControl(pending: pending),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: foodIdentity(unavailable: unavailable)),
                        const SizedBox(width: 12),
                        addControl(pending: pending),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  String _displayFoodName(NutritionPickerSearchRow food, String languageCode) {
    return FoodPresentationLocalizer.foodName(
      name: food.name,
      arabicName: food.arabicName,
      localeTag: languageCode,
      isCustom: food.isCustom,
      source: food.sourceLabel,
      allowCloudTranslation: true,
    );
  }

  Future<void> _selectMealSearchRow(
    NutritionPickerSearchRow row,
    SearchController controller,
    String displayName,
    bool Function() isSearchCurrent,
  ) async {
    if (!isSearchCurrent() || !controller.isAttached || !controller.isOpen) {
      return;
    }
    final scrollPosition = foodResultScroll.positions.singleOrNull;
    final resultContext = scrollPosition?.context.notificationContext;
    if (scrollPosition == null || resultContext == null) return;
    final route = ModalRoute.of(resultContext);
    if (route is! PopupRoute<dynamic> || !route.isCurrent) return;

    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final date = ref.read(selectedLogDateProvider);
    final meal = mealType;
    final voiceRevision = voiceDraft.revision;
    final query = controller.text.trim();
    final generation = mealSearchGeneration;
    final offset = scrollPosition.pixels;
    final previous = _mealPreviewFeedback.value;
    if (previous != null &&
        !previous.unavailable &&
        previous.generation == generation &&
        identical(previous.diaryVisit, diaryVisit) &&
        identical(previous.route, route)) {
      return;
    }
    if (row case SavedNutritionPickerRow(:final food)) {
      if (food.deletedAt == null) {
        await _selectFood(food, controller, displayName, route, offset);
      }
      return;
    }

    final token = Object();
    _MealPreviewFeedback feedback({required bool unavailable}) => (
      route: route,
      generation: generation,
      diaryVisit: diaryVisit,
      foodId: row.id,
      token: token,
      unavailable: unavailable,
    );
    bool attemptIsActive() =>
        identical(_mealPreviewFeedback.value?.token, token);
    bool current() =>
        mounted &&
        attemptIsActive() &&
        isSearchCurrent() &&
        controller.isAttached &&
        controller.isOpen &&
        controller.text.trim() == query &&
        route.isCurrent &&
        generation == mealSearchGeneration &&
        meal == mealType &&
        voiceRevision == voiceDraft.revision &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        date == ref.read(selectedLogDateProvider);

    _mealPreviewFeedback.value = feedback(unavailable: false);
    try {
      final food = await authority.resolvePickerRow(row, isCurrent: current);
      if (!current()) return;
      if (food == null) {
        _mealPreviewFeedback.value = feedback(unavailable: true);
        return;
      }
      _mealPreviewFeedback.value = null;
      await _selectFood(food, controller, displayName, route, offset);
    } finally {
      if (mounted &&
          attemptIsActive() &&
          _mealPreviewFeedback.value?.unavailable != true) {
        _mealPreviewFeedback.value = null;
      }
    }
  }

  Future<void> _selectFood(
    Food food,
    SearchController controller,
    String displayName,
    PopupRoute<dynamic> route,
    double returnOffset,
  ) async {
    final returnQuery = controller.text.trim();
    selectedResultOffset = returnOffset;
    pendingResultReturn = null;
    final voicePortion = voiceDraft.massFor(
      query: returnQuery,
      foodServingUnit: food.servingUnit,
    );
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final lookup = _prepareFoodSelection(food, voicePortion: voicePortion);
    controller.closeView(returnQuery.isEmpty ? displayName : returnQuery);
    await route.completed;
    if (!mounted || selectedFood != food) return;
    _focusMealEntry();
    await _loadDocumentedCountServing(food, authority, lookup);
  }

  Object _prepareFoodSelection(
    Food food, {
    ({double amount, String unit})? voicePortion,
    double? barcodeServingMl,
  }) {
    final lookup = Object();
    final diaryVisit = ref.read(diaryDateVisitProvider);
    _updateState(() {
      selectedFood = food;
      selectedFoodVisit = diaryVisit;
      selectedFoodCountServing = null;
      countServingLookup = lookup;
      selectedVoiceDraftRevision = voicePortion == null
          ? null
          : voiceDraft.revision;
      if (voicePortion != null) {
        mealQuantityUnit = voicePortion.unit;
        quantity.text = voicePortion.amount.toString();
        return;
      }
      final initialQuantity = food.servingUnit == 'ml'
          ? barcodeServingMl ?? food.servingSize
          : food.servingSize;
      final labelPortion = _reviewFoodPortion(
        food,
        initialQuantity,
        unit: food.servingUnit,
      );
      final usesMass = labelPortion?.quantityInGrams ?? false;
      mealQuantityUnit = usesMass ? 'g' : food.servingUnit;
      quantity.text = _foodPortionInputText(
        usesMass ? labelPortion!.quantity : initialQuantity,
      );
    });
    return lookup;
  }

  Future<void> _loadDocumentedCountServing(
    Food food,
    FoodRuntimeSearchAuthority authority,
    Object lookup,
  ) async {
    final serving = await authority.documentedCountServingFor(food);
    if (serving != null &&
        mounted &&
        identical(lookup, countServingLookup) &&
        selectedFood == food &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider))) {
      _updateState(() => selectedFoodCountServing = serving);
    }
  }
}

/// A real search with no usable result yet must not claim it has finished.
/// The shared operation indicator remains neutral grey in every locale/theme.
class _DailyMealSearchPending extends StatelessWidget {
  const _DailyMealSearchPending();

  @override
  Widget build(BuildContext context) => const Padding(
    key: Key('daily-search-pending'),
    padding: EdgeInsets.all(20),
    child: BilFeatureWelcomeStatus(),
  );
}
