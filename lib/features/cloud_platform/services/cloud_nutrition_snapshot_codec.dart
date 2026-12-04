import '../../../data/database/final_vision_nutrition.dart';
import '../../../data/database/vision_estimate_evidence.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../nutrition/domain/unified_food.dart';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/database_scope.dart';
import '../../../data/database/food_basis_evidence.dart';
import '../../../data/database/meal_food_evidence.dart';
import '../../../data/database/stored_printed_label_nutrition.dart';
import '../../../data/repositories/diary_day_evidence_store.dart';
import '../../../data/repositories/diary_meal_slots_repository.dart';
import '../../../data/repositories/first_meal_milestone.dart';
import '../../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../daily_log/domain/diary_day_evidence.dart';
import '../../daily_log/domain/diary_meal_slot.dart';
import '../../intelligence_center/domain/food_v2/coach_food_v2.dart'
    show CoachFoodQuantityKind;
import '../../nutrition/domain/confirmed_printed_label_nutrition.dart';
import '../../nutrition/domain/nutrition_goal_snapshot.dart';
import '../../recipe_import/domain/trusted_recipe.dart';
import '../../recipe_import/repositories/trusted_recipe_repository.dart';
import '../../recipe_import/services/trusted_recipe_parser.dart';
import 'local_data_account_boundary.dart';

part 'cloud_nutrition_snapshot_rows.dart';
part 'cloud_nutrition_custom_diary_meal.dart';
part 'cloud_nutrition_snapshot_collections.dart';
part 'cloud_nutrition_vision_day.dart';
part 'cloud_nutrition_printed_label_attachment.dart';
part 'cloud_nutrition_printed_label_attachment_rows.dart';

const _sharedNutritionMealTypes = [...legacyDiaryMealSlotIds, 'other'];

/// A logical cloud identity never contains a device-local SQLite row number.
final class CloudNutritionSnapshot {
  const CloudNutritionSnapshot({
    required this.scope,
    required this.type,
    required this.id,
    required this.deleted,
    required this.data,
  });

  final String scope, type, id;
  final bool deleted;
  final Map<String, Object?> data;
  String get key => '$scope:$type:$id';

  Map<String, Object?> toJson() => {
    'scope': scope,
    'type': type,
    'id': id,
    'deleted': deleted,
    'data': data,
  };

  factory CloudNutritionSnapshot.fromJson(Map<String, Object?> value) {
    if (value.keys.toSet().difference(const {
          'scope',
          'type',
          'id',
          'deleted',
          'data',
        }).isNotEmpty ||
        value['scope'] is! String ||
        value['type'] is! String ||
        value['id'] is! String ||
        value['deleted'] is! bool) {
      throw const FormatException('Invalid cloud nutrition record.');
    }
    return CloudNutritionSnapshot(
      scope: value['scope']! as String,
      type: value['type']! as String,
      id: value['id']! as String,
      deleted: value['deleted']! as bool,
      data: _objectMap(value['data']),
    );
  }
}

/// SQLite side of the separately consented nutrition/goal cloud contract.
/// Server revision comparison and pending-local preimages belong to the sync
/// engine. This codec never resolves conflicts using a wall clock.
final class CloudNutritionSnapshotCodec {
  CloudNutritionSnapshotCodec(
    this.database, {
    required this.ownerId,
    required this.ownerIsCurrent,
  });

  static const schema = 'bil.nutrition.snapshot.v1';
  static const referenceVersion = 'fda_label_dv_2026_10_11';
  static const referencePreference = 'goal.cloudReferenceVersion.v1';
  static const _foodDeletionPrefix = 'cloud.restore.foodDeletion.v1.';
  final AppDatabase database;
  final String ownerId;
  final bool Function() ownerIsCurrent;

  String get _ownerKey => LocalDatabaseScope.keyForOwner(ownerId);
  Map<String, Object?> get _header => {'schema': schema, 'ownerId': ownerId};

  /// Resetting all overrides is an editable empty snapshot, not a permanent
  /// tombstone for this account's one nutrition-goals identity.
  CloudNutritionSnapshot emptyGoalsSnapshot() => CloudNutritionSnapshot(
    scope: 'goals',
    type: 'goals',
    id: 'nutrition-goals',
    deleted: false,
    data: {
      ..._header,
      'referenceVersion': referenceVersion,
      'values': const <String, String>{},
    },
  );

  Future<void> _checkOwner() async {
    if (!ownerIsCurrent() ||
        ownerId.trim().isEmpty ||
        database.localOwnerId != ownerId ||
        await LocalDataAccountBoundary(database).readBoundOwnerId() !=
            ownerId ||
        !ownerIsCurrent()) {
      throw StateError('nutrition_cloud_owner_changed');
    }
  }

  Future<List<CloudNutritionSnapshot>> capture({
    required Set<String> scopes,
    String? recordType,
    String? recordId,
    Set<String>? mealDayKeys,
  }) => _capture(
    scopes: scopes,
    recordType: recordType,
    recordId: recordId,
    mealDayKeys: mealDayKeys,
  );

  Future<List<CloudNutritionSnapshot>> _capture({
    required Set<String> scopes,
    String? recordType,
    String? recordId,
    Set<String>? mealDayKeys,
    List<String>? customSlotIds,
  }) async {
    if ((recordType == null) != (recordId == null) ||
        (recordType != null &&
            !const {'meal', 'food', 'recipe', 'goals'}.contains(recordType)) ||
        (mealDayKeys != null &&
            (recordType != null || !scopes.contains('nutrition')))) {
      throw const FormatException('Invalid nutrition snapshot selector.');
    }
    await _checkOwner();
    return database.transaction(() async {
      await _checkOwner();
      final output = <CloudNutritionSnapshot>[];
      if (scopes.contains('nutrition')) {
        final capturedMealTypes = customSlotIds ?? _sharedNutritionMealTypes;
        final legacyMealIds = database.selectOnly(database.meals)
          ..addColumns([database.meals.id])
          ..where(database.meals.type.isIn(capturedMealTypes));
        final localOnlyMealIds = database.selectOnly(database.meals)
          ..addColumns([database.meals.id])
          ..where(database.meals.type.isNotIn(_sharedNutritionMealTypes));
        final legacyItemFoods = database.selectOnly(database.mealItems)
          ..addColumns([database.mealItems.foodId])
          ..where(database.mealItems.mealId.isInQuery(legacyMealIds));
        final localOnlyItemFoods = database.selectOnly(database.mealItems)
          ..addColumns([database.mealItems.foodId])
          ..where(database.mealItems.mealId.isInQuery(localOnlyMealIds));
        final dayMealIds = mealDayKeys == null
            ? null
            : (database.selectOnly(database.meals)
                ..addColumns([database.meals.id])
                ..where(
                  database.meals.dayKey.isIn(mealDayKeys) &
                      database.meals.type.isIn(capturedMealTypes) &
                      database.meals.deletedAt.isNull(),
                ));
        final dayItems = dayMealIds == null
            ? null
            : (database.selectOnly(database.mealItems)
                ..addColumns([database.mealItems.foodId])
                ..where(database.mealItems.mealId.isInQuery(dayMealIds)));
        final meals = mealDayKeys != null
            ? await (database.select(database.meals)..where(
                    (row) =>
                        row.dayKey.isIn(mealDayKeys) &
                        row.type.isIn(capturedMealTypes) &
                        row.deletedAt.isNull(),
                  ))
                  .get()
            : recordType == null
            ? await (database.select(
                database.meals,
              )..where((row) => row.type.isIn(capturedMealTypes))).get()
            : recordType == 'meal'
            ? await (database.select(database.meals)..where(
                    (row) =>
                        row.uuid.equals(recordId!) &
                        row.type.isIn(capturedMealTypes),
                  ))
                  .get()
            : const <Meal>[];
        final items = dayMealIds != null
            ? await (database.select(
                database.mealItems,
              )..where((row) => row.mealId.isInQuery(dayMealIds))).get()
            : recordType == null
            ? await (database.select(
                database.mealItems,
              )..where((row) => row.mealId.isInQuery(legacyMealIds))).get()
            : recordType == 'meal'
            ? await (database.select(database.mealItems)..where(
                    (row) => row.mealId.isIn(meals.map((meal) => meal.id)),
                  ))
                  .get()
            : const <MealItem>[];
        final allRecipes =
            recordType == 'meal' || mealDayKeys != null || customSlotIds != null
            ? const <SavedTrustedRecipe>[]
            : await TrustedRecipeRepository(
                PreferencesRepository(database),
              ).load();
        final recipes = allRecipes
            .where(
              (recipe) =>
                  recordType == null ||
                  (recordType == 'recipe' && recipe.id == recordId),
            )
            .toList();
        final recipeFoodIds = <String>{
          for (final recipe in allRecipes)
            for (final ingredient in recipe.recipe.ingredients)
              if (ingredient.sourceRecordId != null)
                ingredient.sourceRecordId!.startsWith('local:')
                    ? ingredient.sourceRecordId!.substring(6)
                    : ingredient.sourceRecordId!,
        };
        // The installed search catalog may contain hundreds of thousands of
        // foods. Backup reads only user foods and actual diary dependencies.
        final foodQuery = database.select(database.foods);
        final candidateFood = database.foods;
        final legacyVisionFood =
            candidateFood.source.equals(VisionFoodEvidence.source) &
            candidateFood.foodEvidenceJson.isNotNull() &
            (candidateFood.id.isNotInQuery(localOnlyItemFoods) |
                candidateFood.id.isInQuery(legacyItemFoods));
        if (dayItems != null) {
          foodQuery.where((food) => food.id.isInQuery(dayItems));
        } else if (recordType == null) {
          foodQuery.where(
            (food) =>
                food.isCustom.equals(true) |
                legacyVisionFood |
                food.id.isInQuery(legacyItemFoods),
          );
        } else if (recordType == 'meal') {
          foodQuery.where(
            (food) => food.id.isIn(items.map((item) => item.foodId)),
          );
        } else if (recordType == 'food') {
          foodQuery.where(
            (food) =>
                food.uuid.equals(recordId!) &
                (food.isCustom.equals(true) |
                    legacyVisionFood |
                    food.id.isInQuery(legacyItemFoods) |
                    food.uuid.isIn(recipeFoodIds)),
          );
        } else {
          foodQuery.where((food) => food.id.isIn(const <int>[]));
        }
        final foods = await foodQuery.get();
        final byUuid = {for (final food in foods) food.uuid: food};
        final recipeReferences = {
          for (final recipe in recipes)
            for (final ingredient in recipe.recipe.ingredients)
              if (ingredient.sourceRecordId != null)
                ingredient.sourceRecordId!.startsWith('local:')
                    ? ingredient.sourceRecordId!.substring(6)
                    : ingredient.sourceRecordId!,
        }.difference(byUuid.keys.toSet()).toList();
        for (var offset = 0; offset < recipeReferences.length; offset += 500) {
          final references = recipeReferences.skip(offset).take(500).toList();
          final dependencies = await (database.select(
            database.foods,
          )..where((food) => food.uuid.isIn(references))).get();
          for (final food in dependencies) {
            byUuid[food.uuid] = food;
          }
        }
        final byId = {for (final food in byUuid.values) food.id: food};
        final byMeal = <int, List<MealItem>>{};
        for (final item in items) {
          (byMeal[item.mealId] ??= <MealItem>[]).add(item);
        }
        final liveMealIds = {
          for (final meal in meals)
            if (meal.deletedAt == null) meal.id,
        };
        final dayEvidence = await DiaryDayEvidenceStore(database).readForEvents(
          DiaryDayEvidenceKind.food,
          items
              .where(
                (item) =>
                    item.deletedAt == null && liveMealIds.contains(item.mealId),
              )
              .map((item) => item.uuid),
        );
        final retainedVisionFoodIds = <int>{
          for (final food in foods)
            if (food.source == VisionFoodEvidence.source &&
                food.foodEvidenceJson != null &&
                FoodBasisEvidence.read(food, ownerKey: _ownerKey).vision !=
                    null)
              food.id,
        };
        // A selected food query has at most one UUID. Retain its old eligibility
        // for custom/dependent/recipe rows even if their evidence is invalid;
        // existing validation must still reject them instead of hiding damage.
        final selectedDependency = recordType == 'food' && foods.isNotEmpty
            ? await (database.selectOnly(database.mealItems)
                    ..addColumns([database.mealItems.foodId])
                    ..where(
                      database.mealItems.mealId.isInQuery(legacyMealIds) &
                          database.mealItems.foodId.isIn(
                            foods.map((food) => food.id),
                          ),
                    )
                    ..limit(1))
                  .get()
            : const [];
        final includedFoods = <String>{
          for (final food in foods.where(
            (row) => row.isCustom || retainedVisionFoodIds.contains(row.id),
          ))
            food.uuid,
          if (recordType == 'food')
            for (final food in foods)
              if (food.isCustom ||
                  retainedVisionFoodIds.contains(food.id) ||
                  selectedDependency.isNotEmpty ||
                  recipeFoodIds.contains(food.uuid))
                food.uuid,
        };
        final localOnlyDays = customSlotIds == null
            ? await daysWithLocalOnlyMeals(
                meals.map((meal) => meal.dayKey).toSet(),
              )
            : const <String>{};
        for (final meal in meals) {
          final children = [...?byMeal[meal.id]]
            ..sort((a, b) => a.uuid.compareTo(b.uuid));
          final dependencies = <String, Food>{};
          for (final item in children) {
            final food = byId[item.foodId];
            if (food == null) throw const FormatException('Missing meal food.');
            _validateItem(item);
            _validateFood(food);
            dependencies[food.uuid] = food;
            includedFoods.add(food.uuid);
          }
          final lifecycle =
              customSlotIds != null || localOnlyDays.contains(meal.dayKey)
              ? null
              : await _captureVisionDayLifecycle(meal.dayKey);
          final eventDays = {
            for (final item in children)
              if (item.deletedAt == null &&
                  dayEvidence[item.uuid]?.dayKey == meal.dayKey)
                item.uuid: dayEvidence[item.uuid]!.encode(),
          };
          output.add(
            CloudNutritionSnapshot(
              scope: 'nutrition',
              type: 'meal',
              id: meal.uuid,
              deleted: meal.deletedAt != null,
              data: meal.deletedAt != null
                  ? {
                      ..._header,
                      'deletedAt': meal.deletedAt!.toUtc().toIso8601String(),
                      if (customSlotIds != null)
                        'meal': _wireRow(meal.toJson()),
                      if (lifecycle != null) ...{
                        'meal': _wireRow(meal.toJson()),
                        'visionDayLifecycle': lifecycle,
                      },
                    }
                  : {
                      ..._header,
                      'meal': _wireRow(meal.toJson()),
                      'visionDayLifecycle': ?lifecycle,
                      'items': [
                        for (final item in children)
                          {
                            ..._wireRow(item.toJson()),
                            'foodUuid': byId[item.foodId]!.uuid,
                          },
                      ],
                      'foods': _foodDefinitions(dependencies.values),
                      // Keep the exact v1 item rows readable by old clients.
                      if (eventDays.isNotEmpty) _eventDayKey: eventDays,
                    },
            ),
          );
        }
        if (mealDayKeys != null || customSlotIds != null) {
          await _checkOwner();
          return output;
        }
        for (final recipe in recipes) {
          final dependencies = <Food>[];
          for (final ingredient in recipe.recipe.ingredients) {
            final ref = ingredient.sourceRecordId;
            if (ref == null) continue;
            final uuid = ref.startsWith('local:') ? ref.substring(6) : ref;
            final food = byUuid[uuid];
            if (food == null && ref.startsWith('local:')) {
              throw const FormatException('Missing recipe ingredient food.');
            }
            if (food != null) {
              dependencies.add(food);
              includedFoods.add(food.uuid);
            }
          }
          output.add(
            CloudNutritionSnapshot(
              scope: 'nutrition',
              type: 'recipe',
              id: recipe.id,
              deleted: false,
              data: {
                ..._header,
                'recipe': recipe.toJson(),
                'foods': _foodDefinitions(dependencies),
              },
            ),
          );
        }
        for (final food in byUuid.values.where(
          (row) => includedFoods.contains(row.uuid),
        )) {
          _validateFood(food);
          output.add(
            CloudNutritionSnapshot(
              scope: 'nutrition',
              type: 'food',
              id: food.uuid,
              deleted: food.deletedAt != null,
              data: food.deletedAt != null
                  ? {
                      ..._header,
                      'deletedAt': food.deletedAt!.toUtc().toIso8601String(),
                    }
                  : {..._header, 'food': _wireRow(food.toJson())},
            ),
          );
        }
      }
      if (scopes.contains('nutrition') &&
          (recordType == null || recordType == 'food')) {
        // A fresh device may receive the deletion before any food definition.
        // Keep that identity durable without inventing a zero-valued catalog
        // row. Historical dependencies may supply evidence later, not revive it.
        final markers =
            await (database.select(database.preferences)..where(
                  (row) => recordType == 'food'
                      ? row.key.equals(_foodDeletionKey(recordId!))
                      : row.key.like('$_foodDeletionPrefix%'),
                ))
                .get();
        final capturedFoodIds = output
            .where((row) => row.type == 'food')
            .map((row) => row.id)
            .toSet();
        for (final marker in markers) {
          final deletion = _decodeFoodDeletion(marker.key, marker.value);
          if (!capturedFoodIds.contains(deletion.id)) output.add(deletion);
        }
      }
      if (scopes.contains('goals')) {
        final rows = await database.select(database.preferences).get();
        final values = <String, String>{
          for (final row in rows.where((row) => _goalKey(row.key)))
            row.key: row.value,
        };
        if (values.isNotEmpty) {
          output.add(
            CloudNutritionSnapshot(
              scope: 'goals',
              type: 'goals',
              id: 'nutrition-goals',
              deleted: false,
              data: {
                ..._header,
                'referenceVersion':
                    rows
                        .where((r) => r.key == referencePreference)
                        .firstOrNull
                        ?.value ??
                    referenceVersion,
                'values': values,
              },
            ),
          );
        }
      }
      await _checkOwner();
      if (recordType != null) {
        output.removeWhere(
          (record) => record.type != recordType || record.id != recordId,
        );
      }
      output.sort((a, b) => a.key.compareTo(b.key));
      return List.unmodifiable(output);
    });
  }

  /// Mixed-day totals cannot describe a synced subset as the entire day.
  Future<Set<String>> daysWithLocalOnlyMeals(Set<String> days) async {
    if (days.isEmpty) return const {};
    await _checkOwner();
    final meal = database.meals;
    final item = database.mealItems;
    // Retained item tombstones can still contribute to a previous frozen
    // snapshot kept after reopening. Do not publish that day retrospectively.
    final recorded = database.selectOnly(item)
      ..addColumns([item.id])
      ..where(item.mealId.equalsExp(meal.id));
    final found = <String>{};
    final keys = days.toList();
    for (var offset = 0; offset < keys.length; offset += 200) {
      final query = database.selectOnly(meal, distinct: true)
        ..addColumns([meal.dayKey])
        ..where(
          meal.dayKey.isIn(keys.skip(offset).take(200)) &
              meal.type.isNotIn(_sharedNutritionMealTypes) &
              existsQuery(recorded),
        );
      for (final row in await query.get()) {
        found.add(row.read(meal.dayKey)!);
      }
    }
    await _checkOwner();
    return found;
  }

  /// A still-present local-only row is not a deletion to stage on the wire.
  Future<Set<String>> localOnlyMealUuids() async {
    await _checkOwner();
    final meal = database.meals;
    final query = database.selectOnly(meal)
      ..addColumns([meal.uuid])
      ..where(meal.type.isNotIn(_sharedNutritionMealTypes));
    final rows = await query.get();
    await _checkOwner();
    return {for (final row in rows) row.read(meal.uuid)!};
  }

  Future<void> apply(CloudNutritionSnapshot snapshot) async {
    await _checkOwner();
    validateIncomingSnapshot(snapshot);
    await database.transaction(() async {
      await _checkOwner();
      switch ((snapshot.scope, snapshot.type)) {
        case ('nutrition', 'food'):
          await _applyFood(snapshot);
        case ('nutrition', 'meal'):
          await _applyMeal(snapshot);
        case ('nutrition', 'recipe'):
          await _applyRecipe(snapshot);
        case ('goals', 'goals'):
          await _applyGoals(snapshot);
        default:
          throw const FormatException('Unsupported cloud nutrition type.');
      }
      await _checkOwner();
    });
  }

  /// Validate authenticated wire structure before journal equality shortcuts.
  /// This performs no local reads/writes and grants no conflict authority.
  void validateIncomingSnapshot(CloudNutritionSnapshot snapshot) {
    _validateSnapshot(snapshot);
    _snapshotEventDays(snapshot);
    if (snapshot.scope == 'nutrition' &&
        snapshot.type == 'meal' &&
        snapshot.deleted &&
        snapshot.data.containsKey('visionDayLifecycle')) {
      _decodeDeletedVisionMeal(snapshot);
    }
  }

  void _validateSnapshot(CloudNutritionSnapshot snapshot) {
    if (snapshot.id.isEmpty ||
        snapshot.id.length > 512 ||
        snapshot.data['schema'] != schema ||
        snapshot.data['ownerId'] != ownerId ||
        (snapshot.scope == 'goals' && snapshot.id != 'nutrition-goals')) {
      throw const FormatException(
        'Invalid cloud nutrition identity or version.',
      );
    }
    if (utf8.encode(jsonEncode(snapshot.toJson())).length > 4 * 1024 * 1024) {
      throw const FormatException('Cloud nutrition record is too large.');
    }
  }

  List<Map<String, Object?>> _foodDefinitions(Iterable<Food> source) {
    final foods = {for (final food in source) food.uuid: food}.values.toList()
      ..sort((a, b) => a.uuid.compareTo(b.uuid));
    return [for (final food in foods) _wireRow(food.toJson())];
  }
}

Map<String, Object?> _objectMap(Object? raw) {
  if (raw is! Map || raw.keys.any((key) => key is! String)) {
    throw const FormatException('Expected cloud nutrition object.');
  }
  return Map<String, Object?>.from(raw);
}

String _text(Object? value, {int max = 4096}) {
  if (value is! String || value.isEmpty || value.length > max) {
    throw const FormatException('Invalid cloud nutrition text.');
  }
  return value;
}

List<Object?> _list(Object? value) {
  if (value is! List || value.length > 10000) {
    throw const FormatException('Invalid cloud nutrition list.');
  }
  return value.cast<Object?>();
}
