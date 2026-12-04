part of 'meal_repository.dart';

extension MealRepositoryQueries on MealRepository {
  Future<List<MealItem>> getMealItems(int mealId) =>
      (_database.select(_database.mealItems)
            ..where(
              (item) => item.mealId.equals(mealId) & item.deletedAt.isNull(),
            )
            ..orderBy([
              (item) => OrderingTerm.asc(item.position),
              (item) => OrderingTerm.asc(item.id),
            ]))
          .get();

  /// Frequent pairings from this account's committed meals before the diary day.
  /// A repeated line in one meal counts once, and a one-off is not a pairing.
  Future<List<Food>> frequentFoodsPairedWith({
    required int foodId,
    required DateTime beforeDay,
  }) async {
    final firstDay = dayKeyFor(
      DateTime(beforeDay.year, beforeDay.month, beforeDay.day - 90),
    );
    final candidates = await _database
        .customSelect(
          '''
WITH source_meals AS (
  SELECT m.id, m.day_key
  FROM meals m
  WHERE m.day_key >= ? AND m.day_key < ? AND m.deleted_at IS NULL
    AND EXISTS (
      SELECT 1 FROM meal_items source
      WHERE source.meal_id = m.id AND source.food_id = ?
        AND source.deleted_at IS NULL AND source.quantity > 0
    )
  ORDER BY m.day_key DESC, m.id DESC
  LIMIT 256
)
SELECT item.food_id AS candidate_id
FROM source_meals m
JOIN meal_items item ON item.meal_id = m.id
JOIN foods f ON f.id = item.food_id
WHERE item.deleted_at IS NULL AND item.quantity > 0 AND f.deleted_at IS NULL
  AND item.food_id != ? AND f.serving_size > 0 AND f.serving_size <= 100000
GROUP BY item.food_id
HAVING COUNT(DISTINCT m.id) >= 2
ORDER BY COUNT(DISTINCT m.id) DESC, MAX(m.day_key) DESC, item.food_id ASC
LIMIT 6
''',
          variables: [
            Variable.withString(firstDay),
            Variable.withString(dayKeyFor(beforeDay)),
            Variable.withInt(foodId),
            Variable.withInt(foodId),
          ],
          readsFrom: {_database.meals, _database.mealItems, _database.foods},
        )
        .get();
    final ids = [
      for (final candidate in candidates) candidate.read<int>('candidate_id'),
    ];
    if (ids.isEmpty) return const [];
    final foods = await (_database.select(
      _database.foods,
    )..where((f) => f.id.isIn(ids) & f.deletedAt.isNull())).get();
    final byId = {for (final food in foods) food.id: food};
    return List.unmodifiable([for (final id in ids) ?byId[id]]);
  }

  Stream<List<MealWithItems>> watchMealsForDate(DateTime date) {
    final key = dayKeyFor(date);
    final invalidations = _database.customSelect(
      'SELECT 1 AS marker',
      readsFrom: {_database.meals, _database.mealItems},
    );

    return invalidations.watch().asyncMap((_) async {
      final meals = await (_database.select(
        _database.meals,
      )..where((tbl) => tbl.dayKey.equals(key) & tbl.deletedAt.isNull())).get();
      final rows = <MealWithItems>[];
      for (final meal in meals) {
        final items = await getMealItems(meal.id);
        rows.add(
          MealWithItems(
            meal: meal,
            ownerKey: _coachOwnerKey,
            items: items,
            foodsById: await _foodsForItems(items),
          ),
        );
      }
      return rows;
    });
  }

  /// Inclusive bounds compare the persisted civil diary day, not event times.
  Stream<List<MealWithItems>> watchMealsForDayRange(
    DateTime first,
    DateTime last,
  ) {
    final start = dayKeyFor(first);
    final end = dayKeyFor(last);
    final meal = _database.meals;
    final item = _database.mealItems;
    final recordedItems = _database.selectOnly(item)
      ..addColumns([item.id])
      ..where(item.mealId.equalsExp(meal.id) & item.deletedAt.isNull());
    final meals = _database.select(meal)
      ..where(
        (row) =>
            row.dayKey.isBetweenValues(start, end) &
            row.deletedAt.isNull() &
            existsQuery(recordedItems),
      )
      ..orderBy([
        (row) => OrderingTerm.asc(row.dayKey),
        (row) => OrderingTerm.asc(row.id),
      ]);
    final invalidations = _database.customSelect(
      'SELECT 1 AS marker',
      readsFrom: {meal, item},
    );
    return invalidations.watch().asyncMap(
      (_) async => _loadMealsWithItems(await meals.get()),
    );
  }

  /// Watches only slots with a committed, non-deleted food item. An empty
  /// meal row can exist while a capture is in progress.
  Stream<Set<({String dayKey, String mealSlotId})>> watchRecordedMealSlots(
    Set<String> dayKeys,
  ) {
    if (dayKeys.isEmpty) return Stream.value(const {});
    final meal = _database.meals;
    final item = _database.mealItems;
    final recordedItems = _database.selectOnly(item)
      ..addColumns([item.id])
      ..where(item.mealId.equalsExp(meal.id) & item.deletedAt.isNull());
    final slots = _database.selectOnly(meal, distinct: true)
      ..addColumns([meal.dayKey, meal.type])
      ..where(
        meal.dayKey.isIn(dayKeys) &
            meal.deletedAt.isNull() &
            existsQuery(recordedItems),
      );
    return slots.watch().map(
      (rows) => {
        for (final row in rows)
          (dayKey: row.read(meal.dayKey)!, mealSlotId: row.read(meal.type)!),
      },
    );
  }

  /// Newest nonempty standard meal per type in the 60 preceding calendar days.
  ///
  /// The selected day itself is excluded, including when viewing an older
  /// diary day. Only the winning meals' items and foods are hydrated.
  Stream<List<MealWithItems>> watchRecentMealsBefore(DateTime destination) {
    const lookbackDays = 60;
    final start = dayKeyFor(
      DateTime(
        destination.year,
        destination.month,
        destination.day - lookbackDays,
      ),
    );
    final end = dayKeyFor(destination);
    final meal = _database.meals;
    final item = _database.mealItems;
    final matchingItems = _database.selectOnly(item)
      ..addColumns([item.id])
      ..where(item.mealId.equalsExp(meal.id) & item.deletedAt.isNull());
    final candidates = _database.select(meal)
      ..where(
        (row) =>
            row.dayKey.isBiggerOrEqualValue(start) &
            row.dayKey.isSmallerThanValue(end) &
            row.type.isIn(const ['breakfast', 'lunch', 'dinner', 'snack']) &
            row.deletedAt.isNull() &
            existsQuery(matchingItems),
      )
      ..orderBy([
        (row) => OrderingTerm.desc(row.dayKey),
        (row) => OrderingTerm.desc(row.date),
        (row) => OrderingTerm.desc(row.id),
      ]);
    return candidates.watch().asyncMap((meals) {
      final seen = <String>{};
      return _loadMealsWithItems([
        for (final meal in meals)
          if (seen.add(meal.type)) meal,
      ]);
    });
  }

  Stream<List<MealWithItems>> watchAll() {
    final invalidations = _database.customSelect(
      'SELECT 1 AS marker',
      readsFrom: {_database.meals, _database.mealItems},
    );
    return invalidations.watch().asyncMap((_) async {
      final meals =
          await (_database.select(_database.meals)
                ..where((row) => row.deletedAt.isNull())
                ..orderBy([(row) => OrderingTerm.asc(row.date)]))
              .get();
      return _loadMealsWithItems(meals);
    });
  }

  Future<List<MealWithItems>> _loadMealsWithItems(List<Meal> meals) async {
    if (meals.isEmpty) return const <MealWithItems>[];

    // Hydrate the supplied meals in one item read and one food read.
    final mealIds = meals.map((meal) => meal.id).toList(growable: false);
    final items =
        await (_database.select(_database.mealItems)
              ..where(
                (row) => row.mealId.isIn(mealIds) & row.deletedAt.isNull(),
              )
              ..orderBy([
                (item) => OrderingTerm.asc(item.mealId),
                (item) => OrderingTerm.asc(item.position),
                (item) => OrderingTerm.asc(item.id),
              ]))
            .get();
    final foodsById = await _foodsForItems(items);
    final itemsByMeal = <int, List<MealItem>>{};
    for (final item in items) {
      itemsByMeal.putIfAbsent(item.mealId, () => <MealItem>[]).add(item);
    }
    return [
      for (final meal in meals)
        MealWithItems(
          meal: meal,
          ownerKey: _coachOwnerKey,
          items: itemsByMeal[meal.id] ?? const <MealItem>[],
          foodsById: {
            for (final item in itemsByMeal[meal.id] ?? const <MealItem>[])
              if (foodsById.containsKey(item.foodId))
                item.foodId: foodsById[item.foodId]!,
          },
        ),
    ];
  }

  Future<List<UsualMealCandidate>> usualMeals({
    required String type,
    DateTime? before,
    int lookbackDays = 60,
  }) async {
    final cutoff = (before ?? DateTime.now()).subtract(
      Duration(days: lookbackDays),
    );
    final meals =
        await (_database.select(_database.meals)
              ..where(
                (row) =>
                    row.type.equals(type) &
                    row.date.isBiggerOrEqualValue(cutoff) &
                    row.deletedAt.isNull(),
              )
              ..orderBy([(row) => OrderingTerm.desc(row.date)]))
            .get();
    final grouped = <String, List<MealWithItems>>{};
    for (final meal in meals) {
      final items =
          await (_database.select(_database.mealItems)
                ..where(
                  (row) => row.mealId.equals(meal.id) & row.deletedAt.isNull(),
                )
                ..orderBy([(row) => OrderingTerm.asc(row.foodId)]))
              .get();
      if (items.isEmpty) continue;
      final signature = items
          .map((item) => '${item.foodId}:${item.quantity.toStringAsFixed(1)}')
          .join('|');
      grouped
          .putIfAbsent(signature, () => [])
          .add(
            MealWithItems(
              meal: meal,
              ownerKey: _coachOwnerKey,
              items: items,
              foodsById: await _foodsForItems(items),
            ),
          );
    }
    final candidates =
        grouped.values
            .where((matches) => matches.length >= 2)
            .map(
              (matches) => UsualMealCandidate(
                source: matches.first,
                occurrences: matches.length,
              ),
            )
            .toList()
          ..sort((a, b) {
            final frequency = b.occurrences.compareTo(a.occurrences);
            return frequency != 0
                ? frequency
                : b.source.meal.date.compareTo(a.source.meal.date);
          });
    return candidates.take(3).toList(growable: false);
  }

  Future<int> createMealFromDraft({
    required MealBuilderDraft draft,
    required DateTime date,
    bool appendToExisting = false,
  }) async {
    final canonical = _mealBuilderEngine.canonicalize(draft);
    return _database.transaction(() async {
      final firstFood = await _firstFoodMilestoneBeforeInsert();
      final mealId = await createMeal(
        date: date,
        name: canonical.name,
        type: canonical.mealType,
      );
      final existingItems =
          await (_database.select(_database.mealItems)..where(
                (item) => item.mealId.equals(mealId) & item.deletedAt.isNull(),
              ))
              .get();
      if (existingItems.isNotEmpty && !appendToExisting) {
        throw StateError(
          'Cannot build a meal over an existing meal that already has items',
        );
      }

      final offset = existingItems.fold<int>(
        0,
        (value, item) => item.position > value ? item.position : value,
      );
      if (existingItems.isEmpty) {
        await (_database.update(_database.meals)
              ..where((row) => row.id.equals(mealId)))
            .write(MealsCompanion(name: Value(canonical.name)));
      }
      for (final item in canonical.items) {
        final food = await _activeFood(item.foodId);
        final values = _mealFoodPortionValues(
          food,
          item.quantityGrams,
          quantityInGrams: true,
        );
        final itemId = await _database
            .into(_database.mealItems)
            .insert(
              values.copyWith(
                mealId: Value(mealId),
                foodId: Value(item.foodId),
                position: Value(offset + item.position),
              ),
            );
        await _verifyAddedFoodEvidence(itemId);
      }
      await _firstFoodMilestoneAfterInsert(firstFood);
      return mealId;
    });
  }

  MealTemplate createTemplateFromHistoricalMeal({
    required MealWithItems meal,
    required String templateId,
    required String templateName,
    DateTime? createdAt,
  }) {
    if (meal.ownerKey != null && meal.ownerKey != _coachOwnerKey) {
      throw const CoachMealConflict(CoachMealConflictReason.ownerChanged);
    }
    for (final item in meal.items) {
      if (!MealFoodEvidence.read(item, ownerKey: _coachOwnerKey).isValid) {
        throw const CoachMealConflict(CoachMealConflictReason.invalidEvidence);
      }
    }
    final source = _mealTemplateEngine.fromHistoricalMeal(
      meal: meal.meal,
      items: meal.items,
      templateId: templateId,
      templateName: templateName,
      createdAt: createdAt,
    );
    return MealTemplate(
      id: source.id,
      name: source.name,
      mealType: source.mealType,
      items: source.items,
      createdAt: source.createdAt,
      sourceMealUuid: source.sourceMealUuid,
      ownerKey: _coachOwnerKey,
    );
  }

  Future<int> instantiateTemplate({
    required MealTemplate template,
    required DateTime date,
    bool appendToExisting = false,
    String? destinationMealType,
  }) => _instantiateTemplate(
    template: template,
    date: date,
    appendToExisting: appendToExisting,
    destinationMealType: destinationMealType,
  );

  Future<int> _instantiateTemplate({
    required MealTemplate template,
    required DateTime date,
    required bool appendToExisting,
    required String? destinationMealType,
    List<MealItem>? copiedItems,
  }) async {
    if (template.ownerKey != null && template.ownerKey != _coachOwnerKey) {
      throw const CoachMealConflict(CoachMealConflictReason.ownerChanged);
    }
    _mealTemplateEngine.validateForInstantiation(template);
    return _database.transaction(() async {
      final firstFood = await _firstFoodMilestoneBeforeInsert();
      final mealId = await createMeal(
        date: date,
        name: template.name,
        type: destinationMealType ?? template.mealType,
      );
      final existingItems =
          await (_database.select(_database.mealItems)..where(
                (item) => item.mealId.equals(mealId) & item.deletedAt.isNull(),
              ))
              .get();
      if (existingItems.isNotEmpty && !appendToExisting) {
        throw StateError(
          'Cannot instantiate a template into a meal that already has items',
        );
      }

      final offset = existingItems.fold<int>(
        0,
        (value, item) => item.position > value ? item.position : value,
      );
      final ordered = List<MealTemplateItem>.from(template.items)
        ..sort((left, right) => left.position.compareTo(right.position));
      for (final item in ordered) {
        await _activeFood(item.foodId);
        final itemId = await _database
            .into(_database.mealItems)
            .insert(
              MealItemsCompanion.insert(
                mealId: mealId,
                foodId: item.foodId,
                quantity: Value(item.quantityGrams),
                position: Value(offset + item.position),
                calories: Value(item.calories),
                protein: Value(item.protein),
                carbs: Value(item.carbohydrates),
                fats: Value(item.fat),
                fiber: Value(item.fiber),
                sodium: Value(item.sodium),
                potassium: Value(item.potassium),
                calcium: Value(item.calcium),
                magnesium: Value(item.magnesium),
                phosphorus: Value(item.phosphorus),
                sugar: Value(item.sugar),
                nutrientEvidenceMask: Value(item.nutrientEvidenceMask),
                foodEvidenceJson: Value(item.foodEvidenceJson),
                printedLabelNutritionJson: Value(
                  item.printedLabelNutritionJson,
                ),
                foodSourceSnapshot: Value(item.foodSourceSnapshot),
                foodVerifiedSnapshot: Value(item.foodVerifiedSnapshot),
                servingSizeSnapshot: Value(item.servingSizeSnapshot),
                servingUnitSnapshot: Value(item.servingUnitSnapshot),
              ),
            );
        final copied = await _mealItem(itemId);
        if (!MealFoodEvidence.read(copied, ownerKey: _coachOwnerKey).isValid) {
          throw const CoachMealConflict(
            CoachMealConflictReason.invalidEvidence,
          );
        }
        copiedItems?.add(copied);
      }
      await _firstFoodMilestoneAfterInsert(firstFood);
      return mealId;
    });
  }
}
