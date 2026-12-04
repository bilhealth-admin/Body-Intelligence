part of 'bil_workout_routines_page.dart';

extension _WorkoutLibrarySurface on _BilWorkoutRoutinesPageState {
  Future<void> _showBrowseFilters() async {
    FocusScope.of(context).unfocus();
    final selection =
        await showBilPearlBottomSheet<
          (_WorkoutLibraryScope, _WorkoutPresenterFilter)
        >(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (sheetContext) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              24 + MediaQuery.viewPaddingOf(sheetContext).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _workoutHubCopy(sheetContext, 'Filters'),
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final scope in _WorkoutLibraryScope.values)
                      ChoiceChip(
                        key: ValueKey('workout-scope-${scope.name}'),
                        selected: _scope == scope,
                        label: Text(_scopeLabel(sheetContext, scope)),
                        onSelected: (_) => Navigator.of(
                          sheetContext,
                        ).pop((scope, _presenterFilter)),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                _WorkoutPresenterFilterPanel(
                  value: _presenterFilter,
                  onChanged: (value) =>
                      Navigator.of(sheetContext).pop((_scope, value)),
                ),
              ],
            ),
          ),
        );
    if (!mounted || selection == null) return;
    final (scope, presenter) = selection;
    _mutateWorkoutLibrary(() {
      if (_scope != scope) _category = null;
      _scope = scope;
      _presenterFilter = presenter;
    });
  }

  String _scopeLabel(BuildContext context, _WorkoutLibraryScope scope) =>
      switch (scope) {
        _WorkoutLibraryScope.all => _workoutHubCopy(context, 'All workouts'),
        _WorkoutLibraryScope.gym => _workoutHubCopy(context, 'Gym'),
        _WorkoutLibraryScope.home => _workoutHubCopy(context, 'Home'),
      };

  Widget _buildLibrary(
    List<WellnessContentItem> items,
    GymSixMonthPlan gymPlan,
  ) {
    final rights = ref.watch(verifiedSubscriptionAccessProvider);
    final subscription = _usableVerifiedSubscription(rights);
    final verified =
        subscription?.authority == EntitlementAuthority.verifiedServer;
    final premiumUnlocked = verified && subscription?.plan != CommercePlan.free;
    final storefrontPlan = ref.watch(storefrontTargetPlanProvider).value;
    const premiumTier = 'Premium';
    Future<void> openPremium() async {
      final latest = ref.read(verifiedSubscriptionAccessProvider);
      final active = _usableVerifiedSubscription(latest);
      if (active?.authority != EntitlementAuthority.verifiedServer) {
        // This is a separate protected feature, not proof of a Free member.
        if (!latest.isLoading) {
          ref.invalidate(verifiedSubscriptionStateProvider);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _copy(
                context,
                latest.isLoading
                    ? 'Checking subscription'
                    : 'Subscription check unavailable',
                latest.isLoading
                    ? 'جارٍ التحقق من الاشتراك'
                    : 'تعذر التحقق من الاشتراك',
              ),
            ),
          ),
        );
        return;
      }
      Future<void> showPlans() async {
        await context.push<void>(
          ref.read(storefrontTargetPlanProvider).value ==
                  CommercePlan.premiumAiCoach
              ? '/plans?focus=boost'
              : '/plans?focus=subscription',
        );
      }

      if (active?.plan == CommercePlan.free) {
        await showVerifiedFreeFeatureUpgradePreview(
          context,
          ref,
          feature: PremiumGateFeature.workoutLibrary,
          tier: storefrontPlan == CommercePlan.premiumAiCoach
              ? 'BIL PREMIUM AI COACH'
              : 'BIL PREMIUM',
          onVerifiedConfirm: showPlans,
        );
        return;
      }
      await showPlans();
    }

    final exploring = _tabs.index == 0;
    final showingAll = _scope == _WorkoutLibraryScope.all;
    final showVideoPackNotice =
        showingAll && !items.any((item) => item.videoMedia != null);
    final selectedItems = !exploring
        ? items.where((item) => _routineIds.contains(item.stableId))
        : switch (_scope) {
            _WorkoutLibraryScope.all => items,
            _WorkoutLibraryScope.gym => items.where(
              (item) => item.releaseBundleId != 'home-training',
            ),
            _WorkoutLibraryScope.home => items.where(
              (item) => item.releaseBundleId == 'home-training',
            ),
          };
    final categoryOrders = <String, int>{};
    for (final item in selectedItems) {
      final category = item.category?.trim();
      if (category == null || category.isEmpty) continue;
      final order = item.categoryOrder ?? 1 << 30;
      final current = categoryOrders[category];
      if (current == null || order < current) categoryOrders[category] = order;
    }
    final categories = categoryOrders.keys.toList()
      ..sort((left, right) {
        final order = categoryOrders[left]!.compareTo(categoryOrders[right]!);
        return order == 0 ? left.compareTo(right) : order;
      });
    if (exploring && _category != null && !categories.contains(_category)) {
      _category = null;
    }
    final query = exploring ? _query.trim() : '';
    final visible = selectedItems
        .where((item) {
          if (exploring &&
              !showingAll &&
              _category != null &&
              item.category?.trim() != _category) {
            return false;
          }
          if (exploring && !_matchesWorkoutPresenter(item, _presenterFilter)) {
            return false;
          }
          if (query.isEmpty) return true;
          return workoutDiscoveryMatchesQuery(item, query);
        })
        .toList(growable: false);

    return BilRefreshIndicator(
      onRefresh: () async => _reload(),
      child: CustomScrollView(
        key: ValueKey('workout-library-tab-${_tabs.index}'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (exploring)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.offline) ...[
                      _OfflineInstalledBanner(
                        hasInstalledItems: items.isNotEmpty,
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (showVideoPackNotice)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              WorkoutRoutinesStateCopy.of(
                                context,
                              ).previewExplanation,
                              key: const ValueKey(
                                'workout-video-pack-not-installed',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            FilledButton.tonalIcon(
                              key: const ValueKey(
                                'workout-verified-packs-action',
                              ),
                              onPressed: () =>
                                  context.push('/wellness/content-packs'),
                              icon: const Icon(
                                Icons.download_for_offline_outlined,
                              ),
                              label: Text(
                                WorkoutRoutinesStateCopy.of(
                                  context,
                                ).manageReviewedPacks,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      key: const ValueKey('workout-video-library-header'),
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: (value) =>
                                _mutateWorkoutLibrary(() => _query = value),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search_rounded),
                              hintText: _copy(
                                context,
                                'Search verified workouts',
                                'ابحث في التمارين',
                              ),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: _copy(context, 'Clear', 'مسح'),
                                      onPressed: () {
                                        _searchController.clear();
                                        _mutateWorkoutLibrary(
                                          () => _query = '',
                                        );
                                      },
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          key: const ValueKey('workout-library-filter'),
                          tooltip: _workoutHubCopy(context, 'Filters'),
                          isSelected:
                              !showingAll ||
                              _presenterFilter != _WorkoutPresenterFilter.all,
                          icon: const Icon(Icons.tune_rounded),
                          selectedIcon: const Icon(Icons.filter_list_alt),
                          onPressed: _showBrowseFilters,
                        ),
                      ],
                    ),
                    if (!showingAll ||
                        _presenterFilter != _WorkoutPresenterFilter.all)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (!showingAll)
                              InputChip(
                                label: Text(_scopeLabel(context, _scope)),
                                onDeleted: () => _mutateWorkoutLibrary(() {
                                  _scope = _WorkoutLibraryScope.all;
                                  _category = null;
                                }),
                              ),
                            if (_presenterFilter != _WorkoutPresenterFilter.all)
                              InputChip(
                                label: Text(
                                  _presenterFilterChoice(
                                    context,
                                    _presenterFilter,
                                  ),
                                ),
                                onDeleted: () => _mutateWorkoutLibrary(
                                  () => _presenterFilter =
                                      _WorkoutPresenterFilter.all,
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (!showingAll && categories.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 42,
                        child: ListView(
                          key: const ValueKey('workout-category-list'),
                          scrollDirection: Axis.horizontal,
                          children: [
                            _CategoryChip(
                              label: _copy(context, 'All', 'الكل'),
                              selected: _category == null,
                              onSelected: () =>
                                  _mutateWorkoutLibrary(() => _category = null),
                            ),
                            for (final category in categories)
                              _CategoryChip(
                                label: _workoutCategoryFilterLabel(
                                  context,
                                  category,
                                ),
                                selected: _category == category,
                                onSelected: () => _mutateWorkoutLibrary(
                                  () => _category = category,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (exploring && visible.isEmpty && items.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              sliver: SliverToBoxAdapter(
                child: _WorkoutMetadataPreviews(
                  offline: widget.offline,
                  showPackDetails: !showVideoPackNotice,
                  onCardio: () => context.push(
                    '/wellness/workouts/log?category=Cardio',
                    extra: _diaryEntry,
                  ),
                  onStrength: () => context.push(
                    '/wellness/workouts/log?category=Strength',
                    extra: _diaryEntry,
                  ),
                  onManagePacks: () => context.push('/wellness/content-packs'),
                ),
              ),
            )
          else if (exploring && visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _WorkoutLibraryEmpty(
                myRoutines: false,
                offline: widget.offline,
                hasInstalledItems: true,
                onExplore: () => _tabs.animateTo(0),
                onManagePacks: () => context.push('/wellness/content-packs'),
              ),
            )
          else if (exploring && showingAll)
            SliverPadding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 0, 40),
              sliver: _WorkoutVideosWall(
                plan: gymPlan,
                catalogItems: items,
                visibleItems: visible,
                savedIds: _routineIds,
                mediaCache: _mediaCache,
                online: !widget.offline,
                premiumUnlocked: premiumUnlocked,
                premiumTier: premiumTier,
                isLocked: _isLocked,
                onUpgrade: openPremium,
                onOpen: _openDetails,
                onToggleSaved: _toggleRoutine,
              ),
            )
          else if (exploring)
            SliverPadding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 0, 40),
              sliver: SliverToBoxAdapter(
                child: _WorkoutExploreSections(
                  items: visible,
                  savedIds: _routineIds,
                  mediaCache: _mediaCache,
                  online: !widget.offline,
                  premiumUnlocked: premiumUnlocked,
                  premiumTier: premiumTier,
                  isLocked: _isLocked,
                  onUpgrade: openPremium,
                  onOpen: _openDetails,
                  onToggleSaved: _toggleRoutine,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              sliver: SliverToBoxAdapter(
                child: _MyWorkoutRoutinesView(
                  items: items,
                  savedItems: visible,
                  routines: _customRoutines,
                  mediaCache: _mediaCache,
                  online: !widget.offline,
                  isLocked: _isLocked,
                  onOpen: _openDetails,
                  onToggleSaved: _toggleRoutine,
                  onCreate: () => _showCustomRoutineBuilder(items),
                  onDelete: _customMutationBusy ? null : _deleteCustomRoutine,
                  onComplete: _logCustomRoutine,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _workoutCategoryFilterLabel(BuildContext context, String category) {
  if (workoutVideoGroupIds.contains(category)) {
    return workoutVideoGroupTitle(context, category);
  }
  final arabic = switch (category) {
    'Strength' => 'تمارين القوة',
    'Cardio' => 'تمارين القلب',
    'Recovery' => 'التعافي',
    _ => category,
  };
  return wellnessCopy(context, category, arabic);
}

/// Shared production matcher for workout discovery cards.
///
/// Arabic titles intentionally contain both the reviewed phonetic form and the
/// canonical English name, so incremental input in either script follows this
/// same substring path.
bool workoutDiscoveryMatchesQuery(WellnessContentItem item, String rawQuery) {
  final query = _normalizeWorkoutDiscoverySearch(rawQuery);
  if (query.isEmpty) return true;
  final searchable = _normalizeWorkoutDiscoverySearch(
    <String>[
      item.title,
      item.description,
      item.category ?? '',
      item.difficulty ?? '',
      ...item.equipment,
      ...item.tags,
    ].join(' '),
  );
  return searchable.contains(query);
}

String _normalizeWorkoutDiscoverySearch(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(
      RegExp('[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0640]'),
      '',
    )
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي');
