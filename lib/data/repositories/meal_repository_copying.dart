part of 'meal_repository.dart';

extension MealRepositoryCopying on MealRepository {
  Future<HistoricalMealCopyReceipt> copyHistoricalMealToDates({
    required MealWithItems source,
    required Iterable<DateTime> dates,
    required String destinationMealType,
    required bool appendToExisting,
  }) {
    final destinations =
        dates
            .map((date) => DateTime(date.year, date.month, date.day))
            .toSet()
            .toList()
          ..sort();
    if (destinations.isEmpty ||
        destinations.length > HistoricalMealCopyReceipt.maximumDates) {
      throw ArgumentError('Choose between 1 and 30 distinct dates.');
    }
    final template = createTemplateFromHistoricalMeal(
      meal: source,
      templateId: 'reuse-${source.meal.uuid}',
      templateName: source.meal.name,
    );
    return _database.transaction(() async {
      final meal = await (_database.select(
        _database.meals,
      )..where((row) => row.id.equals(source.meal.id))).getSingleOrNull();
      if (meal == null ||
          meal.deletedAt != null ||
          !_sameCoachMeal(source.meal, meal)) {
        throw const CoachMealConflict(CoachMealConflictReason.staleItem);
      }
      final activeSourceItems =
          await (_database.select(_database.mealItems)..where(
                (row) => row.mealId.equals(meal.id) & row.deletedAt.isNull(),
              ))
              .get();
      final reviewedItems = {for (final row in source.items) row.id: row};
      if (activeSourceItems.length != reviewedItems.length ||
          activeSourceItems.any((item) {
            final reviewed = reviewedItems[item.id];
            return reviewed == null || !_sameCoachItem(reviewed, item);
          })) {
        throw const CoachMealConflict(CoachMealConflictReason.staleItem);
      }
      final copied = <MealItem>[];
      for (final date in destinations) {
        await _instantiateTemplate(
          template: template,
          date: date,
          destinationMealType: destinationMealType,
          appendToExisting: appendToExisting,
          copiedItems: copied,
        );
      }
      return HistoricalMealCopyReceipt._(this, destinations, copied);
    });
  }

  /// An immediate undo can be retried with the original receipt. A later edit
  /// or a closed day prevents the entire undo, keeping all diary changes.
  Future<void> undoHistoricalMealCopy(HistoricalMealCopyReceipt receipt) async {
    if (!identical(receipt._repository, this)) {
      throw const CoachMealConflict(CoachMealConflictReason.ownerChanged);
    }
    final pending = receipt._undo;
    if (pending != null) return pending;

    final undo = _database.transaction(() async {
      final mealIds = <int>{};
      for (final expected in receipt._items) {
        final current = await _mealItem(expected.id);
        if (!_sameCoachItem(expected, current)) {
          throw const CoachMealConflict(CoachMealConflictReason.staleItem);
        }
        mealIds.add(current.mealId);
      }
      for (final mealId in mealIds) {
        final meal =
            await (_database.select(_database.meals)..where(
                  (row) => row.id.equals(mealId) & row.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (meal == null) {
          throw const CoachMealConflict(CoachMealConflictReason.missingMeal);
        }
        await _requireOpenDayForMeals(meal.dayKey);
      }
      for (final item in receipt._items) {
        await deleteMealItem(item.id);
      }
    });
    receipt._undo = undo;
    try {
      await undo;
    } catch (_) {
      receipt._undo = null;
      rethrow;
    }
  }

  Future<void> _requireEmptyDayForCopy(String dayKey) async {
    final occupied =
        await (_database.select(_database.mealItems).join([
                innerJoin(
                  _database.meals,
                  _database.meals.id.equalsExp(_database.mealItems.mealId),
                ),
              ])
              ..where(
                _database.meals.dayKey.equals(dayKey) &
                    _database.meals.deletedAt.isNull() &
                    _database.mealItems.deletedAt.isNull(),
              )
              ..limit(1))
            .getSingleOrNull();
    if (occupied != null) throw MealDayCopyConflict();
  }

  Future<void> repeatMeal({
    required UsualMealCandidate candidate,
    required DateTime date,
  }) => repeatHistoricalMeal(meal: candidate.source, date: date);

  Future<void> repeatHistoricalMeal({
    required MealWithItems meal,
    required DateTime date,
  }) async {
    await _database.transaction(() async {
      final mealId = await createMeal(
        date: date,
        name: meal.meal.name,
        type: meal.meal.type,
      );
      for (var index = 0; index < meal.items.length; index++) {
        final item = meal.items[index];
        if (!MealFoodEvidence.read(item, ownerKey: _coachOwnerKey).isValid) {
          throw const CoachMealConflict(
            CoachMealConflictReason.invalidEvidence,
          );
        }
        await _database
            .into(_database.mealItems)
            .insert(
              MealItemsCompanion.insert(
                mealId: mealId,
                foodId: item.foodId,
                quantity: Value(item.quantity),
                position: Value(index + 1),
                calories: Value(item.calories),
                protein: Value(item.protein),
                carbs: Value(item.carbs),
                fats: Value(item.fats),
                fiber: Value(item.fiber),
                sodium: Value(item.sodium),
                potassium: Value(item.potassium),
                calcium: Value(item.calcium),
                magnesium: Value(item.magnesium),
                phosphorus: Value(item.phosphorus),
                sugar: Value(item.sugar),
                nutrientEvidenceMask: Value(item.nutrientEvidenceMask),
                foodSourceSnapshot: Value(item.foodSourceSnapshot),
                foodEvidenceJson: Value(item.foodEvidenceJson),
                printedLabelNutritionJson: Value(
                  item.printedLabelNutritionJson,
                ),
                foodVerifiedSnapshot: Value(item.foodVerifiedSnapshot),
                servingSizeSnapshot: Value(item.servingSizeSnapshot),
                servingUnitSnapshot: Value(item.servingUnitSnapshot),
              ),
            );
      }
    });
  }

  Future<int> copyDay({
    required DateTime sourceDate,
    required DateTime destinationDate,
  }) async {
    final sourceKey = dayKeyFor(sourceDate);
    final destinationKey = dayKeyFor(destinationDate);
    if (sourceKey == destinationKey) {
      throw ArgumentError('Source and destination days must be different.');
    }

    return _database.transaction(() async {
      await _requireOpenDayForMeals(destinationKey);
      await _requireEmptyDayForCopy(destinationKey);
      final unusedEmptyBuckets =
          await (_database.select(_database.meals)
                ..where(
                  (row) =>
                      row.dayKey.equals(destinationKey) &
                      row.deletedAt.isNull(),
                )
                ..orderBy([(row) => OrderingTerm.asc(row.id)]))
              .get();

      final sourceMeals =
          await (_database.select(_database.meals)
                ..where(
                  (row) =>
                      row.dayKey.equals(sourceKey) & row.deletedAt.isNull(),
                )
                ..orderBy([
                  (row) => OrderingTerm.asc(row.date),
                  (row) => OrderingTerm.asc(row.id),
                ]))
              .get();
      var copied = 0;
      for (final sourceMeal in sourceMeals) {
        final sourceItems =
            await (_database.select(_database.mealItems)
                  ..where(
                    (item) =>
                        item.mealId.equals(sourceMeal.id) &
                        item.deletedAt.isNull(),
                  )
                  ..orderBy([
                    (item) => OrderingTerm.asc(item.position),
                    (item) => OrderingTerm.asc(item.id),
                  ]))
                .get();
        if (sourceItems.isEmpty) continue;
        await _requireWritableMealSlot(sourceMeal.type);
        // A visited meal or deletion of its last item can leave an empty bucket.
        // Consume each matching bucket only once: preserve its metadata and
        // tombstones, and keep separate legacy source buckets separate.
        final bucketIndex = unusedEmptyBuckets.indexWhere(
          (meal) => meal.type == sourceMeal.type,
        );
        final destinationMealId = bucketIndex >= 0
            ? unusedEmptyBuckets.removeAt(bucketIndex).id
            : await _database
                  .into(_database.meals)
                  .insert(
                    MealsCompanion.insert(
                      date: destinationDate,
                      dayKey: destinationKey,
                      name: Value(sourceMeal.name),
                      type: Value(sourceMeal.type),
                    ),
                  );
        for (final item in sourceItems) {
          if (!MealFoodEvidence.read(item, ownerKey: _coachOwnerKey).isValid) {
            throw const CoachMealConflict(
              CoachMealConflictReason.invalidEvidence,
            );
          }
          await _activeFood(item.foodId);
          await _database
              .into(_database.mealItems)
              .insert(
                MealItemsCompanion.insert(
                  mealId: destinationMealId,
                  foodId: item.foodId,
                  quantity: Value(item.quantity),
                  position: Value(item.position),
                  calories: Value(item.calories),
                  protein: Value(item.protein),
                  carbs: Value(item.carbs),
                  fats: Value(item.fats),
                  fiber: Value(item.fiber),
                  sodium: Value(item.sodium),
                  potassium: Value(item.potassium),
                  calcium: Value(item.calcium),
                  magnesium: Value(item.magnesium),
                  phosphorus: Value(item.phosphorus),
                  sugar: Value(item.sugar),
                  nutrientEvidenceMask: Value(item.nutrientEvidenceMask),
                  foodSourceSnapshot: Value(item.foodSourceSnapshot),
                  foodEvidenceJson: Value(item.foodEvidenceJson),
                  printedLabelNutritionJson: Value(
                    item.printedLabelNutritionJson,
                  ),
                  foodVerifiedSnapshot: Value(item.foodVerifiedSnapshot),
                  servingSizeSnapshot: Value(item.servingSizeSnapshot),
                  servingUnitSnapshot: Value(item.servingUnitSnapshot),
                ),
              );
        }
        copied++;
      }
      return copied;
    });
  }

  /// Copies one authoritative diary day to several empty destination days.
  ///
  /// All destinations are validated before the first write. The enclosing
  /// transaction makes this all-or-nothing, so a conflicting day cannot leave
  /// a partially copied multi-day plan.
  Future<Map<DateTime, int>> copyDayToDates({
    required DateTime sourceDate,
    required Iterable<DateTime> destinationDates,
  }) async {
    final sourceKey = dayKeyFor(sourceDate);
    final byKey = <String, DateTime>{};
    for (final date in destinationDates) {
      final key = dayKeyFor(date);
      if (key == sourceKey) {
        throw ArgumentError('Source cannot also be a destination day.');
      }
      byKey[key] = DateTime(date.year, date.month, date.day);
    }
    if (byKey.length < 2 || byKey.length > 30) {
      throw ArgumentError('Choose between 2 and 30 distinct destination days.');
    }
    return _database.transaction(() async {
      for (final key in byKey.keys) {
        await _requireOpenDayForMeals(key);
        await _requireEmptyDayForCopy(key);
      }
      final result = <DateTime, int>{};
      for (final date in byKey.values) {
        result[date] = await copyDay(
          sourceDate: sourceDate,
          destinationDate: date,
        );
      }
      return result;
    });
  }

  Future<DailyNutritionReport> analyzeDay({
    required DateTime date,
    required int waterMl,
    required DailyNutritionTargets targets,
    DietaryPreferences dietaryPreferences = const DietaryPreferences(),
  }) async {
    final key = dayKeyFor(date);
    final meals = await (_database.select(
      _database.meals,
    )..where((row) => row.dayKey.equals(key) & row.deletedAt.isNull())).get();
    final snapshots = <DailyNutritionItemSnapshot>[];
    for (final meal in meals) {
      final items =
          await (_database.select(_database.mealItems)..where(
                (item) => item.mealId.equals(meal.id) & item.deletedAt.isNull(),
              ))
              .get();
      for (final item in items) {
        final evidence = MealFoodEvidence.read(item, ownerKey: _coachOwnerKey);
        bool known(TrackedNutrient nutrient, double value) =>
            evidence.value(nutrient) != null;
        snapshots.add(
          DailyNutritionItemSnapshot(
            calories: item.calories,
            protein: item.protein,
            carbohydrates: item.carbs,
            fat: item.fats,
            fiber: item.fiber,
            sodium: item.sodium,
            potassium: item.potassium,
            caloriesKnown: known(TrackedNutrient.calories, item.calories),
            proteinKnown: known(TrackedNutrient.protein, item.protein),
            carbohydratesKnown: known(
              TrackedNutrient.carbohydrates,
              item.carbs,
            ),
            fatKnown: known(TrackedNutrient.fat, item.fats),
            fiberKnown: known(TrackedNutrient.fiber, item.fiber),
            sodiumKnown: known(TrackedNutrient.sodium, item.sodium),
            potassiumKnown: known(TrackedNutrient.potassium, item.potassium),
          ),
        );
      }
    }
    return _dailyNutritionEngine.analyze(
      items: snapshots,
      mealCount: meals.length,
      waterMl: waterMl,
      targets: targets,
      dietaryPreferences: dietaryPreferences,
    );
  }

  Future<int> _duplicateMealItem(int id) async {
    return _database.transaction(() async {
      final source = await _mealItem(id);
      final meal = await _requireOpenMealDay(source.mealId);
      await _requireWritableMealSlot(meal.type);
      if (!MealFoodEvidence.read(source, ownerKey: _coachOwnerKey).isValid) {
        throw const CoachMealConflict(CoachMealConflictReason.invalidEvidence);
      }
      return _appendCopiedDiaryItem(source, source.mealId);
    });
  }

  Future<int> _appendCopiedDiaryItem(
    MealItem source,
    int destinationMealId,
  ) async {
    final siblings =
        await (_database.select(_database.mealItems)..where(
              (item) =>
                  item.mealId.equals(destinationMealId) &
                  item.deletedAt.isNull(),
            ))
            .get();
    final nextPosition =
        siblings.fold<int>(
          0,
          (maximum, item) => item.position > maximum ? item.position : maximum,
        ) +
        1;
    return _database
        .into(_database.mealItems)
        .insert(
          MealItemsCompanion.insert(
            mealId: destinationMealId,
            foodId: source.foodId,
            quantity: Value(source.quantity),
            position: Value(nextPosition),
            calories: Value(source.calories),
            protein: Value(source.protein),
            carbs: Value(source.carbs),
            fats: Value(source.fats),
            fiber: Value(source.fiber),
            sodium: Value(source.sodium),
            potassium: Value(source.potassium),
            calcium: Value(source.calcium),
            magnesium: Value(source.magnesium),
            phosphorus: Value(source.phosphorus),
            sugar: Value(source.sugar),
            nutrientEvidenceMask: Value(source.nutrientEvidenceMask),
            foodSourceSnapshot: Value(source.foodSourceSnapshot),
            foodEvidenceJson: Value(source.foodEvidenceJson),
            printedLabelNutritionJson: Value(source.printedLabelNutritionJson),
            foodVerifiedSnapshot: Value(source.foodVerifiedSnapshot),
            servingSizeSnapshot: Value(source.servingSizeSnapshot),
            servingUnitSnapshot: Value(source.servingUnitSnapshot),
          ),
        );
  }

  Future<Map<int, Food>> _foodsForItems(List<MealItem> items) async {
    final ids = items.map((item) => item.foodId).toSet();
    if (ids.isEmpty) return const {};
    final foods = await (_database.select(
      _database.foods,
    )..where((food) => food.id.isIn(ids))).get();
    return {for (final food in foods) food.id: food};
  }
}
