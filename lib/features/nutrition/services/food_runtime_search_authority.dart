import 'food_runtime_search_models.dart';
export 'food_runtime_search_models.dart';
import 'dart:async';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/food_repository.dart';
import '../repositories/catalog_food_preview.dart';
import '../repositories/mobile_catalog_food_repository.dart';
import '../repositories/composite_food_catalog_repository.dart';
import '../repositories/usda_core_catalog_repository.dart';
import '../repositories/unified_food_repository.dart';
import '../domain/product_identity.dart';
import '../domain/unified_food.dart';
import '../domain/barcode_identity.dart';
import '../domain/barcode_volume_portions.dart';
import '../domain/serving_measure.dart';
import 'active_mobile_catalog_resolver.dart';
import 'barcode_food_contract.dart';
import 'food_search_normalizer.dart';
import 'food_search_request_scope.dart';
import 'food_search_assistance.dart';
import 'food_search_text_matcher.dart';
import 'hosted_qa_food_catalog_resolver.dart';
import 'meal_voice_candidate.dart';
import 'nutrition_picker_search_models.dart';
import 'regional_barcode_network_resolver.dart';
import 'trusted_food_network_search_resolver.dart';

part 'food_runtime_search_ranking.dart';
part 'food_runtime_nutrition_picker.dart';
part 'food_runtime_text_search.dart';

class FoodRuntimeSearchAuthority {
  static const FoodSearchAssistance _searchAssistance = FoodSearchAssistance();
  static const FoodSearchTextMatcher _textMatcher = FoodSearchTextMatcher();
  final FoodRepository _localRepository;
  final MobileCatalogRepositoryResolver _catalogResolver;
  final CommunityFoodSearchResolver? communitySearchResolver;
  final RegionalBarcodeNetworkResolver _networkBarcodeResolver;
  final TrustedFoodNetworkSearchResolver networkSearchResolver;
  final HostedQaFoodCatalogResolver? hostedQaFoodCatalog;
  final bool _requireDeferredPickerDetails;

  FoodRuntimeSearchAuthority(
    this._localRepository, {
    MobileCatalogRepositoryResolver? catalogResolver,
    this.communitySearchResolver,
    this._networkBarcodeResolver = const RegionalBarcodeNetworkResolver(),
    this.networkSearchResolver = const TrustedFoodNetworkSearchResolver(),
    this.hostedQaFoodCatalog,
    bool requireDeferredPickerDetails = false,
  }) : _requireDeferredPickerDetails = requireDeferredPickerDetails,
       _catalogResolver =
           catalogResolver ?? ActiveMobileCatalogResolver().openIfAvailable;

  Future<List<Food>> search(String query, {int limit = 50}) async {
    return (await searchDetailed(query, limit: limit)).foods;
  }

  Stream<List<NutritionPickerSearchRow>> searchPickerProgressively(
    String query, {
    int limit = 25,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) => searchWithPreviewsProgressively(
    query,
    limit: limit,
    remoteDebounce: remoteDebounce,
  ).map((result) => result.rows);

  Stream<NutritionPreviewSearchResult> searchWithPreviewsProgressively(
    String query, {
    int limit = 30,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) => _searchWithPreviewsProgressively(
    query,
    limit: limit,
    remoteDebounce: remoteDebounce,
  );

  List<NutritionPickerSearchRow> retainPickerMatches(
    Iterable<NutritionPickerSearchRow> visible,
    String query,
  ) => _retainPickerMatches(visible, query);

  Future<Food?> resolvePickerRow(
    NutritionPickerSearchRow row, {
    required bool Function() isCurrent,
  }) => _resolvePickerRow(row, isCurrent: isCurrent);

  Future<DocumentedFoodCountServing?> documentedCountServingFor(
    Food food,
  ) async {
    if (food.isCustom ||
        !food.uuid.startsWith('usda:') ||
        !food.name.startsWith('Dates, ')) {
      return null;
    }
    return _documentedServingFor(food, cup: false);
  }

  Future<DocumentedFoodCountServing?> documentedCupServingFor(Food food) async {
    if (food.isCustom ||
        !food.uuid.startsWith('usda:') ||
        food.servingUnit != 'g' ||
        food.servingSize != 100) {
      return null;
    }
    return _documentedServingFor(food, cup: true);
  }

  Future<DocumentedFoodCountServing?> _documentedServingFor(
    Food food, {
    required bool cup,
  }) async {
    UnifiedFoodRepository? catalog;
    try {
      catalog = await _catalogResolver();
      if (cup) {
        return await switch (catalog) {
          UsdaCoreCatalogRepository() => catalog.findDocumentedCupServing(
            foodId: food.uuid,
            foodName: food.name,
            foodSource: food.source,
          ),
          CompositeFoodCatalogRepository() => catalog.findDocumentedCupServing(
            foodId: food.uuid,
            foodName: food.name,
            foodSource: food.source,
          ),
          _ => null,
        };
      }
      return switch (catalog) {
        UsdaCoreCatalogRepository() => catalog.findDocumentedCountServing(
          foodId: food.uuid,
          foodName: food.name,
          foodSource: food.source,
        ),
        CompositeFoodCatalogRepository() => catalog.findDocumentedCountServing(
          foodId: food.uuid,
          foodName: food.name,
          foodSource: food.source,
        ),
        _ => null,
      };
    } on Object {
      return null;
    } finally {
      switch (catalog) {
        case UsdaCoreCatalogRepository():
          catalog.close();
        case CompositeFoodCatalogRepository():
          catalog.close();
        case MobileCatalogFoodRepository():
          catalog.close();
      }
    }
  }

  /// Returns every local row whose normalized name is exactly [query].
  ///
  /// This deliberately runs before semantic search deduplication. Importers
  /// need to distinguish a single authoritative local match from two separate
  /// foods that happen to share a name and serving, rather than silently
  /// choosing one of them.
  Future<List<Food>> findExactLocalNameCandidates(
    String query, {
    int limit = 8,
  }) async {
    if (limit <= 0) return const <Food>[];
    final normalized = FoodSearchNormalizer.normalize(query);
    if (normalized.isEmpty) return const <Food>[];
    final candidates = await _searchLocal(query, limit: limit);
    return candidates
        .where(
          (food) => FoodSearchNormalizer.normalize(food.name) == normalized,
        )
        .toList(growable: false);
  }

  Future<Food?> findExact(String id) async {
    final local = await _localRepository.findById(id);
    if (local != null) return _localRepository.materializeUnifiedFood(local);
    UnifiedFoodRepository? catalog;
    try {
      catalog = await _catalogResolver();
      final unified = await catalog?.findById(id);
      return unified == null
          ? null
          : await _localRepository.materializeUnifiedFood(unified);
    } catch (_) {
      return null;
    } finally {
      if (catalog is CompositeFoodCatalogRepository) {
        catalog.close();
      } else if (catalog is MobileCatalogFoodRepository) {
        catalog.close();
      } else if (catalog is UsdaCoreCatalogRepository) {
        catalog.close();
      }
    }
  }

  /// A newer query can keep visible rows only while their identity still
  /// matches, using the same token rules as fresh search results.
  List<Food> retainMatchingFoods(Iterable<Food> visible, String query) =>
      _rankLocalFoods(visible.where((food) => food.deletedAt == null), query);

  /// Emits owner-local rows, then the installed on-device catalog, then optional
  /// cloud enrichment. Only the cloud phase is debounced. Cancellation prevents
  /// a new remote call and prevents old results from entering a newer visit.
  Stream<FoodRuntimeSearchResult> searchResultsProgressively(
    String query, {
    int limit = 50,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) => Stream<FoodRuntimeSearchResult>.multi((sink) {
    if (MealVoiceCandidateParser.amountOnlyReviewItem(query) != null) {
      sink.add(
        const FoodRuntimeSearchResult(
          foods: <Food>[],
          source: FoodRuntimeSearchSource.localOnly,
        ),
      );
      sink.close();
      return;
    }
    var cancelled = false;
    final requestScope = FoodSearchRequestScope();
    final hasQuery = query.trim().isNotEmpty && limit > 0;
    final remoteReady = hasQuery ? Completer<void>() : null;
    final remoteTimer = remoteReady == null
        ? null
        : Timer(remoteDebounce, remoteReady.complete);
    sink.onCancel = () {
      cancelled = true;
      requestScope.cancel();
      remoteTimer?.cancel();
      if (remoteReady != null && !remoteReady.isCompleted) {
        remoteReady.complete();
      }
    };
    unawaited(() async {
      var emitted = false;
      try {
        final local = await _searchLocal(query, limit: limit);
        if (cancelled) return;
        sink.add(
          FoodRuntimeSearchResult(
            foods: local,
            source: FoodRuntimeSearchSource.localOnly,
          ),
        );
        emitted = true;
        if (remoteReady == null) return;
        final installed = await searchDetailed(
          query,
          limit: limit,
          includeNetwork: false,
          includeCommunity: false,
          active: () => !cancelled,
        );
        if (cancelled) return;
        sink.add(installed);
        await remoteReady.future;
        if (cancelled) return;
        final enriched = await requestScope.run(
          () => searchDetailed(query, limit: limit, active: () => !cancelled),
        );
        if (!cancelled) sink.add(enriched);
      } on Object catch (error, stack) {
        // Optional enrichment must not erase a usable local response.
        if (!cancelled && !emitted) sink.addError(error, stack);
      } finally {
        requestScope.cancel();
        remoteTimer?.cancel();
        if (!cancelled) sink.close();
      }
    }());
  });

  Stream<List<Food>> searchProgressively(
    String query, {
    int limit = 50,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) => searchResultsProgressively(
    query,
    limit: limit,
    remoteDebounce: remoteDebounce,
  ).map((result) => result.foods);

  Future<FoodRuntimeSearchResult> searchDetailed(
    String query, {
    int limit = 50,
    bool includeNetwork = true,
    bool includeCommunity = true,
    bool Function()? active,
  }) async {
    if (active != null && !active()) throw StateError('Search retired.');
    if (limit <= 0 ||
        MealVoiceCandidateParser.amountOnlyReviewItem(query) != null) {
      return const FoodRuntimeSearchResult(
        foods: <Food>[],
        source: FoodRuntimeSearchSource.localOnly,
      );
    }
    if (query.trim().isEmpty) {
      return FoodRuntimeSearchResult(
        foods: await _localRepository.search(query, limit: limit),
        source: FoodRuntimeSearchSource.localOnly,
      );
    }

    var network = const <Food>[];
    var triedTrusted = false;
    var trustedUnavailable = false;
    Future<void> loadTrustedOnce() async {
      if (!includeNetwork || triedTrusted || !(active?.call() ?? true)) return;
      triedTrusted = true;
      try {
        network = await _loadTrustedNetwork(
          query,
          limit: limit,
          active: active,
        );
      } on Object {
        trustedUnavailable = active?.call() ?? true;
      }
    }

    // The one-shot API retains full trusted enrichment. Progressive callers
    // first run this same authority with both remote sources disabled.
    if (_isMultilingualQuery(query)) await loadTrustedOnce();
    final local = await _searchLocal(query, limit: limit);
    final community = includeCommunity && (active?.call() ?? true)
        ? await _loadCommunity(query, limit: limit, active: active)
        : const <Food>[];

    Future<FoodRuntimeSearchResult> noCatalog(
      FoodRuntimeSearchSource source,
    ) async {
      if (local.isEmpty && community.isEmpty) await loadTrustedOnce();
      return FoodRuntimeSearchResult(
        foods: _mergeCommunity(
          local,
          const <Food>[],
          community,
          query: query,
          limit: limit,
          trusted: network,
        ),
        source: network.isNotEmpty || community.isNotEmpty
            ? FoodRuntimeSearchSource.catalogAndLocal
            : source,
        trustedNetworkUnavailable: trustedUnavailable,
      );
    }

    UnifiedFoodRepository? catalog;
    try {
      catalog = await _catalogResolver();
    } catch (_) {
      return noCatalog(FoodRuntimeSearchSource.localFallback);
    }

    if (catalog == null) {
      return noCatalog(FoodRuntimeSearchSource.localOnly);
    }

    try {
      final boundedLimit = limit.clamp(1, 250);
      final expandedLimit = (boundedLimit * 5).clamp(boundedLimit, 250);
      final hits = await catalog.searchUnified(query, limit: expandedLimit);
      final matchedHits = hits
          .map((hit) => (hit: hit, match: _matchQuery(hit.food, query)))
          .where((entry) => entry.match.matches)
          .toList(growable: false);
      final rankedHits =
          _textMatcher.suppressIncompleteTokenPrefixes(
            matchedHits,
            (entry) => entry.match,
          )..sort((left, right) {
            final matchOrder = right.match.rank.compareTo(left.match.rank);
            if (matchOrder != 0) return matchOrder;
            return right.hit.score.compareTo(left.hit.score);
          });
      final materialized = <Food>[];
      for (final entry in rankedHits) {
        if (active != null && !active()) throw StateError('Search retired.');
        materialized.add(
          await _localRepository.materializeUnifiedFood(entry.hit.food),
        );
        if (materialized.length >= limit) break;
      }
      final current = _mergeCommunity(
        materialized,
        local,
        community,
        query: query,
        limit: limit,
      );
      if (current.isEmpty) await loadTrustedOnce();
      return FoodRuntimeSearchResult(
        foods: network.isEmpty
            ? current
            : _mergeCommunity(
                current,
                const <Food>[],
                community,
                query: query,
                limit: limit,
                trusted: network,
              ),
        source: FoodRuntimeSearchSource.catalogAndLocal,
        trustedNetworkUnavailable: trustedUnavailable,
      );
    } catch (_) {
      return noCatalog(FoodRuntimeSearchSource.localFallback);
    } finally {
      if (catalog is CompositeFoodCatalogRepository) {
        catalog.close();
      } else if (catalog is MobileCatalogFoodRepository) {
        catalog.close();
      } else if (catalog is UsdaCoreCatalogRepository) {
        catalog.close();
      }
    }
  }

  Future<List<Food>> lookupBarcode(String barcode, {int limit = 50}) async {
    return (await lookupBarcodeDetailed(barcode, limit: limit)).foods;
  }

  Future<FoodRuntimeBarcodeResult> lookupBarcodeJourney(
    String rawBarcode, {
    int limit = 50,
  }) async {
    final identity = BarcodeIdentity.parse(rawBarcode);
    final barcode = identity.digits;
    if (!identity.isValid) {
      return FoodRuntimeBarcodeResult(
        status: FoodRuntimeBarcodeStatus.invalid,
        foods: const <Food>[],
        source: FoodRuntimeSearchSource.localOnly,
        normalizedBarcode: barcode,
      );
    }

    final List<Food> localCandidates;
    try {
      localCandidates = await _localRepository.search(barcode, limit: limit);
    } on Object {
      return FoodRuntimeBarcodeResult(
        status: FoodRuntimeBarcodeStatus.degraded,
        foods: const <Food>[],
        source: FoodRuntimeSearchSource.localFallback,
        normalizedBarcode: barcode,
      );
    }
    final matchingLocal = BarcodeFoodContract.deduplicateLocal(
      localCandidates,
      identity,
    );
    // Prior regional rows did not record whether the OFF basis was grams or
    // milliliters. Keep the identity for review, but require verified basis
    // evidence before offering a new barcode meal.
    final local = matchingLocal
        .where(
          (food) => !isLegacyOffBarcodeFood(
            id: food.uuid,
            barcode: barcode,
            source: food.source,
          ),
        )
        .toList(growable: false);
    // Older installs could retain a barcode row containing only a name. Do
    // not let that lossy row short-circuit the authoritative gateway; it must
    // be enriched with calories/macros/ingredients when the network is
    // available. Keep it as an offline fallback if enrichment is unavailable.
    final localHasNutrition = local.any(
      (food) => UnifiedFood.evidenceFromMask(
        food.nutrientEvidenceMask,
        FoodNutrient.calories,
      ),
    );
    final localHasCompleteCoreNutrition = local.any(
      (food) =>
          food.uuid != offBarcodeFoodId(barcode, volume: true) &&
          _hasCompleteLocalCoreNutrition(food),
    );
    final localFallback = localHasNutrition && local.isNotEmpty
        ? FoodRuntimeBarcodeResult(
            status: FoodRuntimeBarcodeStatus.found,
            foods: local,
            source: FoodRuntimeSearchSource.localOnly,
            normalizedBarcode: barcode,
          )
        : null;
    final localIdentity = local.firstOrNull ?? matchingLocal.firstOrNull;
    final localProductFallback = localIdentity == null
        ? null
        : FoodRuntimeBarcodeResult(
            status: FoodRuntimeBarcodeStatus.identifiedProduct,
            foods: const <Food>[],
            source: FoodRuntimeSearchSource.localOnly,
            normalizedBarcode: barcode,
            product: ProductIdentity(
              barcode: barcode,
              kind: ProductKind.food,
              name: localIdentity.name,
              arabicName: localIdentity.arabicName,
              source: localIdentity.source,
              confidence: ProductIdentityConfidence.low,
            ),
          );
    if (localHasCompleteCoreNutrition) return localFallback!;

    Future<FoodRuntimeBarcodeResult> onlineOrKnown([
      FoodRuntimeBarcodeResult? catalogProduct,
    ]) async {
      final online = await _resolveOnlineBarcode(barcode);
      if (online.found || online.product != null) return online;
      return localFallback ?? localProductFallback ?? catalogProduct ?? online;
    }

    UnifiedFoodRepository? catalog;
    try {
      catalog = await _catalogResolver();
    } catch (_) {
      // A damaged, locked, or stale offline catalog must not terminate a real
      // barcode journey. The BIL gateway is the authoritative final source
      // (Open Food Facts first, then USDA when configured server-side), so
      // attempt it exactly as we do for a clean local miss.
      return onlineOrKnown();
    }

    if (catalog == null) {
      return onlineOrKnown();
    }

    try {
      final resolution = await catalog.resolveBarcode(barcode);
      final food = resolution.food;
      final catalogProductFallback =
          food == null ||
              FoodSearchNormalizer.normalizeBarcode(food.barcode ?? '') !=
                  barcode
          ? null
          : FoodRuntimeBarcodeResult(
              status: FoodRuntimeBarcodeStatus.identifiedProduct,
              foods: const <Food>[],
              source: FoodRuntimeSearchSource.catalogAndLocal,
              normalizedBarcode: barcode,
              product: ProductIdentity(
                barcode: barcode,
                kind: ProductKind.food,
                name: food.name,
                arabicName: food.arabicName,
                source: food.sourceLabel,
                confidence: ProductIdentityConfidence.low,
              ),
            );
      if (food == null ||
          isLegacyOffBarcodeFood(
            id: food.id,
            barcode: barcode,
            source: food.sourceLabel,
          ) ||
          !BarcodeFoodContract.acceptsUnified(food, identity)) {
        return onlineOrKnown(catalogProductFallback);
      }

      // The bundled barcode index can contain an older name-only row. Treat
      // that row as an offline fallback, not as a successful nutrition
      // resolution: ask the barcode gateway to enrich it first so a scan
      // cannot finish with just the product name when the provider has
      // calories/macros/ingredients available.
      if (!_hasCompleteUnifiedCoreNutrition(food)) {
        final online = await _resolveOnlineBarcode(barcode);
        if (online.found || online.product != null) return online;
      }

      return FoodRuntimeBarcodeResult(
        status: FoodRuntimeBarcodeStatus.found,
        foods: <Food>[await _localRepository.materializeUnifiedFood(food)],
        source: FoodRuntimeSearchSource.catalogAndLocal,
        normalizedBarcode: barcode,
      );
    } catch (_) {
      // The installed catalog can fail independently of the network gateway
      // (for example while an offline pack is being replaced). Keep the real
      // barcode journey alive instead of presenting a false local-only miss.
      return onlineOrKnown();
    } finally {
      if (catalog is CompositeFoodCatalogRepository) {
        catalog.close();
      } else if (catalog is MobileCatalogFoodRepository) {
        catalog.close();
      } else if (catalog is UsdaCoreCatalogRepository) {
        catalog.close();
      }
    }
  }

  Future<FoodRuntimeBarcodeResult> _resolveOnlineBarcode(String barcode) async {
    final unavailable = FoodRuntimeBarcodeResult(
      status: FoodRuntimeBarcodeStatus.degraded,
      foods: const <Food>[],
      source: FoodRuntimeSearchSource.localFallback,
      normalizedBarcode: barcode,
    );
    final RegionalBarcodeLookup remote;
    try {
      remote = await _networkBarcodeResolver.resolve(barcode);
    } on Object {
      return unavailable;
    }
    if (remote.unavailable) return unavailable;
    if (remote.product case final product?
        when FoodSearchNormalizer.normalizeBarcode(product.barcode) !=
            barcode) {
      return unavailable;
    }
    final food = remote.food;
    final identity = BarcodeIdentity.parse(barcode);

    final productAllowsFood =
        remote.product == null ||
        BarcodeFoodContract.canMaterializeProduct(remote.product);
    final volume = remote.volume;
    final acceptsVolume =
        food != null &&
        identity.isValid &&
        volume != null &&
        remote.product != null &&
        BarcodeVolumePortions.hasFoodBasis(food, barcode);
    if (food == null ||
        !productAllowsFood ||
        (volume != null
            ? !acceptsVolume
            : !BarcodeFoodContract.acceptsUnified(food, identity))) {
      if (remote.product != null) {
        return FoodRuntimeBarcodeResult(
          status: FoodRuntimeBarcodeStatus.identifiedProduct,
          foods: const <Food>[],
          source: FoodRuntimeSearchSource.catalogAndLocal,
          normalizedBarcode: barcode,
          product: remote.product,
          ingredients: remote.ingredients,
        );
      }
      if (food != null) return unavailable;
      return FoodRuntimeBarcodeResult(
        status: FoodRuntimeBarcodeStatus.notFound,
        foods: const <Food>[],
        source: FoodRuntimeSearchSource.localOnly,
        normalizedBarcode: barcode,
      );
    }

    try {
      final materialized = acceptsVolume
          ? await _localRepository.materializeBarcodeVolumeFood(food)
          : await _localRepository.materializeUnifiedFood(food);
      return FoodRuntimeBarcodeResult(
        status: FoodRuntimeBarcodeStatus.found,
        foods: <Food>[materialized],
        source: remote.fromCache
            ? FoodRuntimeSearchSource.localOnly
            : FoodRuntimeSearchSource.catalogAndLocal,
        normalizedBarcode: barcode,
        ingredients: remote.ingredients,
        volume: volume,
      );
    } on Object {
      return unavailable;
    }
  }

  Future<FoodRuntimeSearchResult> lookupBarcodeDetailed(
    String barcode, {
    int limit = 50,
  }) async {
    final outcome = await lookupBarcodeJourney(barcode, limit: limit);
    return FoodRuntimeSearchResult(
      foods: outcome.foods,
      source: outcome.source,
    );
  }
}
