import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../database/catalog_nutrient_evidence.dart';
import '../database/food_basis_evidence.dart';
import '../database/nutrient_evidence.dart';
import '../database/printed_label_clear_intents.dart';
import '../database/stored_printed_label_nutrition.dart';
import '../database/unit_food_evidence.dart';
import '../database/database_scope.dart';
import '../../features/nutrition/adapters/unified_food_adapter.dart';
import '../../features/nutrition/domain/barcode_volume_portions.dart';
import '../../features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import '../../features/nutrition/domain/food_access.dart';
import '../../features/nutrition/domain/unified_food.dart';
import '../../features/nutrition/repositories/unified_food_repository.dart';
import '../../features/nutrition/services/food_access_engine.dart';
import '../../features/nutrition/services/food_deduplication_engine.dart';
import '../../features/nutrition/services/food_foundation_integrity_engine.dart';
import '../../features/nutrition/services/food_migration_engine.dart';
import '../../features/nutrition/services/food_quality_engine.dart';
import '../../features/nutrition/services/food_search_normalizer.dart';
import '../../features/nutrition/services/offline_food_search_pipeline.dart';
import '../../features/nutrition/services/offline_barcode_resolver.dart';
part 'food_repository_ranking.dart';
part 'food_repository_validation.dart';
part 'food_repository_access.dart';
part 'food_repository_read_streams.dart';
part 'food_repository_custom_writes.dart';
part 'food_repository_catalog_materialization.dart';

// Keep historical shared snapshots readable by diary local ID, without
// reinstating them in a new generic food search or a personal quick-add list.
Expression<bool> _discoverableFood($FoodsTable row) =>
    row.deletedAt.isNull() &
    row.uuid.like('$qaSharedFoodIdPrefix%').not() &
    row.source.isIn(UnitFoodEvidence.importedMealSummarySources).not();

class FoodRepository
    with _FoodRepositoryReadStreams, _FoodRepositoryAccessMethods
    implements UnifiedFoodRepository {
  @override
  final AppDatabase _database;
  @override
  final UnifiedFoodAdapter _adapter;
  final OfflineFoodSearchPipeline _searchPipeline;
  final OfflineBarcodeResolver _barcodeResolver;
  @override
  final FoodAccessEngine _foodAccessEngine;

  FoodRepository(
    this._database, {
    this._adapter = const UnifiedFoodAdapter(),
    this._searchPipeline = const OfflineFoodSearchPipeline(),
    this._barcodeResolver = const OfflineBarcodeResolver(),
    this._foodAccessEngine = const FoodAccessEngine(),
  });

  String? get localOwnerId => _database.localOwnerId;

  Future<int> addFood({
    required String name,
    required String category,
    required double calories,
    required double protein,
    required double carbs,
    required double fats,
    String? arabicName,
    String? barcode,
    double? servingSize,
    String? servingUnit,
    bool isCustom = true,
    String source = 'local',
    bool verified = false,
    String keywords = '',
    double? fiber,
    double? sugar,
    double? sodium,
    double? potassium,
    double? calcium,
    double? magnesium,
    double? phosphorus,
    double? iron,
    double? vitaminC,
    Map<FoodNutrient, double?> additionalNutrients = const {},
    String? uuid,
    bool caloriesKnown = true,
    bool proteinKnown = true,
    bool carbsKnown = true,
    bool fatsKnown = true,
    ConfirmedPrintedLabelNutrition? printedLabelNutrition,
    bool Function()? isCurrent,
  }) => _addCustomFood(
    name: name,
    category: category,
    calories: calories,
    protein: protein,
    carbs: carbs,
    fats: fats,
    arabicName: arabicName,
    barcode: barcode,
    servingSize: servingSize,
    servingUnit: servingUnit,
    isCustom: isCustom,
    source: source,
    verified: verified,
    keywords: keywords,
    fiber: fiber,
    sugar: sugar,
    sodium: sodium,
    potassium: potassium,
    calcium: calcium,
    magnesium: magnesium,
    phosphorus: phosphorus,
    iron: iron,
    vitaminC: vitaminC,
    additionalNutrients: additionalNutrients,
    uuid: uuid,
    caloriesKnown: caloriesKnown,
    proteinKnown: proteinKnown,
    carbsKnown: carbsKnown,
    fatsKnown: fatsKnown,
    printedLabelNutrition: printedLabelNutrition,
    isCurrent: isCurrent,
  );

  Future<void> updateCustomFood({
    required int id,
    required String name,
    required String category,
    required double calories,
    required double protein,
    required double carbs,
    required double fats,
    String? arabicName,
    String? barcode,
    required double servingSize,
    required String servingUnit,
    double? fiber,
    double? sugar,
    double? sodium,
    double? potassium,
    double? calcium,
    double? magnesium,
    double? phosphorus,
    double? iron,
    double? vitaminC,
    String? source,
    Map<FoodNutrient, double?> additionalNutrients = const {},
    bool caloriesKnown = true,
    bool proteinKnown = true,
    bool carbsKnown = true,
    bool fatsKnown = true,
    Value<ConfirmedPrintedLabelNutrition?> printedLabelNutrition =
        const Value.absent(),
    bool Function()? isCurrent,
  }) => _updateCustomFood(
    id: id,
    name: name,
    category: category,
    calories: calories,
    protein: protein,
    carbs: carbs,
    fats: fats,
    arabicName: arabicName,
    barcode: barcode,
    servingSize: servingSize,
    servingUnit: servingUnit,
    fiber: fiber,
    sugar: sugar,
    sodium: sodium,
    potassium: potassium,
    calcium: calcium,
    magnesium: magnesium,
    phosphorus: phosphorus,
    iron: iron,
    vitaminC: vitaminC,
    source: source,
    additionalNutrients: additionalNutrients,
    caloriesKnown: caloriesKnown,
    proteinKnown: proteinKnown,
    carbsKnown: carbsKnown,
    fatsKnown: fatsKnown,
    printedLabelNutrition: printedLabelNutrition,
    isCurrent: isCurrent,
  );

  Stream<List<Food>> watchFoods() {
    return (_database.select(_database.foods)
          ..where(_discoverableFood)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .watch();
  }

  @override
  Future<List<Food>> getFoods() {
    return (_database.select(_database.foods)
          ..where(_discoverableFood)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
  }

  Future<void> repairBundledFoodNutrients({
    required int id,
    required String source,
    required double fiber,
    required double sugar,
    required double sodium,
    required double potassium,
    required double calcium,
    required double magnesium,
    double? phosphorus,
  }) async {
    final food = await (_database.select(
      _database.foods,
    )..where((row) => row.id.equals(id))).getSingle();
    if (food.isCustom) return;
    await (_database.update(
      _database.foods,
    )..where((row) => row.id.equals(id))).write(
      FoodsCompanion(
        fiber: Value(fiber),
        sugar: Value(sugar),
        sodium: Value(sodium),
        potassium: Value(potassium),
        calcium: Value(calcium),
        magnesium: Value(magnesium),
        phosphorus: Value(phosphorus ?? 0),
        nutrientEvidenceMask: Value(
          food.nutrientEvidenceMask |
              NutrientEvidenceMask.fromValues(
                fiber: fiber,
                sugar: sugar,
                sodium: sodium,
                potassium: potassium,
                calcium: calcium,
                magnesium: magnesium,
                phosphorus: phosphorus,
              ),
        ),
        source: Value(source),
        verified: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteCustomFood(int id) async {
    final existing = await _customFood(id);
    final now = DateTime.now();
    await (_database.update(
      _database.foods,
    )..where((row) => row.id.equals(id))).write(
      FoodsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        revision: Value(existing.revision + 1),
        syncStatus: const Value('pendingDelete'),
      ),
    );
  }

  Future<void> _writeCatalogEvidence(
    Food row,
    Map<FoodNutrient, double?> values,
  ) async {
    final raw = FoodBasisEvidence.encodeCatalog(
      row,
      values,
      ownerKey: row.isCustom
          ? LocalDatabaseScope.keyForOwner(_database.localOwnerId)
          : null,
    );
    if (raw == row.foodEvidenceJson) return;
    await (_database.update(_database.foods)..where((r) => r.id.equals(row.id)))
        .write(FoodsCompanion(foodEvidenceJson: Value(raw)));
  }

  Future<Food> materializeUnifiedFood(
    UnifiedFood food, {
    bool Function()? isCurrent,
  }) => _materializeCatalogFood(food, isCurrent: isCurrent);

  Future<Food> materializeBarcodeVolumeFood(UnifiedFood food) {
    final barcode = FoodSearchNormalizer.normalizeBarcode(food.barcode ?? '');
    if (barcode.isEmpty || !BarcodeVolumePortions.hasFoodBasis(food, barcode)) {
      throw StateError('Invalid barcode nutrition per 100 mL');
    }
    return _materializeCatalogFood(food, volumeBasis: true);
  }

  Future<Food> _materializeCatalogFood(
    UnifiedFood food, {
    bool Function()? isCurrent,
    bool volumeBasis = false,
  }) async {
    void verifyCurrent() {
      if (isCurrent != null && !isCurrent()) {
        throw StateError('Food selection retired.');
      }
    }

    verifyCurrent();
    await (_database.select(_database.foods)..limit(1)).get();
    return _database.transaction(() async {
      verifyCurrent();
      final localId = food.localId;
      if (localId != null) {
        final selected =
            await (_database.select(_database.foods)..where(
                  (row) =>
                      row.id.equals(localId) &
                      row.uuid.equals(food.id) &
                      row.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (selected == null) {
          throw StateError('The selected local food is no longer available');
        }
        verifyCurrent();
        return selected;
      }
      final materialized = await _materializeUnifiedFood(
        food,
        volumeBasis: volumeBasis,
      );
      verifyCurrent();
      return materialized;
    });
  }

  Future<List<Food>> search(String query, {int limit = 50}) async {
    if (FoodSearchNormalizer.normalize(query).isEmpty) {
      final foods = await getFoods();
      return _rankPersonalizedFoods(foods, limit: limit);
    }

    final foods = await _searchCandidates(query);

    final hits = _searchPipeline.search(
      foods: _adapter.adaptAll(foods),
      query: query,
      limit: limit,
    );
    final byId = <int, Food>{for (final food in foods) food.id: food};
    return hits
        .map((hit) => hit.food.localId == null ? null : byId[hit.food.localId!])
        .whereType<Food>()
        .toList(growable: false);
  }

  Future<List<Food>> searchCustomFoods(String query, {int limit = 50}) async {
    if (FoodSearchNormalizer.normalize(query).isEmpty) {
      final foods = (await getFoods())
          .where((food) => food.isCustom)
          .toList(growable: false);
      return _rankPersonalizedFoods(foods, limit: limit);
    }

    final foods = await _searchCandidates(query, customOnly: true);

    final hits = _searchPipeline.search(
      foods: _adapter.adaptAll(foods),
      query: query,
      limit: limit,
    );
    final byId = <int, Food>{for (final food in foods) food.id: food};
    return hits
        .map((hit) => hit.food.localId == null ? null : byId[hit.food.localId!])
        .whereType<Food>()
        .toList(growable: false);
  }

  @override
  Future<List<FoodSearchHit>> searchUnified(
    String query, {
    int limit = 50,
  }) async {
    if (FoodSearchNormalizer.normalize(query).isEmpty) {
      final foods = await getFoods();
      final ranked = await _rankPersonalizedFoods(foods, limit: limit);
      return List<FoodSearchHit>.unmodifiable(
        ranked.map(
          (food) => FoodSearchHit(
            food: _adapter.adapt(food),
            score: 1,
            reasons: const <String>['personalized-empty-query'],
          ),
        ),
      );
    }

    final foods = await _searchCandidates(query);
    return _searchPipeline.search(
      foods: _adapter.adaptAll(foods),
      query: query,
      limit: limit,
    );
  }

  @override
  Stream<List<UnifiedFood>> watchAll() => watchFoods().map(_adapter.adaptAll);

  @override
  Future<List<UnifiedFood>> getAll() async =>
      _adapter.adaptAll(await getFoods());

  Future<Food?> findActiveFoodById(int id) =>
      (_database.select(_database.foods)
            ..where((row) => row.id.equals(id) & row.deletedAt.isNull()))
          .getSingleOrNull();

  @override
  Future<UnifiedFood?> findById(String id) async {
    final normalized = id.trim();
    if (normalized.isEmpty || isQaSharedFoodId(normalized)) return null;
    final food =
        await (_database.select(_database.foods)..where(
              (row) => row.uuid.equals(normalized) & row.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    return food == null ? null : _adapter.adapt(food);
  }

  @override
  Future<UnifiedFood?> findByBarcode(String barcode) async {
    final normalized = FoodSearchNormalizer.normalizeBarcode(barcode);
    if (normalized.isEmpty) return null;
    final foods = await getFoods();
    for (final food in foods) {
      if (FoodSearchNormalizer.normalizeBarcode(food.barcode ?? '') ==
          normalized) {
        return _adapter.adapt(food);
      }
    }
    return null;
  }

  @override
  Future<BarcodeResolution> resolveBarcode(String barcode) async {
    return _barcodeResolver.resolve(
      barcode: barcode,
      foods: _adapter.adaptAll(await getFoods()),
    );
  }

  @override
  Future<List<FoodDuplicateCandidate>> findDuplicateCandidates(
    UnifiedFood incoming, {
    FoodDuplicateKind minimumKind = FoodDuplicateKind.possible,
    int limit = 20,
  }) async {
    final existing = _adapter.adaptAll(await getFoods());
    return FoodDeduplicationEngine.findCandidates(
      incoming: incoming,
      existing: existing,
      minimumKind: minimumKind,
      limit: limit,
    );
  }

  @override
  Future<List<FoodMigrationPlan>> auditMigration({int limit = 1000}) async {
    return FoodMigrationEngine.auditAll(
      _adapter.adaptAll(await getFoods()),
      limit: limit,
    );
  }

  @override
  Future<FoodQualityAudit> auditQuality({
    FoodConfidenceLevel? maximumConfidence,
    FoodQualityIssue? issue,
    int limit = 1000,
  }) async {
    return FoodQualityAuditEngine.audit(
      _adapter.adaptAll(await getFoods()),
      maximumConfidence: maximumConfidence,
      issue: issue,
      limit: limit,
    );
  }

  @override
  Future<FoodFoundationIntegrityReport> auditFoundationIntegrity({
    int migrationLimit = 1000,
    int duplicatePairLimit = 10000,
  }) async {
    return FoodFoundationIntegrityEngine.audit(
      _adapter.adaptAll(await getFoods()),
      migrationLimit: migrationLimit,
      duplicatePairLimit: duplicatePairLimit,
    );
  }
}
