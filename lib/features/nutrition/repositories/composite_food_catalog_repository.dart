import '../domain/unified_food.dart';
import '../domain/serving_measure.dart';
import '../services/food_deduplication_engine.dart';
import '../services/food_foundation_integrity_engine.dart';
import '../services/food_migration_engine.dart';
import '../services/food_quality_engine.dart';
import '../services/food_search_assistance.dart';
import '../services/food_search_text_matcher.dart';
import '../services/offline_barcode_resolver.dart';
import '../services/offline_food_search_pipeline.dart';
import 'catalog_food_preview.dart';
import 'mobile_catalog_food_repository.dart';
import 'unified_food_repository.dart';
import 'usda_core_catalog_repository.dart';

/// One read authority over the bundled catalog and every verified optional
/// catalog pack. Results are deduplicated before leaving the repository.
class CompositeFoodCatalogRepository implements CatalogFoodPreviewRepository {
  CompositeFoodCatalogRepository(List<UnifiedFoodRepository> repositories)
    : _repositories = List.unmodifiable(repositories);

  final List<UnifiedFoodRepository> _repositories;

  void close() {
    for (final repository in _repositories) {
      if (repository is MobileCatalogFoodRepository) repository.close();
      if (repository is UsdaCoreCatalogRepository) repository.close();
    }
  }

  @override
  Stream<List<UnifiedFood>> watchAll() => Stream.fromFuture(getAll());

  @override
  Future<List<UnifiedFood>> getAll() async {
    final foods = <UnifiedFood>[];
    for (final repository in _repositories) {
      foods.addAll(await repository.getAll());
    }
    return _uniqueFoods(foods);
  }

  @override
  Future<List<FoodSearchHit>> searchUnified(
    String query, {
    int limit = 50,
  }) async {
    final hits = <FoodSearchHit>[];
    for (final repository in _repositories) {
      hits.addAll(await repository.searchUnified(query, limit: limit));
    }
    final ordered = _rankMergedSearch(
      hits,
      query,
      limit,
      scoreOf: (hit) => hit.score,
      matchOf: (hit, variants) => const FoodSearchTextMatcher().match(
        query: query,
        queryVariants: variants,
        primaryName: hit.food.name,
        arabicName: hit.food.arabicName,
        category: hit.food.category,
        keywords: hit.food.keywords,
      ),
    );
    final seen = <String>{};
    return ordered
        .where((hit) => seen.add(_identity(hit.food)))
        .take(limit)
        .toList(growable: false);
  }

  @override
  bool get supportsPreviews => _repositories.every(
    (repository) =>
        repository is CatalogFoodPreviewRepository &&
        repository.supportsPreviews,
  );

  @override
  Future<List<CatalogFoodPreview>> searchPreviews(
    String query, {
    int limit = 50,
  }) async {
    if (limit <= 0) return const [];
    if (!supportsPreviews) {
      throw UnsupportedError('One or more catalogs do not support previews');
    }
    final previews = <CatalogFoodPreview>[];
    for (final repository
        in _repositories.cast<CatalogFoodPreviewRepository>()) {
      previews.addAll(await repository.searchPreviews(query, limit: limit));
    }
    final ordered = _rankMergedSearch(
      previews,
      query,
      limit,
      scoreOf: (preview) => preview.score,
      matchOf: (preview, variants) => const FoodSearchTextMatcher().match(
        query: query,
        queryVariants: variants,
        primaryName: preview.name,
        arabicName: preview.arabicName,
        category: preview.category,
        keywords: preview.keywords,
      ),
    );
    final seen = <String>{};
    return ordered
        .where(
          (preview) => seen.add(
            _searchIdentity(
              preview.name,
              preview.serving.grams,
              preview.barcode,
            ),
          ),
        )
        .take(limit)
        .toList(growable: false);
  }

  List<T> _rankMergedSearch<T>(
    List<T> rows,
    String query,
    int limit, {
    required double Function(T) scoreOf,
    required FoodSearchTextMatch Function(T, Iterable<String>) matchOf,
  }) {
    int byCatalogScore(T left, T right) =>
        scoreOf(right).compareTo(scoreOf(left));
    if (rows.length <= limit || query.trim().isEmpty) {
      return rows..sort(byCatalogScore);
    }

    // FTS scores come from separate corpora. A large catalog's loose token
    // matches can outrank a precise match from a small optional pack.
    final variants = const FoodSearchAssistance().identityVariants(query);
    final ranked =
        [for (final row in rows) (row: row, rank: matchOf(row, variants).rank)]
          ..sort((left, right) {
            final rankOrder = right.rank.compareTo(left.rank);
            return rankOrder == 0
                ? byCatalogScore(left.row, right.row)
                : rankOrder;
          });
    return [for (final entry in ranked) entry.row];
  }

  @override
  Future<UnifiedFood?> hydratePreview(CatalogFoodPreview preview) async {
    UnifiedFood? result;
    for (final repository
        in _repositories.whereType<CatalogFoodPreviewRepository>()) {
      final food = await repository.hydratePreview(preview);
      if (food == null) continue;
      if (result != null) return null;
      result = food;
    }
    return result;
  }

  @override
  Future<UnifiedFood?> findById(String id) async {
    for (final repository in _repositories) {
      final food = await repository.findById(id);
      if (food != null) return food;
    }
    return null;
  }

  DocumentedFoodCountServing? findDocumentedCountServing({
    required String foodId,
    required String foodName,
    required String foodSource,
  }) {
    for (final repository
        in _repositories.whereType<UsdaCoreCatalogRepository>()) {
      final serving = repository.findDocumentedCountServing(
        foodId: foodId,
        foodName: foodName,
        foodSource: foodSource,
      );
      if (serving != null) return serving;
    }
    return null;
  }

  Future<DocumentedFoodCountServing?> findDocumentedCupServing({
    required String foodId,
    required String foodName,
    required String foodSource,
  }) async {
    final repository = await _uniqueServingRepository(
      foodId,
      foodName,
      foodSource,
    );
    return repository is UsdaCoreCatalogRepository
        ? repository.findDocumentedCupServing(
            foodId: foodId,
            foodName: foodName,
            foodSource: foodSource,
          )
        : null;
  }

  Future<DocumentedFoodCountServing?> findDocumentedMobileServing({
    required String foodId,
    required String foodName,
    required String foodSource,
  }) async {
    final repository = await _uniqueServingRepository(
      foodId,
      foodName,
      foodSource,
    );
    return repository is MobileCatalogFoodRepository
        ? repository.findDocumentedServing(
            foodId: foodId,
            foodName: foodName,
            foodSource: foodSource,
          )
        : null;
  }

  Future<UnifiedFoodRepository?> _uniqueServingRepository(
    String foodId,
    String foodName,
    String foodSource,
  ) async {
    UnifiedFoodRepository? matched;
    for (final repository in _repositories) {
      final row = await repository.findById(foodId);
      if (row?.name != foodName || row?.sourceLabel != foodSource) continue;
      if (matched != null) return null;
      matched = repository;
    }
    return matched;
  }

  @override
  Future<UnifiedFood?> findByBarcode(String barcode) async =>
      (await resolveBarcode(barcode)).food;

  @override
  Future<BarcodeResolution> resolveBarcode(String barcode) async {
    final resolutions = <BarcodeResolution>[];
    for (final repository in _repositories) {
      resolutions.add(await repository.resolveBarcode(barcode));
    }
    final candidates = _uniqueFoods(
      resolutions.expand((resolution) => resolution.candidates),
    );
    final identity = resolutions.first.identity;
    final status = switch (candidates.length) {
      0 =>
        resolutions.any(
              (resolution) =>
                  resolution.status == BarcodeResolutionStatus.invalid,
            )
            ? BarcodeResolutionStatus.invalid
            : BarcodeResolutionStatus.notFound,
      1 => BarcodeResolutionStatus.resolved,
      _ => BarcodeResolutionStatus.ambiguous,
    };
    return BarcodeResolution(
      identity: identity,
      status: status,
      candidates: candidates,
    );
  }

  @override
  Future<List<FoodDuplicateCandidate>> findDuplicateCandidates(
    UnifiedFood incoming, {
    FoodDuplicateKind minimumKind = FoodDuplicateKind.possible,
    int limit = 20,
  }) async => FoodDeduplicationEngine.findCandidates(
    incoming: incoming,
    existing: await getAll(),
    minimumKind: minimumKind,
    limit: limit,
  );

  @override
  Future<List<FoodMigrationPlan>> auditMigration({int limit = 1000}) async =>
      const <FoodMigrationPlan>[];

  @override
  Future<FoodQualityAudit> auditQuality({
    FoodConfidenceLevel? maximumConfidence,
    FoodQualityIssue? issue,
    int limit = 1000,
  }) async => FoodQualityAuditEngine.audit(
    (await getAll()).take(limit),
    maximumConfidence: maximumConfidence,
    issue: issue,
    limit: limit,
  );

  @override
  Future<FoodFoundationIntegrityReport> auditFoundationIntegrity({
    int migrationLimit = 1000,
    int duplicatePairLimit = 10000,
  }) async => FoodFoundationIntegrityEngine.audit(
    await getAll(),
    migrationLimit: migrationLimit,
    duplicatePairLimit: duplicatePairLimit,
  );

  List<UnifiedFood> _uniqueFoods(Iterable<UnifiedFood> foods) {
    final byIdentity = <String, UnifiedFood>{};
    for (final food in foods) {
      byIdentity.putIfAbsent(_identity(food), () => food);
    }
    return byIdentity.values.toList(growable: false);
  }

  String _identity(UnifiedFood food) =>
      _searchIdentity(food.name, food.serving.grams, food.barcode);

  String _searchIdentity(String name, double grams, String? barcode) =>
      barcode?.trim().isNotEmpty == true
      ? 'barcode:$barcode'
      : '${name.trim().toLowerCase()}|$grams';
}
