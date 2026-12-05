part of 'food_runtime_search_authority.dart';

extension _NutritionPickerSearch on FoodRuntimeSearchAuthority {
  Stream<NutritionPreviewSearchResult> _searchWithPreviewsProgressively(
    String query, {
    required int limit,
    required Duration remoteDebounce,
  }) {
    Stream<NutritionPreviewSearchResult> legacy() => searchResultsProgressively(
      query,
      limit: limit,
      remoteDebounce: remoteDebounce,
    ).map(NutritionPreviewSearchResult.fromLegacy);

    if (limit <= 0 ||
        query.trim().isEmpty ||
        MealVoiceCandidateParser.amountOnlyReviewItem(query) != null) {
      return legacy();
    }

    final boundedLimit = limit.clamp(1, 250);
    return Stream<NutritionPreviewSearchResult>.multi((sink) {
      var retired = false;
      StreamSubscription<NutritionPreviewSearchResult>? fallback;
      final requestScope = FoodSearchRequestScope();
      final remoteReady = Completer<void>();
      final remoteTimer = Timer(remoteDebounce, remoteReady.complete);
      sink.onCancel = () {
        retired = true;
        remoteTimer.cancel();
        requestScope.cancel();
        if (!remoteReady.isCompleted) remoteReady.complete();
        fallback?.cancel().ignore();
      };

      unawaited(() async {
        try {
          final hosted = hostedQaFoodCatalog;
          final hostedQa =
              hosted?.matchesLocalOwner(_localRepository.localOwnerId) == true
              ? hosted
              : null;
          var local = const <NutritionPickerSearchRow>[];
          var catalogRows = const <NutritionPickerSearchRow>[];
          var ownerFinished = false;
          var catalogPublished = false;
          var catalogUnavailable = false;
          var useLegacy = false;

          List<NutritionPickerSearchRow> mergeInstalledRows() =>
              _uniquePickerRows(
                _retainPickerMatches(
                  [...catalogRows, ...local],
                  query,
                  sortByRank: true,
                ),
                boundedLimit,
              );

          Future<void> readOwnerFoods() async {
            local = (await _searchLocal(query, limit: boundedLimit))
                .where((food) => hostedQa?.allowsCachedFood(food) ?? true)
                .map<NutritionPickerSearchRow>(SavedNutritionPickerRow.new)
                .toList(growable: false);
            ownerFinished = true;
            if (!retired && !catalogPublished && local.isNotEmpty) {
              sink.add(
                NutritionPreviewSearchResult(
                  rows: local,
                  source: FoodRuntimeSearchSource.localOnly,
                ),
              );
            }
          }

          void publishCatalogRows() {
            if (retired || catalogRows.isEmpty) return;
            final earlyRows = mergeInstalledRows();
            if (earlyRows.isEmpty) return;
            catalogPublished = true;
            sink.add(
              NutritionPreviewSearchResult(
                rows: earlyRows,
                source: FoodRuntimeSearchSource.catalogAndLocal,
              ),
            );
          }

          Future<void> readInstalledCatalog() async {
            final bundledCore = _bundledCoreResolver;
            if (bundledCore != null) {
              try {
                final core = await requestScope.run(
                  () => _loadInstalledPickerPreviews(
                    query,
                    limit: boundedLimit,
                    openCatalog: bundledCore,
                    allowLegacyFallback: false,
                    isCurrent: () => !retired,
                  ),
                );
                catalogRows = core.rows;
                publishCatalogRows();
              } on Object {
                // The full installed path still provides its usual fallback.
              }
              if (retired) return;
            }

            final outcome = await requestScope.run(
              () => _loadInstalledPickerPreviews(
                query,
                limit: boundedLimit,
                openCatalog: _catalogResolver,
                allowLegacyFallback: hostedQa == null,
                isCurrent: () => !retired,
              ),
            );
            if (!outcome.unavailable || catalogRows.isEmpty) {
              catalogRows = outcome.rows;
            }
            catalogUnavailable = outcome.unavailable;
            useLegacy = outcome.useLegacy;
            if (!ownerFinished && !catalogPublished) publishCatalogRows();
          }

          // A saved-food index miss may cause a full owner-library scan. Read
          // the installed previews independently for the deferred picker.
          if (_requireDeferredPickerDetails) {
            await Future.wait([readInstalledCatalog(), readOwnerFoods()]);
          } else {
            await readOwnerFoods();
            if (retired) return;
            await readInstalledCatalog();
          }
          if (retired) return;
          if (useLegacy) {
            fallback = legacy().listen(
              (rows) {
                if (!retired) sink.add(rows);
              },
              onError: (Object error, StackTrace stack) {
                if (!retired) sink.addError(error, stack);
              },
              onDone: () {
                if (!retired) sink.close();
              },
            );
            return;
          }

          final installed = mergeInstalledRows();
          final installedSource =
              installed.any((row) => row is CatalogNutritionPickerRow)
              ? FoodRuntimeSearchSource.catalogAndLocal
              : catalogUnavailable
              ? FoodRuntimeSearchSource.localFallback
              : FoodRuntimeSearchSource.localOnly;
          sink.add(
            NutritionPreviewSearchResult(
              rows: installed,
              source: installedSource,
            ),
          );

          await remoteReady.future;
          if (retired) return;
          if (hostedQa != null) {
            final remote = await requestScope.run(
              () => hostedQa.searchPreviews(
                query,
                limit: boundedLimit,
                isCurrent: () => !retired,
              ),
            );
            if (retired || (remote.rows.isEmpty && !remote.degraded)) return;
            final shared = remote.rows
                .whereType<HostedQaNutritionPickerRow>()
                .where((row) => row.isSharedFood)
                .take((boundedLimit ~/ 5).clamp(1, 4))
                .toList(growable: false);
            final nonSharedLimit = boundedLimit - shared.length;
            sink.add(
              NutritionPreviewSearchResult(
                rows: [
                  ..._uniquePickerRows(
                    [
                      ...installed,
                      ...remote.rows.where(
                        (row) =>
                            row is! HostedQaNutritionPickerRow ||
                            !row.isSharedFood,
                      ),
                    ],
                    nonSharedLimit,
                    query: query,
                  ),
                  ...shared,
                ],
                source: remote.rows.isNotEmpty
                    ? remote.source
                    : installedSource,
                trustedNetworkUnavailable: remote.trustedNetworkUnavailable,
              ),
            );
            return;
          }
          final remote = await requestScope.run(() async {
            var community = const <UnifiedFood>[];
            try {
              final resolver = communitySearchResolver;
              // The legacy community RPC returns full nutrition. The hosted
              // compact path above supplies selectable shared food previews.
              if (!_requireDeferredPickerDetails && resolver != null) {
                community = _rankUnifiedFoods(
                  await resolver(query, limit: boundedLimit.clamp(1, 10)),
                  query,
                );
              }
            } on Object {
              // Optional enrichment keeps the already displayed catalog rows.
            }
            var trusted = const <NutritionPickerSearchRow>[];
            var trustedUnavailable = false;
            if (!retired &&
                (_isMultilingualQuery(query) ||
                    (installed.isEmpty && community.isEmpty))) {
              try {
                final searchPreviews = _requireDeferredPickerDetails
                    ? networkSearchResolver.searchCompactPreviews
                    : networkSearchResolver.searchPreviews;
                trusted = await searchPreviews(
                  query,
                  limit: boundedLimit.clamp(1, 20),
                  isCurrent: () => !retired,
                );
              } on Object {
                trustedUnavailable = !retired;
              }
            }
            return (
              community: community,
              trusted: trusted,
              trustedUnavailable: trustedUnavailable,
            );
          });
          if (retired ||
              (!remote.trustedUnavailable &&
                  remote.community.isEmpty &&
                  remote.trusted.isEmpty)) {
            return;
          }
          final known = _uniquePickerRows(
            [...installed, ...remote.trusted],
            boundedLimit,
            query: query,
          );
          final seen = known.map((row) => row.id).toSet();
          final community = remote.community
              .map(RemoteNutritionPickerRow.new)
              .where((row) => seen.add(row.id))
              .take(boundedLimit >= 10 ? 10 : 1)
              .toList(growable: false);
          sink.add(
            NutritionPreviewSearchResult(
              rows: [
                ...known.take(boundedLimit - community.length),
                ...community,
              ],
              source: remote.community.isNotEmpty || remote.trusted.isNotEmpty
                  ? FoodRuntimeSearchSource.catalogAndLocal
                  : installedSource,
              trustedNetworkUnavailable: remote.trustedUnavailable,
            ),
          );
        } on Object catch (error, stack) {
          if (!retired) sink.addError(error, stack);
        } finally {
          remoteTimer.cancel();
          requestScope.cancel();
          if (fallback == null && !retired) sink.close();
        }
      }());
    });
  }

  Future<
    ({List<NutritionPickerSearchRow> rows, bool unavailable, bool useLegacy})
  >
  _loadInstalledPickerPreviews(
    String query, {
    required int limit,
    required MobileCatalogRepositoryResolver openCatalog,
    required bool allowLegacyFallback,
    required bool Function() isCurrent,
  }) async {
    UnifiedFoodRepository? catalog;
    var failedToOpen = false;
    try {
      try {
        catalog = await openCatalog();
      } on Object {
        // Activation can temporarily leave the local catalog unavailable.
        failedToOpen = true;
      }
      if (!isCurrent()) {
        return (
          rows: const <NutritionPickerSearchRow>[],
          unavailable: false,
          useLegacy: false,
        );
      }
      final opened = catalog;
      if (opened is CatalogFoodPreviewRepository && opened.supportsPreviews) {
        try {
          final previews = (await opened.searchPreviews(
            query,
            limit: (limit * 5).clamp(limit, 250),
          )).toList()..sort((a, b) => b.score.compareTo(a.score));
          return (
            rows: previews.map(CatalogNutritionPickerRow.new).toList(),
            unavailable: false,
            useLegacy: false,
          );
        } on Object {
          if (!_requireDeferredPickerDetails) rethrow;
          return (
            rows: const <NutritionPickerSearchRow>[],
            unavailable: true,
            useLegacy: false,
          );
        }
      }
      return (
        rows: const <NutritionPickerSearchRow>[],
        unavailable: failedToOpen || _requireDeferredPickerDetails,
        useLegacy:
            !_requireDeferredPickerDetails &&
            allowLegacyFallback &&
            (catalog != null || !networkSearchResolver.remotePreviewsEnabled),
      );
    } finally {
      _closePickerCatalog(catalog);
    }
  }

  List<NutritionPickerSearchRow> _retainPickerMatches(
    Iterable<NutritionPickerSearchRow> visible,
    String query, {
    bool sortByRank = false,
  }) {
    if (MealVoiceCandidateParser.amountOnlyReviewItem(query) != null) {
      return const [];
    }
    final matches = visible
        .where(
          (row) =>
              !isQaSharedFoodId(row.id) &&
              (row is! SavedNutritionPickerRow ||
                  (row.food.deletedAt == null &&
                      (hostedQaFoodCatalog?.allowsCachedFood(row.food) ??
                          true))),
        )
        .indexed
        .map(
          (entry) => (
            index: entry.$1,
            row: entry.$2,
            match: _matchesSearchText(
              query: query,
              primaryName: entry.$2.name,
              arabicName: entry.$2.arabicName,
              category: entry.$2.category,
              keywords: entry.$2.keywords,
            ),
          ),
        )
        .where((entry) => entry.match.matches);
    final ranked = FoodRuntimeSearchAuthority._textMatcher
        .suppressIncompleteTokenPrefixes(matches, (entry) => entry.match);
    if (sortByRank) {
      ranked.sort((a, b) {
        final order = b.match.rank.compareTo(a.match.rank);
        return order == 0 ? a.index.compareTo(b.index) : order;
      });
    }
    return ranked.map((entry) => entry.row).toList(growable: false);
  }

  Future<Food?> _resolvePickerRow(
    NutritionPickerSearchRow row, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return null;
    UnifiedFood? unified;
    UnifiedFoodRepository? catalog;
    var selectionIsCurrent = isCurrent;
    try {
      switch (row) {
        case SavedNutritionPickerRow(:final food):
          return food.deletedAt == null &&
                  !isQaSharedFoodId(food.uuid) &&
                  (hostedQaFoodCatalog?.allowsCachedFood(food) ?? true)
              ? food
              : null;
        case RemoteNutritionPickerRow(:final food, :final authenticatedOwnerId):
          if (authenticatedOwnerId != null) {
            selectionIsCurrent = () =>
                isCurrent() &&
                networkSearchResolver.isPreviewOwnerCurrent(
                  authenticatedOwnerId,
                );
          }
          unified = food;
        case DeferredTrustedNutritionPickerRow():
          selectionIsCurrent = () =>
              isCurrent() &&
              networkSearchResolver.isPreviewOwnerCurrent(row.ownerId);
          unified = await networkSearchResolver.resolvePreview(
            row,
            isCurrent: selectionIsCurrent,
          );
        case HostedQaNutritionPickerRow():
          final hosted = hostedQaFoodCatalog;
          if (hosted == null ||
              !hosted.matchesLocalOwner(_localRepository.localOwnerId)) {
            return null;
          }
          if (row.isSharedFood) {
            return await hosted.withSharedSelection(
              row,
              isCurrent: isCurrent,
              action: (selectionIsCurrent) async {
                final approved = await hosted.resolvePreview(
                  row,
                  isCurrent: selectionIsCurrent,
                );
                if (approved == null ||
                    approved.id != row.id ||
                    !selectionIsCurrent()) {
                  return null;
                }
                final food = await _localRepository.materializeUnifiedFood(
                  approved,
                  isCurrent: selectionIsCurrent,
                );
                return selectionIsCurrent() && food.uuid == row.id
                    ? food
                    : null;
              },
            );
          }
          selectionIsCurrent = () =>
              isCurrent() && hosted.isPreviewOwnerCurrent(row);
          unified = await hosted.resolvePreview(
            row,
            isCurrent: selectionIsCurrent,
          );
        case CatalogNutritionPickerRow(:final preview):
          catalog = await FoodSearchRequestScope().runWhileCurrent(
            isCurrent,
            _catalogResolver,
          );
          final opened = catalog;
          if (!isCurrent() ||
              opened is! CatalogFoodPreviewRepository ||
              !opened.supportsPreviews) {
            return null;
          }
          unified = await opened.hydratePreview(preview);
      }
      if (unified == null || unified.id != row.id || !selectionIsCurrent()) {
        return null;
      }
      final food = await _localRepository.materializeUnifiedFood(
        unified,
        isCurrent: selectionIsCurrent,
      );
      return selectionIsCurrent() && food.uuid == row.id ? food : null;
    } on Object {
      return null;
    } finally {
      _closePickerCatalog(catalog);
    }
  }
}

List<NutritionPickerSearchRow> _uniquePickerRows(
  Iterable<NutritionPickerSearchRow> rows,
  int limit, {
  String query = '',
}) {
  final seen = <String>{};
  final unique = rows.where((row) => seen.add(row.id));
  return FoodRiceIdentity.prioritizeGrain(
    unique,
    query,
    (row) => row.name,
  ).take(limit).toList(growable: false);
}

void _closePickerCatalog(UnifiedFoodRepository? catalog) {
  if (catalog is UsdaCoreCatalogRepository) catalog.close();
  if (catalog is MobileCatalogFoodRepository) catalog.close();
  if (catalog is CompositeFoodCatalogRepository) catalog.close();
}
