import 'dart:async';
import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../domain/barcode_identity.dart';
import '../domain/unified_food.dart';
import 'catalog_food_preview.dart';
import '../services/food_deduplication_engine.dart';
import '../services/food_foundation_integrity_engine.dart';
import '../services/food_migration_engine.dart';
import '../services/food_quality_engine.dart';
import '../services/food_search_normalizer.dart';
import '../services/food_search_assistance.dart';
import '../services/offline_barcode_resolver.dart';
import '../services/offline_food_search_pipeline.dart';

/// Read-only adapter over a BIL mobile catalog produced by BIL-FOOD-006.
///
/// The repository understands only the compact BIL delivery schema. It never
/// reads USDA tables or source-specific identifiers.
class MobileCatalogFoodRepository implements CatalogFoodPreviewRepository {
  static const FoodSearchAssistance _searchAssistance = FoodSearchAssistance();
  static const _serving = FoodServing(amount: 100, unit: 'g', grams: 100);
  final Database _database;
  final bool _ownsDatabase;
  final CatalogFoodOrigin _origin;
  List<UnifiedFood>? _cache;
  bool _closed = false;
  bool _hasPreviewNutrientFilter = false;

  factory MobileCatalogFoodRepository.open(
    String path, {
    OfflineFoodSearchPipeline searchPipeline =
        const OfflineFoodSearchPipeline(),
    OfflineBarcodeResolver barcodeResolver = const OfflineBarcodeResolver(),
  }) {
    final catalog = openPreviewCatalog(path);
    return MobileCatalogFoodRepository._opened(
      catalog.database,
      catalog.origin,
    );
  }

  MobileCatalogFoodRepository._opened(this._database, this._origin)
    : _ownsDatabase = true {
    try {
      _validateSchema();
    } on Object {
      _database.close();
      rethrow;
    }
  }

  MobileCatalogFoodRepository.fromDatabase(
    this._database, {
    this._ownsDatabase = false,
    OfflineFoodSearchPipeline searchPipeline =
        const OfflineFoodSearchPipeline(),
    OfflineBarcodeResolver barcodeResolver = const OfflineBarcodeResolver(),
  }) : _origin = CatalogFoodOrigin.inMemory() {
    _validateSchema();
  }

  @override
  bool get supportsPreviews => true;

  @override
  Future<UnifiedFood?> hydratePreview(CatalogFoodPreview preview) async =>
      preview.origin == _origin ? findById(preview.id) : null;

  Map<String, String> get metadata {
    _ensureOpen();
    final rows = _database.select('SELECT key, value FROM catalog_metadata');
    return Map<String, String>.unmodifiable({
      for (final row in rows) row['key'] as String: row['value'] as String,
    });
  }

  String? get profileId {
    final raw = metadata['profile'];
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic>
        ? decoded['profile_id'] as String?
        : null;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _cache = null;
    if (_ownsDatabase) _database.close();
  }

  @override
  Stream<List<UnifiedFood>> watchAll() =>
      Stream<List<UnifiedFood>>.fromFuture(getAll());

  @override
  Future<List<UnifiedFood>> getAll() async {
    _ensureOpen();
    return _cache ??= List<UnifiedFood>.unmodifiable(_readFoods());
  }

  @override
  Future<UnifiedFood?> findById(String id) async {
    _ensureOpen();
    final rows = _database.select(
      'SELECT bil_food_id FROM food WHERE bil_food_id = ? LIMIT 1',
      <Object?>[id],
    );
    if (rows.isEmpty) return null;
    return _readFood(id);
  }

  @override
  Future<List<FoodSearchHit>> searchUnified(
    String query, {
    int limit = 50,
  }) async {
    final ranked = _searchRows(query, limit: limit, columns: 'f.bil_food_id');
    return List<FoodSearchHit>.unmodifiable(
      ranked.rows.map(
        (row) => FoodSearchHit(
          food: _readFood(row['bil_food_id'] as String),
          score: ranked.baseScore - ((row['rank'] as num?)?.toDouble() ?? 0),
          reasons: ranked.reasons,
        ),
      ),
    );
  }

  @override
  Future<List<CatalogFoodPreview>> searchPreviews(
    String query, {
    int limit = 50,
  }) async {
    final ranked = _searchRows(
      query,
      limit: limit,
      columns:
          'f.bil_food_id, f.name_en, f.name_ar, f.food_kind, f.quality_score',
    );
    final previews = <CatalogFoodPreview>[];
    const batchSize = 250;
    for (var offset = 0; offset < ranked.rows.length; offset += batchSize) {
      final batch = ranked.rows.skip(offset).take(batchSize).toList();
      final ids = batch.map((row) => row['bil_food_id']).toList();
      final slots = List.filled(ids.length, '?').join(', ');
      final aliases = <String, List<Row>>{};
      for (final alias in _database.select(
        'SELECT bil_food_id, language, name, name_type FROM alias '
        'WHERE bil_food_id IN ($slots) ORDER BY alias_id',
        ids,
      )) {
        (aliases[alias['bil_food_id'] as String] ??= []).add(alias);
      }
      final barcodes = <String, String?>{
        for (final row in _database.select(
          'SELECT f.bil_food_id, '
          '(SELECT b.normalized_gtin FROM barcode b WHERE b.bil_food_id = f.bil_food_id '
          'ORDER BY b.confidence DESC, b.normalized_gtin LIMIT 1) AS barcode '
          'FROM food f WHERE f.bil_food_id IN ($slots)',
          ids,
        ))
          row['bil_food_id'] as String: row['barcode'] as String?,
      };

      // Filter with the same ID rules as full hydration, including old pack
      // spelling variants. Optional micronutrient rows stay in SQLite.
      _registerPreviewNutrientFilter();
      final coreByFood = <String, Map<FoodNutrient, double>>{};
      for (final row in _database.select(
        'SELECT bil_food_id, bil_nutrient_id, amount FROM nutrient '
        "WHERE basis = 'per_100g' AND bil_food_id IN ($slots) "
        'AND bil_is_preview_nutrient(bil_nutrient_id)',
        ids,
      )) {
        final core = coreByFood[row['bil_food_id'] as String] ??= {};
        core[_mapNutrient(row['bil_nutrient_id'] as String)!] =
            (row['amount'] as num).toDouble();
      }
      for (final row in batch) {
        final id = row['bil_food_id'] as String;
        final display = _readDisplay(row, aliases[id] ?? const []);
        final core = coreByFood[id];
        previews.add(
          CatalogFoodPreview(
            id: id,
            origin: _origin,
            name: display.name,
            arabicName: display.arabicName,
            category: display.category,
            keywords: display.keywords,
            barcode: barcodes[id],
            serving: _serving,
            calories: core?[FoodNutrient.calories],
            protein: core?[FoodNutrient.protein],
            carbohydrates: core?[FoodNutrient.carbohydrates],
            fat: core?[FoodNutrient.fat],
            source: display.source,
            sourceLabel: 'bil-mobile-catalog',
            verified: display.verified,
            score: ranked.baseScore - ((row['rank'] as num?)?.toDouble() ?? 0),
            reasons: ranked.reasons,
          ),
        );
      }
    }
    return List<CatalogFoodPreview>.unmodifiable(previews);
  }

  void _registerPreviewNutrientFilter() {
    if (_hasPreviewNutrientFilter) return;
    _database.createFunction(
      functionName: 'bil_is_preview_nutrient',
      argumentCount: const AllowedArgumentCount(1),
      deterministic: true,
      function: (args) => switch (_mapNutrient(args[0] as String)) {
        FoodNutrient.calories ||
        FoodNutrient.protein ||
        FoodNutrient.carbohydrates ||
        FoodNutrient.fat => 1,
        _ => 0,
      },
    );
    _hasPreviewNutrientFilter = true;
  }

  ({List<Row> rows, double baseScore, List<String> reasons}) _searchRows(
    String query, {
    required int limit,
    required String columns,
  }) {
    _ensureOpen();
    const empty = (rows: <Row>[], baseScore: 0.0, reasons: <String>[]);
    if (limit <= 0) return empty;
    final normalized = FoodSearchNormalizer.normalize(query);
    if (normalized.isEmpty) {
      final rows = _database.select(
        'SELECT $columns, 0.0 AS rank FROM food f '
        'ORDER BY f.quality_score DESC, f.bil_food_id LIMIT ?',
        <Object?>[limit],
      );
      return (rows: rows, baseScore: 1.0, reasons: const ['catalog-order']);
    }

    // Installed packs can contain Arabic names in their source spelling.
    // Keep the typed spelling alongside the folded aliases for FTS retrieval.
    final terms = {
      ..._searchAssistance.expand(query),
      if (RegExp(r'[؀-ۿ]').hasMatch(query)) query.trim(),
    };
    final ftsQuery = terms
        .map(
          (term) => term
              .split(RegExp(r'\s+'))
              .where((token) => token.isNotEmpty)
              .map((token) => '"${token.replaceAll('"', '""')}"*')
              .join(' AND '),
        )
        .where((term) => term.isNotEmpty)
        .map((term) => '($term)')
        .join(' OR ');
    if (ftsQuery.isEmpty) return empty;
    final rows = _database.select(
      'SELECT $columns, bm25(food_fts) AS rank '
      'FROM food_fts JOIN food f ON f.bil_food_id = food_fts.bil_food_id '
      'WHERE food_fts MATCH ? ORDER BY rank ASC, f.quality_score DESC LIMIT ?',
      <Object?>[ftsQuery, limit],
    );
    return (rows: rows, baseScore: 1000.0, reasons: const ['sqlite-fts']);
  }

  @override
  Future<UnifiedFood?> findByBarcode(String barcode) async {
    final resolution = await resolveBarcode(barcode);
    return resolution.food;
  }

  @override
  Future<BarcodeResolution> resolveBarcode(String barcode) async {
    _ensureOpen();
    final identity = BarcodeIdentity.parse(barcode);
    if (!identity.isValid) {
      return BarcodeResolution(
        identity: identity,
        status: BarcodeResolutionStatus.invalid,
        candidates: const <UnifiedFood>[],
      );
    }
    final rows = _database.select(
      'SELECT bil_food_id FROM barcode WHERE normalized_gtin = ? '
      'ORDER BY confidence DESC, bil_food_id ASC',
      <Object?>[identity.digits],
    );
    final candidates = rows
        .map((row) => _readFood(row['bil_food_id'] as String))
        .toList(growable: false);
    final status = switch (candidates.length) {
      0 => BarcodeResolutionStatus.notFound,
      1 => BarcodeResolutionStatus.resolved,
      _ => BarcodeResolutionStatus.ambiguous,
    };
    return BarcodeResolution(
      identity: identity,
      status: status,
      candidates: List<UnifiedFood>.unmodifiable(candidates),
    );
  }

  @override
  Future<List<FoodDuplicateCandidate>> findDuplicateCandidates(
    UnifiedFood incoming, {
    FoodDuplicateKind minimumKind = FoodDuplicateKind.possible,
    int limit = 20,
  }) async {
    final foods = await getAll();
    final candidates = FoodDeduplicationEngine.findCandidates(
      incoming: incoming,
      existing: foods,
      minimumKind: minimumKind,
      limit: limit,
    );
    return List<FoodDuplicateCandidate>.unmodifiable(candidates);
  }

  @override
  Future<List<FoodMigrationPlan>> auditMigration({int limit = 1000}) async =>
      const <FoodMigrationPlan>[];

  @override
  Future<FoodQualityAudit> auditQuality({
    FoodConfidenceLevel? maximumConfidence,
    FoodQualityIssue? issue,
    int limit = 1000,
  }) async {
    final foods = (await getAll()).take(limit);
    return FoodQualityAuditEngine.audit(
      foods,
      maximumConfidence: maximumConfidence,
      issue: issue,
      limit: limit,
    );
  }

  @override
  Future<FoodFoundationIntegrityReport> auditFoundationIntegrity({
    int migrationLimit = 1000,
    int duplicatePairLimit = 10000,
  }) async => FoodFoundationIntegrityEngine.audit(
    await getAll(),
    migrationLimit: migrationLimit,
    duplicatePairLimit: duplicatePairLimit,
  );

  List<UnifiedFood> _readFoods() {
    final rows = _database.select(
      'SELECT bil_food_id FROM food ORDER BY quality_score DESC, bil_food_id ASC',
    );
    return rows
        .map((row) => _readFood(row['bil_food_id'] as String))
        .toList(growable: false);
  }

  UnifiedFood _readFood(String id) {
    final food = _database.select(
      'SELECT * FROM food WHERE bil_food_id = ? LIMIT 1',
      <Object?>[id],
    ).single;
    final aliases = _database.select(
      'SELECT language, name, name_type FROM alias WHERE bil_food_id = ? ORDER BY alias_id',
      <Object?>[id],
    );
    final nutrients = _database.select(
      "SELECT bil_nutrient_id, amount FROM nutrient "
      "WHERE bil_food_id = ? AND basis = 'per_100g'",
      <Object?>[id],
    );
    final barcodes = _database.select(
      'SELECT normalized_gtin FROM barcode WHERE bil_food_id = ? ORDER BY confidence DESC, normalized_gtin LIMIT 1',
      <Object?>[id],
    );

    final display = _readDisplay(food, aliases);
    final nutrientMap = <FoodNutrient, NutrientAmount>{};
    for (final row in nutrients) {
      final nutrient = _mapNutrient(row['bil_nutrient_id'] as String);
      if (nutrient != null) {
        nutrientMap[nutrient] = NutrientAmount.known(
          (row['amount'] as num).toDouble(),
        );
      }
    }
    return UnifiedFood(
      id: id,
      name: display.name,
      arabicName: display.arabicName,
      category: display.category,
      keywords: display.keywords,
      barcode: barcodes.isEmpty
          ? null
          : barcodes.single['normalized_gtin'] as String,
      // The selected nutrient evidence uses a single per-100 g basis.
      serving: _serving,
      nutrients: Map<FoodNutrient, NutrientAmount>.unmodifiable(nutrientMap),
      source: display.source,
      sourceLabel: 'bil-mobile-catalog',
      verified: display.verified,
      isCustom: false,
      updatedAt: DateTime.tryParse(food['updated_at'] as String),
    );
  }

  ({
    String name,
    String? arabicName,
    String category,
    List<String> keywords,
    FoodDataSource source,
    bool verified,
  })
  _readDisplay(Row food, List<Row> aliases) {
    final nameEn = food['name_en'] as String?;
    final nameAr = food['name_ar'] as String?;
    final englishAlias = aliases
        .where((row) => row['language'] == 'en' && row['name_type'] != 'brand')
        .firstOrNull;
    final sourceAliases = aliases.where((row) => row['name_type'] == 'source');
    final sourceAlias =
        sourceAliases.where((row) => row['language'] == 'und').firstOrNull ??
        sourceAliases.firstOrNull;
    final name =
        _nonEmptyText(nameEn) ??
        _nonEmptyText(englishAlias?['name'] as String?) ??
        _nonEmptyText(sourceAlias?['name'] as String?) ??
        _nonEmptyText(nameAr) ??
        (food['bil_food_id'] as String);
    final kind = (food['food_kind'] as String).toLowerCase();
    return (
      name: name,
      arabicName: nameAr,
      category: kind,
      keywords: aliases
          .map((row) => row['name'] as String)
          .toList(growable: false),
      source: kind == 'branded'
          ? FoodDataSource.branded
          : FoodDataSource.foundation,
      verified: (food['quality_score'] as num).toDouble() >= 75,
    );
  }

  String? _nonEmptyText(String? raw) {
    final text = raw?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  FoodNutrient? _mapNutrient(String id) {
    final normalized = id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return switch (normalized) {
      'calories' ||
      'energy' ||
      'kcal' ||
      'usda1008' ||
      'usda2047' ||
      'usda2048' => FoodNutrient.calories,
      'protein' || 'usda1003' => FoodNutrient.protein,
      'carbohydrates' ||
      'carbohydrate' ||
      'carbs' ||
      'usda1005' => FoodNutrient.carbohydrates,
      'fat' || 'totalfat' || 'usda1004' => FoodNutrient.fat,
      'fiber' || 'fibre' || 'usda1079' => FoodNutrient.fiber,
      'sugar' ||
      'totalsugars' ||
      'usda2000' ||
      'usda1063' => FoodNutrient.sugar,
      'sodium' || 'usda1093' => FoodNutrient.sodium,
      'potassium' || 'usda1092' => FoodNutrient.potassium,
      'calcium' || 'usda1087' => FoodNutrient.calcium,
      'magnesium' || 'usda1090' => FoodNutrient.magnesium,
      'phosphorus' || 'usda1091' => FoodNutrient.phosphorus,
      'iron' || 'usda1089' => FoodNutrient.iron,
      'vitaminc' || 'usda1162' => FoodNutrient.vitaminC,
      _ => null,
    };
  }

  void _validateSchema() {
    const required = <String>{
      'catalog_metadata',
      'food',
      'alias',
      'nutrient',
      'portion',
      'barcode',
      'food_fts',
    };
    final rows = _database.select(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final actual = rows.map((row) => row['name'] as String).toSet();
    final missing = required.difference(actual);
    if (missing.isNotEmpty) {
      throw StateError(
        'Invalid BIL mobile catalog; missing tables: ${missing.join(', ')}',
      );
    }
  }

  void _ensureOpen() {
    if (_closed) throw StateError('MobileCatalogFoodRepository is closed');
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
