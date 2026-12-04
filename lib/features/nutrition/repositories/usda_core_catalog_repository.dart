import 'dart:async';

import 'package:sqlite3/sqlite3.dart';

import '../domain/barcode_identity.dart';
import '../domain/serving_measure.dart';
import '../domain/unified_food.dart';
import '../services/food_deduplication_engine.dart';
import '../services/food_foundation_integrity_engine.dart';
import '../services/food_migration_engine.dart';
import '../services/food_quality_engine.dart';
import '../services/food_search_normalizer.dart';
import '../services/food_search_assistance.dart';
import '../services/offline_barcode_resolver.dart';
import '../services/offline_food_search_pipeline.dart';
import 'catalog_food_preview.dart';

/// Read-only adapter for the compact USDA Offline Core catalog.
///
/// Schema:
/// - foods
/// - food_fts
/// - portions
/// - search_alias
/// - catalog_metadata
class UsdaCoreCatalogRepository implements CatalogFoodPreviewRepository {
  static const FoodSearchAssistance _assistance = FoodSearchAssistance();
  // USDA nutrient values use a 100 g basis, independent of portions.
  static const _serving = FoodServing(amount: 100, unit: 'g', grams: 100);
  // Diary search requires four usable amounts. BETWEEN also rejects nulls,
  // nonnumeric SQLite storage classes and positive infinity.
  static const _diaryCore =
      'f.energy_kcal BETWEEN 0 AND ${double.maxFinite} AND '
      'f.protein_g BETWEEN 0 AND ${double.maxFinite} AND '
      'f.carbs_g BETWEEN 0 AND ${double.maxFinite} AND '
      'f.fat_g BETWEEN 0 AND ${double.maxFinite}';
  final Database _database;
  final bool _ownsDatabase;
  final CatalogFoodOrigin _origin;
  bool _closed = false;

  factory UsdaCoreCatalogRepository.open(String path) {
    final catalog = openPreviewCatalog(path);
    return UsdaCoreCatalogRepository._opened(catalog.database, catalog.origin);
  }

  UsdaCoreCatalogRepository._opened(this._database, this._origin)
    : _ownsDatabase = true {
    try {
      _validateSchema();
    } on Object {
      _database.close();
      rethrow;
    }
  }

  UsdaCoreCatalogRepository.fromDatabase(
    this._database, {
    this._ownsDatabase = false,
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

  void close() {
    if (_closed) return;
    _closed = true;
    if (_ownsDatabase) _database.close();
  }

  @override
  Stream<List<UnifiedFood>> watchAll() =>
      Stream<List<UnifiedFood>>.fromFuture(getAll());

  @override
  Future<List<UnifiedFood>> getAll() async {
    _ensureOpen();
    final rows = _database.select(
      'SELECT fdc_id FROM foods '
      'ORDER BY source_dataset, normalized_description LIMIT 5000',
    );
    return List<UnifiedFood>.unmodifiable(
      rows.map((row) => _readFood((row['fdc_id'] as num).toInt())),
    );
  }

  @override
  Future<UnifiedFood?> findById(String id) async {
    _ensureOpen();
    final fdcId = _parseId(id);
    if (fdcId == null) return null;
    final rows = _database.select(
      'SELECT fdc_id FROM foods WHERE fdc_id = ? LIMIT 1',
      <Object?>[fdcId],
    );
    return rows.isEmpty ? null : _readFood(fdcId);
  }

  DocumentedFoodCountServing? findDocumentedCountServing({
    required String foodId,
    required String foodName,
    required String foodSource,
  }) {
    _ensureOpen();
    if (!foodId.startsWith('usda:')) return null;
    final fdcId = _parseId(foodId);
    if (fdcId == null) return null;
    final rows = _database.select(
      'SELECT p.id, p.gram_weight, f.source_dataset '
      'FROM portions p JOIN foods f ON f.fdc_id = p.fdc_id '
      'WHERE p.fdc_id = ? AND f.description = ? AND p.amount = 1 '
      "AND LOWER(TRIM(p.modifier)) = 'date, pitted' LIMIT 2",
      [fdcId, foodName],
    );
    if (rows.length != 1) return null;
    final row = rows.single;
    if (foodSource != 'USDA FoodData Central — ${row['source_dataset']}') {
      return null;
    }
    final grams = (row['gram_weight'] as num?)?.toDouble();
    final version = metadata['catalog_version'];
    if (grams == null ||
        !grams.isFinite ||
        grams < .001 ||
        grams > 100000 ||
        version == null ||
        version.trim().isEmpty) {
      return null;
    }
    return (
      foodId: foodId,
      foodName: foodName,
      foodSource: foodSource,
      catalogVersion: version,
      measure: ServingMeasure(
        id: '$foodId:portion:${row['id']}',
        label: 'Pitted date',
        amount: 1,
        unit: 'item',
        grams: grams,
      ),
    );
  }

  /// Accept a plain one-cup measure or a cup with an explicitly declared
  /// fluid-ounce size. Different weights or cup definitions require more
  /// information than the word "cup" gives us.
  DocumentedFoodCountServing? findDocumentedCupServing({
    required String foodId,
    required String foodName,
    required String foodSource,
  }) {
    _ensureOpen();
    final fdcId = _parseId(foodId);
    if (fdcId == null || foodId != 'usda:$fdcId') return null;
    final rows = _database.select(
      'SELECT p.id, p.unit, p.portion_description, p.modifier, p.gram_weight '
      'FROM portions p JOIN foods f ON f.fdc_id = p.fdc_id '
      'WHERE p.fdc_id = ? AND f.description = ? AND p.amount = 1 '
      "AND 'USDA FoodData Central — ' || f.source_dataset = ? ORDER BY p.id",
      [fdcId, foodName, foodSource],
    );
    ServingMeasure? measure;
    for (final row in rows) {
      final label = _catalogCupLabel(row);
      if (label == null) continue;
      final grams = (row['gram_weight'] as num?)?.toDouble();
      final id = row['id'];
      if (id is! int ||
          id <= 0 ||
          grams == null ||
          !grams.isFinite ||
          grams < .001 ||
          grams > 100000 ||
          (measure != null &&
              (measure.label != label || measure.grams != grams))) {
        return null;
      }
      measure ??= ServingMeasure(
        id: '$foodId:cup:$id',
        label: label,
        amount: 1,
        unit: 'cup',
        grams: grams,
      );
    }
    if (measure == null) return null;
    final version = metadata['catalog_version'];
    if (version == null || version.trim().isEmpty) return null;
    return (
      foodId: foodId,
      foodName: foodName,
      foodSource: foodSource,
      catalogVersion: version,
      measure: measure,
    );
  }

  static final _cupLabel = RegExp(
    r'^(?:1 )?(cup(?: \(\d+(?:\.\d+)? fl oz\))?)$',
  );
  static final _portionCode = RegExp(r'^\d+$');

  String? _catalogCupLabel(Row row) {
    final unit = (row['unit'] as String? ?? '').trim().toLowerCase();
    final description = (row['portion_description'] as String? ?? '')
        .trim()
        .toLowerCase();
    final modifier = (row['modifier'] as String? ?? '').trim().toLowerCase();
    if (unit != 'cup' && unit != 'undetermined') return null;
    if (description.isNotEmpty) {
      // Survey rows put a catalog code in modifier and the actual serving
      // description in portion_description. Preparation qualifiers stay out.
      if (modifier.isNotEmpty && !_portionCode.hasMatch(modifier)) return null;
      return _cupLabel.firstMatch(description)?.group(1);
    }
    if (modifier.isNotEmpty) return _cupLabel.firstMatch(modifier)?.group(1);
    return unit == 'cup' ? 'cup' : null;
  }

  @override
  Future<List<FoodSearchHit>> searchUnified(
    String query, {
    int limit = 50,
  }) async {
    final ranked = _searchRows(query, limit: limit, columns: 'f.fdc_id');
    return List<FoodSearchHit>.unmodifiable(
      ranked.rows.map(
        (row) => FoodSearchHit(
          food: _readFood((row['fdc_id'] as num).toInt()),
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
          'f.fdc_id, f.description, f.source_dataset, f.brand_name, '
          'f.brand_owner, f.branded_category, f.barcode, '
          'f.energy_kcal, f.protein_g, f.carbs_g, f.fat_g',
    );
    return List<CatalogFoodPreview>.unmodifiable(
      ranked.rows.map((row) {
        final fdcId = (row['fdc_id'] as num).toInt();
        final display = _readDisplayFields(row);
        final dataset = row['source_dataset'] as String;
        final calories = (row['energy_kcal'] as num?)?.toDouble();
        final protein = (row['protein_g'] as num?)?.toDouble();
        final carbohydrates = (row['carbs_g'] as num?)?.toDouble();
        final fat = (row['fat_g'] as num?)?.toDouble();
        return CatalogFoodPreview(
          id: 'usda:$fdcId',
          origin: _origin,
          name: display.name,
          arabicName: display.arabicName,
          category: display.category,
          keywords: List<String>.unmodifiable(display.keywords),
          barcode: display.barcode,
          serving: _serving,
          calories: calories,
          protein: protein,
          carbohydrates: carbohydrates,
          fat: fat,
          source: _dataSource(dataset),
          sourceLabel: 'USDA FoodData Central — $dataset',
          verified:
              dataset != 'branded' &&
              calories != null &&
              protein != null &&
              carbohydrates != null &&
              fat != null,
          score: ranked.baseScore - ((row['rank'] as num?)?.toDouble() ?? 0),
          reasons: ranked.reasons,
        );
      }),
    );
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
        'SELECT $columns, 0.0 AS rank FROM foods f '
        'WHERE $_diaryCore '
        "ORDER BY CASE source_dataset "
        "WHEN 'foundation' THEN 0 WHEN 'sr_legacy' THEN 1 ELSE 2 END, "
        'normalized_description LIMIT ?',
        <Object?>[limit],
      );
      return (rows: rows, baseScore: 1.0, reasons: const ['usda-core-order']);
    }

    final terms = <String>{..._assistance.expand(query)};
    final aliasRows = _database.select(
      'SELECT target_term FROM search_alias '
      'WHERE normalized_alias = ? OR normalized_alias LIKE ? '
      'ORDER BY length(normalized_alias), normalized_alias LIMIT 32',
      <Object?>[normalized, '$normalized%'],
    );
    for (final row in aliasRows) {
      final term = (row['target_term'] as String?)?.trim();
      if (term != null && term.isNotEmpty) terms.add(term);
    }

    final ftsClauses = terms
        .map(_ftsExpression)
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (ftsClauses.isEmpty) return empty;

    final ftsQuery = ftsClauses.map((value) => '($value)').join(' OR ');
    final rows = _database.select(
      'SELECT $columns, bm25(food_fts) AS rank '
      'FROM food_fts '
      'JOIN foods f ON f.fdc_id = food_fts.rowid '
      'WHERE food_fts MATCH ? '
      'AND $_diaryCore '
      'ORDER BY '
      "CASE f.source_dataset "
      "WHEN 'foundation' THEN 0 WHEN 'sr_legacy' THEN 1 ELSE 2 END, "
      'rank ASC, f.normalized_description ASC LIMIT ?',
      <Object?>[ftsQuery, limit],
    );

    return (
      rows: rows,
      baseScore: 1000.0,
      reasons: terms.length > 1
          ? const ['sqlite-fts', 'arabic-query-expansion']
          : const ['sqlite-fts'],
    );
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
      'SELECT fdc_id FROM foods WHERE barcode = ? LIMIT 10',
      <Object?>[identity.digits],
    );
    final candidates = rows
        .map((row) => _readFood((row['fdc_id'] as num).toInt()))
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
    final hits = await searchUnified(incoming.name, limit: limit * 2);
    return List<FoodDuplicateCandidate>.unmodifiable(
      FoodDeduplicationEngine.findCandidates(
        incoming: incoming,
        existing: hits.map((hit) => hit.food),
        minimumKind: minimumKind,
        limit: limit,
      ),
    );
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
    (await getAll()).take(migrationLimit),
    migrationLimit: migrationLimit,
    duplicatePairLimit: duplicatePairLimit,
  );

  UnifiedFood _readFood(int fdcId) {
    final row = _database.select(
      'SELECT * FROM foods WHERE fdc_id = ? LIMIT 1',
      <Object?>[fdcId],
    ).single;

    final sourceDataset = row['source_dataset'] as String;
    final display = _readDisplayFields(row);

    final nutrients = <FoodNutrient, NutrientAmount>{};
    _put(nutrients, FoodNutrient.calories, row['energy_kcal']);
    _put(nutrients, FoodNutrient.protein, row['protein_g']);
    _put(nutrients, FoodNutrient.carbohydrates, row['carbs_g']);
    _put(nutrients, FoodNutrient.fat, row['fat_g']);
    _put(
      nutrients,
      FoodNutrient.saturatedFat,
      row.keys.contains('sat_fat_g') ? row['sat_fat_g'] : null,
    );
    _put(nutrients, FoodNutrient.fiber, row['fiber_g']);
    _put(nutrients, FoodNutrient.sugar, row['sugars_g']);
    _put(nutrients, FoodNutrient.sodium, row['sodium_mg']);
    _put(nutrients, FoodNutrient.potassium, row['potassium_mg']);
    _put(nutrients, FoodNutrient.calcium, row['calcium_mg']);
    _put(
      nutrients,
      FoodNutrient.magnesium,
      row.keys.contains('magnesium_mg') ? row['magnesium_mg'] : null,
    );
    _put(nutrients, FoodNutrient.iron, row['iron_mg']);
    final hasDiaryCoreEvidence = const <FoodNutrient>[
      FoodNutrient.calories,
      FoodNutrient.protein,
      FoodNutrient.carbohydrates,
      FoodNutrient.fat,
    ].every((nutrient) => nutrients[nutrient]?.isKnown == true);

    return UnifiedFood(
      id: 'usda:$fdcId',
      name: display.name,
      arabicName: display.arabicName,
      category: display.category,
      keywords: display.keywords,
      barcode: display.barcode,
      serving: _serving,
      nutrients: Map<FoodNutrient, NutrientAmount>.unmodifiable(nutrients),
      source: _dataSource(sourceDataset),
      sourceLabel: 'USDA FoodData Central — $sourceDataset',
      verified: sourceDataset != 'branded' && hasDiaryCoreEvidence,
      isCustom: false,
      updatedAt: DateTime.tryParse(row['publication_date'] as String? ?? ''),
    );
  }

  ({
    String name,
    String? arabicName,
    String category,
    List<String> keywords,
    String? barcode,
  })
  _readDisplayFields(Row row) {
    final name = row['description'] as String;
    final dataset = row['source_dataset'] as String;
    final brand = (row['brand_name'] as String?)?.trim();
    final owner = (row['brand_owner'] as String?)?.trim();
    final category = (row['branded_category'] as String?)?.trim();
    return (
      name: name,
      arabicName: _assistance.arabicNameFor(name),
      category: category?.isNotEmpty == true ? category! : dataset,
      keywords: [
        if (brand?.isNotEmpty == true) brand!,
        if (owner?.isNotEmpty == true) owner!,
        dataset,
      ],
      barcode: (row['barcode'] as String?)?.trim(),
    );
  }

  FoodDataSource _dataSource(String dataset) => switch (dataset) {
    'foundation' || 'fndds' => FoodDataSource.foundation,
    'sr_legacy' => FoodDataSource.legacy,
    'branded' => FoodDataSource.branded,
    _ => FoodDataSource.unknown,
  };

  void _put(
    Map<FoodNutrient, NutrientAmount> target,
    FoodNutrient nutrient,
    Object? raw,
  ) {
    if (raw is num && raw.isFinite && raw >= 0) {
      target[nutrient] = NutrientAmount.known(raw.toDouble());
    }
  }

  int? _parseId(String id) {
    final normalized = id.trim();
    final raw = normalized.startsWith('usda:')
        ? normalized.substring('usda:'.length)
        : normalized;
    return int.tryParse(raw);
  }

  String _ftsExpression(String term) {
    return term
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .map((token) => '"${token.replaceAll('"', '""')}"*')
        .join(' AND ');
  }

  void _validateSchema() {
    const required = <String>{
      'catalog_metadata',
      'foods',
      'food_fts',
      'portions',
      'search_alias',
    };
    final rows = _database.select(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final actual = rows.map((row) => row['name'] as String).toSet();
    final missing = required.difference(actual);
    if (missing.isNotEmpty) {
      throw StateError(
        'Invalid USDA Core catalog; missing tables: ${missing.join(', ')}',
      );
    }
  }

  void _ensureOpen() {
    if (_closed) throw StateError('USDA Core catalog is closed');
  }
}
