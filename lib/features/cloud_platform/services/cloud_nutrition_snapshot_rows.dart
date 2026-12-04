part of 'cloud_nutrition_snapshot_codec.dart';

const _eventDayKey = 'itemDiaryDayEvidenceV1';

bool _supportsRestoredMealType(String type) =>
    _sharedNutritionMealTypes.contains(type);

Map<String, DiaryDayEvidence> _snapshotEventDays(
  CloudNutritionSnapshot snapshot,
) {
  if (!snapshot.data.containsKey(_eventDayKey)) return const {};
  if (snapshot.type != 'meal' ||
      snapshot.scope != 'nutrition' ||
      snapshot.deleted) {
    throw const FormatException('Unexpected meal item day evidence.');
  }
  final raw = _objectMap(snapshot.data[_eventDayKey]);
  final dayKey = _objectMap(snapshot.data['meal'])['dayKey'];
  final activeItems = <String>{};
  for (final item in _list(snapshot.data['items'])) {
    final row = _objectMap(item);
    if (row['uuid'] case final String uuid when row['deletedAt'] == null) {
      activeItems.add(uuid);
    }
  }
  final result = <String, DiaryDayEvidence>{};
  for (final entry in raw.entries) {
    final evidence = DiaryDayEvidence.decode(_text(entry.value, max: 1024));
    if (!activeItems.contains(entry.key) || dayKey != evidence.dayKey) {
      throw const FormatException(
        'Meal item day evidence does not match its record.',
      );
    }
    result[entry.key] = evidence;
  }
  return result;
}

Map<String, Object?> _wireRow(Map<String, dynamic> source) {
  final result = Map<String, Object?>.of(source)
    ..remove('id')
    ..remove('mealId')
    ..remove('foodId')
    // Printed label qualifiers have their own local schema. The existing
    // encrypted nutrition row format has an exact allowlist on older clients.
    ..remove('printedLabelNutritionJson')
    ..remove('syncStatus');
  for (final key in ['date', 'createdAt', 'updatedAt', 'deletedAt']) {
    final value = result[key];
    if (value is int) {
      result[key] = DateTime.fromMillisecondsSinceEpoch(
        value,
        isUtc: true,
      ).toIso8601String();
    }
  }
  return result;
}

String? _retainLocalPrintedLabel(
  String? stored,
  Map<String, dynamic> previous,
  Map<String, dynamic> incoming,
) =>
    stored != null &&
        jsonEncode(_wireRow(previous)) == jsonEncode(_wireRow(incoming))
    ? stored
    : null;

DateTime _date(Object? value) {
  if (value is! String || !value.endsWith('Z')) {
    throw const FormatException('Cloud nutrition dates require UTC.');
  }
  final date = DateTime.tryParse(value);
  if (date == null) {
    throw const FormatException('Invalid cloud nutrition date.');
  }
  return date.toUtc();
}

Map<String, dynamic> _localRow(Object? source, Set<String> keys) {
  final value = _objectMap(source);
  if (value.keys.toSet().difference(keys).isNotEmpty ||
      !value.keys.toSet().containsAll(keys)) {
    throw const FormatException('Unsupported cloud nutrition row fields.');
  }
  final result = <String, dynamic>{...value, 'id': 0, 'syncStatus': 'synced'};
  for (final key in ['date', 'createdAt', 'updatedAt', 'deletedAt']) {
    if (value.containsKey(key) && value[key] != null) {
      result[key] = _date(value[key]).millisecondsSinceEpoch;
    }
  }
  return result;
}

const _commonRowKeys = {
  'uuid',
  'createdAt',
  'updatedAt',
  'deletedAt',
  'revision',
};
const _foodRowKeys = {
  ..._commonRowKeys,
  'name',
  'arabicName',
  'category',
  'keywords',
  'barcode',
  'servingSize',
  'servingUnit',
  'calories',
  'protein',
  'carbs',
  'fats',
  'fiber',
  'sugar',
  'potassium',
  'sodium',
  'calcium',
  'iron',
  'magnesium',
  'phosphorus',
  'vitaminC',
  'nutrientEvidenceMask',
  'verified',
  'isCustom',
  'source',
  'foodEvidenceJson',
};
const _mealRowKeys = {..._commonRowKeys, 'date', 'dayKey', 'name', 'type'};
const _itemRowKeys = {
  ..._commonRowKeys,
  'foodUuid',
  'quantity',
  'position',
  'calories',
  'protein',
  'carbs',
  'fats',
  'fiber',
  'sodium',
  'potassium',
  'calcium',
  'magnesium',
  'phosphorus',
  'sugar',
  'nutrientEvidenceMask',
  'foodSourceSnapshot',
  'foodEvidenceJson',
  'foodVerifiedSnapshot',
  'servingSizeSnapshot',
  'servingUnitSnapshot',
};

void _numbers(Iterable<double> values) {
  if (values.any((value) => !value.isFinite || value < 0 || value > 1e12)) {
    throw const FormatException('Invalid cloud nutrient projection.');
  }
}

extension _CloudNutritionRows on CloudNutritionSnapshotCodec {
  String? _retainLocalMealPrintedLabel(MealItem? prior, MealItem incoming) {
    if (prior == null || prior.foodId != incoming.foodId) return null;
    final stored = prior.printedLabelNutritionJson;
    if (stored == null) return null;
    if (_retainLocalPrintedLabel(stored, prior.toJson(), incoming.toJson()) !=
        null) {
      return stored;
    }
    // The legacy wire cannot send or clear a printed label. A quantity or
    // position edit may keep an already-confirmed basis only for the same
    // active item and immutable food evidence.
    final label = StoredPrintedLabelNutrition.readMeal(prior);
    if (prior.deletedAt != null ||
        incoming.deletedAt != null ||
        label == null ||
        !StoredPrintedLabelNutrition.matchesBasis(
          label,
          incoming.servingSizeSnapshot,
          incoming.servingUnitSnapshot,
        )) {
      return null;
    }
    final before = MealFoodEvidence.read(prior, ownerKey: _ownerKey);
    final after = MealFoodEvidence.read(incoming, ownerKey: _ownerKey);
    if (!before.isValid || !after.isValid) return null;
    final beforePortion = before.portion;
    final afterPortion = after.portion;
    if (beforePortion != null &&
        afterPortion != null &&
        beforePortion.quantity.evidence.kind !=
            CoachFoodQuantityKind.estimated &&
        afterPortion.quantity.evidence.kind !=
            CoachFoodQuantityKind.estimated &&
        jsonEncode(beforePortion.food.toJson()) ==
            jsonEncode(afterPortion.food.toJson())) {
      return stored;
    }
    final beforeUnit = before.unit;
    final afterUnit = after.unit;
    return beforeUnit != null &&
            afterUnit != null &&
            beforeUnit.identity == afterUnit.identity &&
            beforeUnit.name == afterUnit.name &&
            beforeUnit.source == afterUnit.source &&
            beforeUnit.ownerKey == afterUnit.ownerKey &&
            beforeUnit.unit == afterUnit.unit &&
            beforeUnit.basisQuantity == afterUnit.basisQuantity &&
            jsonEncode(beforeUnit.nutrients.toJson()) ==
                jsonEncode(afterUnit.nutrients.toJson())
        ? stored
        : null;
  }

  void _validateFood(Food food) {
    _text(food.uuid, max: 512);
    _text(food.name, max: 500);
    _text(food.source);
    _text(food.servingUnit, max: 100);
    _numbers([
      food.servingSize,
      food.calories,
      food.protein,
      food.carbs,
      food.fats,
      food.fiber,
      food.sugar,
      food.sodium,
      food.potassium,
      food.calcium,
      food.magnesium,
      food.phosphorus,
      food.iron,
      food.vitaminC,
    ]);
    if (food.servingSize <= 0 ||
        food.revision < 1 ||
        food.nutrientEvidenceMask < 0 ||
        !FoodBasisEvidence.read(food, ownerKey: _ownerKey).isValid) {
      throw const FormatException('Invalid cloud food evidence.');
    }
  }

  void _validateItem(MealItem item) {
    _text(item.uuid, max: 512);
    _text(item.foodSourceSnapshot);
    _text(item.servingUnitSnapshot, max: 100);
    _numbers([
      item.quantity,
      item.servingSizeSnapshot,
      item.calories,
      item.protein,
      item.carbs,
      item.fats,
      item.fiber,
      item.sugar,
      item.sodium,
      item.potassium,
      item.calcium,
      item.magnesium,
      item.phosphorus,
    ]);
    if (item.quantity <= 0 ||
        item.servingSizeSnapshot <= 0 ||
        item.revision < 1 ||
        item.position < 0 ||
        item.nutrientEvidenceMask < 0 ||
        !MealFoodEvidence.read(item, ownerKey: _ownerKey).isValid) {
      throw const FormatException('Invalid cloud meal evidence.');
    }
  }

  Food _decodeFood(Object? raw) {
    final food = Food.fromJson(_localRow(raw, _foodRowKeys));
    _validateFood(food);
    return food;
  }

  Future<Food?> _findFood(String uuid) => (database.select(
    database.foods,
  )..where((row) => row.uuid.equals(uuid))).getSingleOrNull();

  String _foodDeletionKey(String uuid) =>
      '${CloudNutritionSnapshotCodec._foodDeletionPrefix}${Uri.encodeComponent(uuid)}';

  CloudNutritionSnapshot _decodeFoodDeletion(String key, String raw) {
    final deletion = CloudNutritionSnapshot.fromJson(
      _objectMap(jsonDecode(raw)),
    );
    _validateSnapshot(deletion);
    if (deletion.scope != 'nutrition' ||
        deletion.type != 'food' ||
        !deletion.deleted ||
        key != _foodDeletionKey(deletion.id)) {
      throw const FormatException('Invalid local cloud food deletion.');
    }
    _foodDeletionTime(deletion);
    return deletion;
  }

  Future<CloudNutritionSnapshot?> _savedFoodDeletion(String uuid) async {
    final key = _foodDeletionKey(uuid);
    final raw = await PreferencesRepository(database).get(key);
    return raw == null ? null : _decodeFoodDeletion(key, raw);
  }

  Future<int> _putFood(Food food, {required bool dependency}) async {
    final existing = await _findFood(food.uuid);
    final deletion = await _savedFoodDeletion(food.uuid);
    if (!dependency && (deletion != null || existing?.deletedAt != null)) {
      throw const FormatException('Deleted cloud food cannot be resurrected.');
    }
    if (deletion != null) {
      food = food.copyWith(deletedAt: Value(_foodDeletionTime(deletion)));
    }
    // An old diary/recipe contains evidence for its own history; it does not
    // authorize replacing a newer editable catalog entry on this device.
    if (dependency && existing != null) {
      _validateFood(existing);
      if (deletion != null && existing.deletedAt == null) {
        await (database.update(
          database.foods,
        )..where((row) => row.id.equals(existing.id))).write(
          FoodsCompanion(
            deletedAt: Value(_foodDeletionTime(deletion)),
            syncStatus: const Value('synced'),
          ),
        );
      }
      return existing.id;
    }
    final value = food
        .toCompanion(false)
        .copyWith(
          id: existing == null ? const Value.absent() : Value(existing.id),
          syncStatus: const Value('synced'),
          printedLabelNutritionJson: Value(
            existing?.printedLabelNutritionJson == null
                ? null
                : _retainLocalPrintedLabel(
                    existing!.printedLabelNutritionJson,
                    existing.toJson(),
                    food.toJson(),
                  ),
          ),
        );
    if (existing == null) return database.into(database.foods).insert(value);
    await (database.update(
      database.foods,
    )..where((row) => row.id.equals(existing.id))).write(value);
    return existing.id;
  }

  Future<Map<String, int>> _putDependencies(Object? raw) async {
    final mapping = <String, int>{};
    for (final definition in _list(raw)) {
      final food = _decodeFood(definition);
      if (mapping.containsKey(food.uuid)) {
        throw const FormatException('Duplicate cloud food identity.');
      }
      mapping[food.uuid] = await _putFood(food, dependency: true);
      await _checkOwner();
    }
    return mapping;
  }

  DateTime _deletionTime(CloudNutritionSnapshot snapshot) =>
      snapshot.data['deletedAt'] == null
      ? DateTime.now().toUtc()
      : _date(snapshot.data['deletedAt']);

  // V2 food deletion is produced from a real soft-deleted catalog row.
  // An absent date is corrupt metadata, not permission to invent a new time
  // on every capture/restart. Legacy meal/recipe tombstone handling stays below.
  DateTime _foodDeletionTime(CloudNutritionSnapshot snapshot) =>
      _date(snapshot.data['deletedAt']);

  Future<void> _applyFood(CloudNutritionSnapshot snapshot) async {
    if (snapshot.deleted) {
      // Validate even a late duplicate before touching a previously valid
      // marker. The marker and row update share apply()'s SQLite transaction.
      _foodDeletionTime(snapshot);
      final prior = await _savedFoodDeletion(snapshot.id);
      if (prior == null) {
        await PreferencesRepository(
          database,
        ).set(_foodDeletionKey(snapshot.id), jsonEncode(snapshot.toJson()));
      }
      final deletion = prior ?? snapshot;
      final existing = await _findFood(snapshot.id);
      if (existing == null) return;
      await (database.update(
        database.foods,
      )..where((row) => row.id.equals(existing.id))).write(
        FoodsCompanion(
          deletedAt: Value(_foodDeletionTime(deletion)),
          syncStatus: const Value('synced'),
        ),
      );
      return;
    }
    final food = _decodeFood(snapshot.data['food']);
    if (food.uuid != snapshot.id || food.deletedAt != null) {
      throw const FormatException('Cloud food identity mismatch.');
    }
    await _putFood(food, dependency: false);
  }

  Meal _decodeDeletedVisionMeal(CloudNutritionSnapshot snapshot) {
    const keys = {
      'schema',
      'ownerId',
      'deletedAt',
      'meal',
      'visionDayLifecycle',
    };
    if (snapshot.data.length != keys.length ||
        !snapshot.data.keys.toSet().containsAll(keys)) {
      throw const FormatException('Unsupported deleted photo meal fields.');
    }
    final lineageMeal = Meal.fromJson(
      _localRow(snapshot.data['meal'], _mealRowKeys),
    );
    if (snapshot.data['visionDayLifecycle'] is! Map ||
        snapshot.data['deletedAt'] is! String ||
        lineageMeal.uuid != snapshot.id ||
        lineageMeal.deletedAt == null ||
        lineageMeal.deletedAt!.toUtc() != _deletionTime(snapshot).toUtc() ||
        lineageMeal.revision < 1 ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(lineageMeal.dayKey) ||
        !_supportsRestoredMealType(lineageMeal.type)) {
      throw const FormatException('Invalid deleted photo meal binding.');
    }
    _text(lineageMeal.name, max: 500);
    _decodeVisionDayLifecycle(snapshot.data['visionDayLifecycle'], lineageMeal);
    return lineageMeal;
  }

  Future<void> _applyMeal(
    CloudNutritionSnapshot snapshot, {
    Set<String>? customSlotIds,
  }) async {
    bool supportsType(String type) =>
        customSlotIds?.contains(type) ?? _supportsRestoredMealType(type);

    final existing = await (database.select(
      database.meals,
    )..where((row) => row.uuid.equals(snapshot.id))).getSingleOrNull();
    if (existing != null && !supportsType(existing.type)) {
      throw const FormatException(
        'Cloud meal cannot replace a local-only meal.',
      );
    }
    if (snapshot.deleted) {
      Meal? lineageMeal;
      if (snapshot.data.containsKey('visionDayLifecycle')) {
        // Only typed Vision tombstones carry their real historical meal row.
        // Keep it deleted on first restore so recapture retains the parent
        // identity/lifecycle without a marker table or resurrected live meal.
        lineageMeal = _decodeDeletedVisionMeal(snapshot);
        if (existing != null && existing.dayKey != lineageMeal.dayKey) {
          throw const FormatException('Conflicting deleted photo meal day.');
        }
        if (existing == null) {
          await database
              .into(database.meals)
              .insert(
                lineageMeal
                    .toCompanion(false)
                    .copyWith(
                      id: const Value.absent(),
                      syncStatus: const Value('synced'),
                    ),
              );
        }
      }
      if (customSlotIds != null && existing == null) {
        final deletedMeal = Meal.fromJson(
          _localRow(snapshot.data['meal'], _mealRowKeys),
        );
        await database
            .into(database.meals)
            .insert(
              deletedMeal.toCompanion(false).copyWith(id: const Value.absent()),
            );
      }
      if (existing != null) {
        final deletedAt = Value(_deletionTime(snapshot));
        final customTombstone = customSlotIds == null
            ? null
            : Meal.fromJson(_localRow(snapshot.data['meal'], _mealRowKeys));
        if (customTombstone != null &&
            (existing.type != customTombstone.type ||
                existing.dayKey != customTombstone.dayKey)) {
          throw const FormatException('Conflicting custom diary tombstone.');
        }
        await (database.update(
          database.meals,
        )..where((row) => row.id.equals(existing.id))).write(
          customTombstone == null
              ? MealsCompanion(
                  deletedAt: deletedAt,
                  syncStatus: const Value('synced'),
                )
              : customTombstone
                    .toCompanion(false)
                    .copyWith(id: Value(existing.id)),
        );
        await (database.update(
          database.mealItems,
        )..where((row) => row.mealId.equals(existing.id))).write(
          MealItemsCompanion(
            deletedAt: deletedAt,
            syncStatus: const Value('synced'),
          ),
        );
      }
      if (lineageMeal != null) {
        await _applyVisionDayLifecycle(
          snapshot.data['visionDayLifecycle'],
          lineageMeal,
        );
      }
      await _retireHistoricalFirstFood();
      return;
    }
    final meal = Meal.fromJson(_localRow(snapshot.data['meal'], _mealRowKeys));
    if (meal.uuid != snapshot.id ||
        meal.deletedAt != null ||
        meal.revision < 1 ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(meal.dayKey) ||
        !supportsType(meal.type)) {
      throw const FormatException('Invalid cloud meal identity or civil day.');
    }
    _text(meal.name, max: 500);
    final foodIds = await _putDependencies(snapshot.data['foods']);
    final companion = meal
        .toCompanion(false)
        .copyWith(
          id: existing == null ? const Value.absent() : Value(existing.id),
          syncStatus: const Value('synced'),
        );
    final int mealId;
    if (existing == null) {
      mealId = await database.into(database.meals).insert(companion);
    } else {
      mealId = existing.id;
      await (database.update(
        database.meals,
      )..where((row) => row.id.equals(mealId))).write(companion);
    }
    final incomingDays = _snapshotEventDays(snapshot);
    final dayStore = DiaryDayEvidenceStore(database);
    final seen = <String>{};
    for (final raw in _list(snapshot.data['items'])) {
      final data = _localRow(raw, _itemRowKeys);
      final foodId = foodIds[data.remove('foodUuid')];
      if (foodId == null) {
        throw const FormatException('Missing cloud meal dependency.');
      }
      final item = MealItem.fromJson({
        ...data,
        'mealId': mealId,
        'foodId': foodId,
      });
      _validateItem(item);
      if (!seen.add(item.uuid)) {
        throw const FormatException('Duplicate cloud meal item.');
      }
      final prior = await (database.select(
        database.mealItems,
      )..where((row) => row.uuid.equals(item.uuid))).getSingleOrNull();
      if (prior != null && prior.mealId != mealId) {
        throw const FormatException('Cloud item belongs to a different meal.');
      }
      final incomingDay = incomingDays[item.uuid];
      final previousDay = await dayStore.read(
        DiaryDayEvidenceKind.food,
        item.uuid,
      );
      if (incomingDay != null) {
        if (previousDay != null &&
            previousDay.dayKey == meal.dayKey &&
            previousDay.encode() != incomingDay.encode()) {
          throw const FormatException('Conflicting meal item day evidence.');
        }
        if (previousDay == null || previousDay.dayKey != meal.dayKey) {
          await dayStore.insertInCurrentTransaction(
            kind: DiaryDayEvidenceKind.food,
            eventUuid: item.uuid,
            storedDayKey: meal.dayKey,
            evidence: incomingDay,
          );
        }
      } else if (previousDay != null && previousDay.dayKey != meal.dayKey) {
        // Older peers remain able to edit historical dates. Their payload
        // cannot give a receipt for the new day or replace an unchanged one.
        await dayStore.removeInCurrentTransaction(
          kind: DiaryDayEvidenceKind.food,
          eventUuids: [item.uuid],
        );
      }
      final itemValue = item
          .toCompanion(false)
          .copyWith(
            id: prior == null ? const Value.absent() : Value(prior.id),
            syncStatus: const Value('synced'),
            printedLabelNutritionJson: Value(
              _retainLocalMealPrintedLabel(prior, item),
            ),
          );
      if (prior == null) {
        await database.into(database.mealItems).insert(itemValue);
      } else {
        await (database.update(
          database.mealItems,
        )..where((row) => row.id.equals(prior.id))).write(itemValue);
      }
      await _checkOwner();
    }
    final children = await (database.select(
      database.mealItems,
    )..where((row) => row.mealId.equals(mealId))).get();
    if (children.any((item) => !seen.contains(item.uuid))) {
      throw const FormatException(
        'Meal aggregate omitted an existing item tombstone.',
      );
    }
    if (seen.isNotEmpty) await _retireHistoricalFirstFood();
    if (snapshot.data.containsKey('visionDayLifecycle')) {
      await _applyVisionDayLifecycle(snapshot.data['visionDayLifecycle'], meal);
    } else {
      await _applyClosedVisionDay(snapshot.data['closedVisionDay'], meal);
    }
  }

  Future<void> _retireHistoricalFirstFood() async {
    final preferences = PreferencesRepository(database);
    if (await preferences.get(firstMealCelebrationPreferenceKey) == null) {
      await preferences.set(firstMealCelebrationPreferenceKey, 'done');
    }
  }
}
