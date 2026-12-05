part of 'food_log_page.dart';

extension _FoodLogBrowseBody on _FoodLogPageState {
  Widget _buildBody(
    BuildContext context,
    AsyncValue<List<Food>> foods, {
    required AsyncValue<List<Food>> popularFoods,
    required AsyncValue<List<Food>> favorites,
    required AsyncValue<List<Food>> recents,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final defaultBrowse = _popularOptions == _defaultPopularOptions;
    final rankedFoods = popularFoods.asData?.value ?? const <Food>[];
    final browseFoods = defaultBrowse && rankedFoods.isEmpty
        ? foods.asData?.value ?? const <Food>[]
        : rankedFoods;
    final rawQuery = search.text.trim();
    final amountOnly =
        MealVoiceCandidateParser.amountOnlyReviewItem(rawQuery) != null;
    final query = rawQuery.toLowerCase();
    final interfaceLocale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final resultLocale = FoodPresentationLocalizer.resultLocaleForQuery(
      query: rawQuery,
      interfaceLocaleTag: interfaceLocale,
    );
    final seen = <int>{};
    List<Food> landingRows(AsyncValue<List<Food>> visible) => visible.isLoading
        ? const <Food>[]
        : (visible.asData?.value ?? const <Food>[])
              .where(
                (food) => food.deletedAt == null && !seen.contains(food.id),
              )
              .take(5)
              .toList(growable: false);
    final landing = query.isEmpty && defaultBrowse;
    final liveFavorites = defaultBrowse
        ? landingRows(favorites)
        : const <Food>[];
    seen.addAll(liveFavorites.map((food) => food.id));
    final liveRecents = defaultBrowse ? landingRows(recents) : const <Food>[];
    seen.addAll(liveRecents.map((food) => food.id));
    final liveBrowse = browseFoods
        .where((food) => food.deletedAt == null && seen.add(food.id))
        .take(30)
        .toList(growable: false);
    final _FoodLogBrowseRows browseRows = _heldBrowseRows == null
        ? (favorites: liveFavorites, recents: liveRecents, browse: liveBrowse)
        : _refreshHeldBrowseRows(foods.asData?.value, rankedFoods);
    final favoriteRows = landing ? browseRows.favorites : const <Food>[];
    final recentRows = landing ? browseRows.recents : const <Food>[];
    final visit = _foodRowVisit;
    final filtered = query.isEmpty
        ? browseRows.browse.map((food) {
            final row = SavedNutritionPickerRow(food);
            return (id: row.id, row: row);
          })
        : (searchResults ?? const <NutritionPickerSearchRow>[])
              .where(
                (food) => FoodPresentationLocalizer.hasSafeSearchDisplayName(
                  name: food.name,
                  arabicName: food.arabicName,
                  localeTag: resultLocale,
                  isCustom: food.isCustom,
                  source: food.sourceLabel,
                  query: rawQuery,
                ),
              )
              .map((row) {
                final food = _openedPreviewFoods[row.id];
                return (
                  id: row.id,
                  row: row is SavedNutritionPickerRow || food == null
                      ? row
                      : SavedNutritionPickerRow(food),
                );
              });
    final searchGuide = _tourVisible && query.isEmpty && addingFoodIds.isEmpty
        ? FirstUseContextCoachmark(
            key: const Key('food-log-search-guide'),
            compact: true,
            title: _foodTourText(
              context,
              en: 'Find something delicious',
              ar: 'ابحث عن طعامك',
              fr: 'Trouvez votre aliment',
              es: 'Encuentra tu alimento',
              tr: 'Yemeğini bul',
            ),
            message: _foodTourText(
              context,
              en: 'Type a food name here. You can always skip this tour.',
              ar: 'اكتب اسم الطعام في البحث. يمكنك تخطي الإرشادات في أي وقت.',
              fr: 'Saisissez un aliment ici. Vous pouvez ignorer le guide.',
              es: 'Escribe un alimento aquí. Puedes omitir esta guía.',
              tr: 'Yiyecek adını yaz. Rehberi istediğin an atlayabilirsin.',
            ),
            icon: Icons.search_rounded,
            onSkip: _dismissFoodTour,
            skipKey: const Key('food-log-search-guide-skip'),
          )
        : null;
    final chooseGuide =
        _tourVisible &&
            query.isNotEmpty &&
            filtered.isNotEmpty &&
            addingFoodIds.isEmpty &&
            _openingPreview == null
        ? FirstUseContextCoachmark(
            key: const Key('food-log-choose-guide'),
            compact: true,
            title: _foodTourText(
              context,
              en: 'Choose the right food',
              ar: 'اختر الطعام الصحيح',
              fr: 'Choisissez le bon aliment',
              es: 'Elige el alimento correcto',
              tr: 'Doğru yiyeceği seç',
            ),
            message: _foodTourText(
              context,
              en: 'Tap + next to a matching food. Review the serving before saving.',
              ar: 'اضغط + بجانب الطعام المناسب، ثم راجع الكمية قبل الحفظ.',
              fr: 'Touchez + à côté de l’aliment, puis vérifiez la portion.',
              es: 'Toca + junto al alimento y revisa la porción.',
              tr: 'Yiyeceğin yanındaki + simgesine dokun, porsiyonu kontrol et.',
            ),
            icon: Icons.touch_app_rounded,
            accent: const Color(0xFF9BCBFF),
            onSkip: _dismissFoodTour,
            skipKey: const Key('food-log-choose-guide-skip'),
          )
        : null;
    if (_savedLibraryTab case final tab?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildFoodLibraryTabs(context),
          Expanded(
            child: SavedNutritionLibraryContent(
              key: ValueKey(tab),
              tab: tab,
              diaryMealType: mealType,
              searchQuery: search.text,
            ),
          ),
        ],
      );
    }
    return ListView(
      key: const Key('food-log-reference-page'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        if (_savedMealReceipt case final receipt?) ...[
          SavedMealConfirmationCard(
            receipt: receipt,
            onDismiss: _clearSavedMealReceipt,
          ),
          const SizedBox(height: 12),
        ],
        FirstUseTargetGuide(
          guide: searchGuide,
          focusTarget: _searchGuideIcon,
          child: SearchBar(
            key: const Key('food-log-search'),
            controller: search,
            hintText: _t(context, _searchHintKey()),
            leading: Icon(
              key: _searchGuideIcon,
              Icons.search_rounded,
              color: scheme.primary,
            ),
            elevation: const WidgetStatePropertyAll(0),
            backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
            side: WidgetStatePropertyAll(
              BorderSide(color: scheme.primary.withValues(alpha: .18)),
            ),
            shape: const WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(22)),
              ),
            ),
            trailing: [
              if (search.text.isNotEmpty)
                IconButton(
                  tooltip: _t(context, 'Clear'),
                  onPressed: () {
                    search.clear();
                    _scheduleSearch('');
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
            onChanged: _scheduleSearch,
          ),
        ),
        _buildFoodLibraryTabs(context),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('food-log-type-meal'),
            onPressed: () => _captureMealPhrase(typed: true),
            icon: const Icon(Icons.keyboard_alt_outlined),
            label: Text(
              amountOnly
                  ? nutritionEntryText(context, 'Review amount', 'راجع الكمية')
                  : typedMealLabel(context),
            ),
          ),
        ),
        FirstUseTargetGuide(
          onTargetActivated: () {
            if (_postSaveGuide) _updateState(() => _postSaveGuide = false);
          },
          guide:
              _postSaveGuide &&
                  _postSaveOwner ==
                      ref.read(preferencesRepositoryProvider).localOwnerId
              ? FirstUseContextCoachmark(
                  key: const Key('food-log-success-guide'),
                  compact: true,
                  title: _foodTourText(
                    context,
                    en: 'First food logged!',
                    ar: 'تم تسجيل أول طعام!',
                    fr: 'Premier aliment enregistré !',
                    es: '¡Primera comida registrada!',
                    tr: 'İlk yiyecek kaydedildi!',
                  ),
                  message: _foodTourText(
                    context,
                    en: 'These real buttons let you log with search, voice or a reviewed meal photo. Open Diary to review each day.',
                    ar: 'هذه الأزرار لتسجيل الطعام بالبحث أو الصوت أو صورة تراجعها أولًا. افتح السجل لمراجعة أيامك.',
                    fr: 'Utilisez la recherche, la voix ou une photo vérifiée. Ouvrez le journal pour consulter les jours.',
                    es: 'Usa búsqueda, voz o una foto revisada. Abre el diario para ver tus días.',
                    tr: 'Arama, ses veya incelenen fotoğrafla kaydet. Günlerini görmek için günlüğü aç.',
                  ),
                  onSkip: () => _updateState(() => _postSaveGuide = false),
                  skipKey: const Key('food-log-success-guide-skip'),
                )
              : null,
          child: _buildActions(context),
        ),
        if (searchLoading) ...[
          const SizedBox(height: 8),
          const BilFeatureWelcomeStatus(),
        ],
        const SizedBox(height: 14),

        if (favoriteRows.isNotEmpty) ...[
          Text(_foodTourText(context, en: 'Favorites', ar: 'المفضّلة')),
          for (final food in favoriteRows)
            _buildFoodTile(
              context,
              SavedNutritionPickerRow(food),
              localeTag: interfaceLocale,
              origin: (
                row: (
                  _FoodLogRowGroup.favorite,
                  SavedNutritionPickerRow(food).id,
                ),
                visit: visit,
                browseRows: browseRows,
              ),
            ),
        ],
        if (recentRows.isNotEmpty) ...[
          Text(context.strings.text(FoodLogRuntimeCopy.recentFoods)),
          for (final food in recentRows)
            _buildFoodTile(
              context,
              SavedNutritionPickerRow(food),
              localeTag: interfaceLocale,
              origin: (
                row: (
                  _FoodLogRowGroup.recent,
                  SavedNutritionPickerRow(food).id,
                ),
                visit: visit,
                browseRows: browseRows,
              ),
            ),
        ],
        if (amountOnly)
          Text(
            nutritionEntryText(
              context,
              'Choose a food for this amount.',
              'اختر طعامًا لهذه الكمية.',
            ),
          )
        else
          Row(
            key: const Key('food-log-results-heading'),
            children: [
              Expanded(
                child: Text(
                  query.isEmpty
                      ? _t(context, 'Most popular')
                      : _foodTourText(
                          context,
                          en: 'Search results',
                          ar: 'نتائج البحث',
                          fr: 'Résultats de recherche',
                          es: 'Resultados de búsqueda',
                          tr: 'Arama sonuçları',
                        ),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
              ),
              if (query.isEmpty)
                IconButton(
                  key: const Key('food-log-popular-options'),
                  tooltip: _popularOptionsLabel(context),
                  isSelected: !defaultBrowse,
                  icon: const Icon(Icons.tune_rounded),
                  onPressed: _choosePopularOptions,
                ),
            ],
          ),
        if (!amountOnly && query.isNotEmpty)
          DiaryRecipeSearchSuggestion(
            key: const Key('food-log-recipe-suggestion'),
            mealType: mealType,
            query: query,
          ),
        // An in-flight query must never flash a false "no foods" page.
        if (!searchLoading && searchIncomplete) const DiarySearchIncomplete(),
        if (query.isEmpty &&
            !defaultBrowse &&
            _heldBrowseRows == null &&
            popularFoods.isLoading)
          const BilFeatureWelcomeStatus(key: Key('food-log-popular-loading')),
        if (!amountOnly &&
            !searchLoading &&
            !searchIncomplete &&
            filtered.isEmpty &&
            favoriteRows.isEmpty &&
            recentRows.isEmpty)
          if (landing && foods.isLoading)
            const BilFeatureWelcomeStatus()
          else if (landing && foods.hasError)
            TextButton(
              onPressed: () => ref.invalidate(foodsProvider),
              child: Text(_t(context, 'Retry')),
            )
          else if (query.isNotEmpty || defaultBrowse)
            _buildEmptyState(context)
          else if (!popularFoods.isLoading)
            _buildPopularStatus(context, unavailable: popularFoods.hasError),
        if (filtered.isNotEmpty)
          for (final food in filtered)
            _buildFoodTile(
              context,
              food.row,
              localeTag: query.isEmpty ? interfaceLocale : resultLocale,
              origin: (
                row: (
                  query.isEmpty
                      ? _FoodLogRowGroup.browse
                      : _FoodLogRowGroup.search,
                  food.id,
                ),
                visit: visit,
                browseRows: browseRows,
              ),
              guide: food.id == filtered.first.id ? chooseGuide : null,
            ),
      ],
    );
  }

  // A local recency write may reorder or temporarily reload the providers.
  // Keep the visible shelf and order for this visit and refresh its row data
  // when the existing catalog stream has resolved.
  _FoodLogBrowseRows _refreshHeldBrowseRows(
    List<Food>? catalog,
    List<Food> ranked,
  ) {
    final held = _heldBrowseRows!;
    if (catalog == null) return held;
    final current = {
      for (final food in [...ranked, ...catalog]) food.id: food,
    };
    List<Food> refresh(List<Food> rows) =>
        rows.map((food) => current[food.id]).nonNulls.toList(growable: false);
    return (
      favorites: refresh(held.favorites),
      recents: refresh(held.recents),
      browse: refresh(held.browse),
    );
  }

  Widget _buildFoodLibraryTabs(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('food-log-library-tabs'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          for (final tab in <SavedNutritionLibraryTab?>[
            null,
            ...SavedNutritionLibraryTab.values,
          ])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                key: Key('food-log-tab-${tab?.name ?? 'all'}'),
                selected: _savedLibraryTab == tab,
                showCheckmark: false,
                label: Text(tab?.label(context) ?? _t(context, 'All')),
                onSelected: (_) {
                  if (_savedLibraryTab != tab) {
                    _updateState(() {
                      _savedLibraryTab = tab;
                      _resetFoodRowVisit();
                    });
                  }
                },
              ),
            ),
        ],
      ),
    );
  }

  String _foodTourText(
    BuildContext context, {
    required String en,
    required String ar,
    String? fr,
    String? es,
    String? tr,
  }) => switch (Localizations.localeOf(context).languageCode) {
    'ar' => ar,
    'fr' => fr ?? en,
    'es' => es ?? en,
    'tr' => tr ?? en,
    _ => en,
  };

  String _searchHintKey() => FoodLogRuntimeCopy.searchHint;
}
