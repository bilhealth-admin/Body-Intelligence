part of 'progress_history_transfer.dart';

extension _ImportedMealTransfer on ProgressHistoryTransfer {
  Future<void> _readImportedMealConflicts(
    List<ProgressHistoryRecord> rows,
    Map<String, List<String?>> existing,
  ) async {
    final rowsByDay = <String, Map<String, String>>{};
    for (final row in rows) {
      (rowsByDay[row.dayKey] ??= {})[row.label!] = row.key;
    }
    for (final days in ProgressHistoryTransfer._chunks(
      rowsByDay.keys.toSet(),
    )) {
      final closedDays =
          await (database.select(database.dailyLogs)..where(
                (row) =>
                    row.dayKey.isIn(days) & row.lifecycleState.equals('closed'),
              ))
              .get();
      _guard();
      for (final day in closedDays) {
        for (final key in rowsByDay[day.dayKey]!.values) {
          existing[key] = [null];
        }
      }

      final meals = database.meals;
      final items = database.mealItems;
      final joined =
          await (database.select(meals).join([
                innerJoin(items, items.mealId.equalsExp(meals.id)),
              ])..where(
                meals.dayKey.isIn(days) &
                    meals.deletedAt.isNull() &
                    items.deletedAt.isNull(),
              ))
              .get();
      _guard();
      for (final result in joined) {
        final meal = result.readTable(meals);
        final key = rowsByDay[meal.dayKey]?[meal.type];
        if (key == null) continue;
        final current = _importedMealRecord(meal, result.readTable(items));
        (existing[key] ??= []).add(current?.content);
      }
    }
  }

  String get _importOwnerKey =>
      LocalDatabaseScope.keyForOwner(database.localOwnerId);

  ProgressHistoryRecord? _importedMealRecord(Meal meal, MealItem item) {
    final unit = MealFoodEvidence.read(item, ownerKey: _importOwnerKey).unit;
    if (unit == null ||
        !UnitFoodEvidence.importedMealSummarySources.contains(unit.source) ||
        unit.quantity != 1 ||
        unit.basisQuantity != 1 ||
        unit.unit != 'summary') {
      return null;
    }
    return ProgressHistoryRecord(
      kind: ProgressHistoryKind.mealSummary,
      date: meal.date,
      dayKey: meal.dayKey,
      label: meal.type,
      mealSummarySource:
          unit.source == UnitFoodEvidence.portableMealSummarySource
          ? ProgressHistoryMealSource.bilPortable
          : ProgressHistoryMealSource.myFitnessPal,
      values: {
        for (final entry in _importedMealNutrients.entries)
          entry.key: ?unit.value(entry.value),
      },
    );
  }

  Future<_UndoRow> _insertImportedMeal(
    ProgressHistoryRecord row,
    String uuid,
  ) async {
    final mealId = await MealRepository(
      database,
    ).createMeal(date: row.date, name: row.label!, type: row.label!);
    _guard();
    final itemAlreadyExists =
        await (database.select(database.mealItems)
              ..where(
                (item) => item.mealId.equals(mealId) & item.deletedAt.isNull(),
              )
              ..limit(1))
            .getSingleOrNull();
    _guard();
    if (itemAlreadyExists != null) throw const ProgressHistoryPreviewChanged();

    final evidence = UnitFoodEvidence(
      identity: 'meal-summary:$uuid',
      name: 'Imported meal summary',
      source: row.mealSummarySource == ProgressHistoryMealSource.bilPortable
          ? UnitFoodEvidence.portableMealSummarySource
          : UnitFoodEvidence.importedMealSummarySource,
      ownerKey: _importOwnerKey,
      basisQuantity: 1,
      unit: 'summary',
      quantity: 1,
      nutrients: CoachFoodNutrients({
        for (final entry in _importedMealNutrients.entries)
          entry.value: row.values[entry.key],
      }),
    );
    double? nutrient(FoodNutrient name) => evidence.value(name);
    final mask = NutrientEvidenceMask.fromValues(
      calories: nutrient(FoodNutrient.calories),
      protein: nutrient(FoodNutrient.protein),
      carbohydrates: nutrient(FoodNutrient.carbohydrates),
      fat: nutrient(FoodNutrient.fat),
      fiber: nutrient(FoodNutrient.fiber),
      sugar: nutrient(FoodNutrient.sugar),
      sodium: nutrient(FoodNutrient.sodium),
    );
    final foodId = await database
        .into(database.foods)
        .insert(
          FoodsCompanion.insert(
            name: evidence.name,
            arabicName: const Value('ملخّص وجبة مستورد'),
            source: Value(evidence.source),
            servingSize: const Value(1),
            servingUnit: Value(evidence.unit),
            calories: nutrient(FoodNutrient.calories) ?? 0,
            protein: nutrient(FoodNutrient.protein) ?? 0,
            carbs: nutrient(FoodNutrient.carbohydrates) ?? 0,
            fats: nutrient(FoodNutrient.fat) ?? 0,
            fiber: Value(nutrient(FoodNutrient.fiber) ?? 0),
            sugar: Value(nutrient(FoodNutrient.sugar) ?? 0),
            sodium: Value(nutrient(FoodNutrient.sodium) ?? 0),
            nutrientEvidenceMask: Value(mask),
          ),
        );
    _guard();
    await database
        .into(database.mealItems)
        .insert(
          MealItemsCompanion.insert(
            uuid: Value(uuid),
            mealId: mealId,
            foodId: foodId,
            position: const Value(1),
            quantity: const Value(1),
            servingSizeSnapshot: const Value(1),
            servingUnitSnapshot: Value(evidence.unit),
            calories: Value(nutrient(FoodNutrient.calories) ?? 0),
            protein: Value(nutrient(FoodNutrient.protein) ?? 0),
            carbs: Value(nutrient(FoodNutrient.carbohydrates) ?? 0),
            fats: Value(nutrient(FoodNutrient.fat) ?? 0),
            fiber: Value(nutrient(FoodNutrient.fiber) ?? 0),
            sugar: Value(nutrient(FoodNutrient.sugar) ?? 0),
            sodium: Value(nutrient(FoodNutrient.sodium) ?? 0),
            nutrientEvidenceMask: Value(mask),
            foodSourceSnapshot: Value(evidence.sourceLabel),
            foodEvidenceJson: Value(evidence.encodeForStorage()),
          ),
        );
    _guard();
    return (
      kind: row.kind,
      uuid: uuid,
      revision: 1,
      digest: ProgressHistoryTransfer._digest(row),
      updatedAtMicros: null,
    );
  }

  Future<int> _undoImportedMeal(_UndoRow row, DateTime now) async {
    final items = database.mealItems;
    final meals = database.meals;
    final joined =
        await (database.select(items).join([
              innerJoin(meals, meals.id.equalsExp(items.mealId)),
            ])..where(
              items.uuid.equals(row.uuid) &
                  items.revision.equals(row.revision) &
                  items.deletedAt.isNull() &
                  meals.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    _guard();
    if (joined == null) return 0;
    final item = joined.readTable(items);
    final meal = joined.readTable(meals);
    final current = _importedMealRecord(meal, item);
    if (current == null ||
        ProgressHistoryTransfer._digest(current) != row.digest) {
      return 0;
    }
    final day = await (database.select(
      database.dailyLogs,
    )..where((entry) => entry.dayKey.equals(meal.dayKey))).getSingleOrNull();
    _guard();
    if (day?.lifecycleState == 'closed') return 0;
    return (database.update(items)..where(
          (entry) =>
              entry.uuid.equals(row.uuid) &
              entry.revision.equals(row.revision) &
              entry.deletedAt.isNull(),
        ))
        .write(
          MealItemsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            revision: Value(row.revision + 1),
            syncStatus: const Value('pendingDelete'),
          ),
        );
  }
}

const _importedMealNutrients = <String, FoodNutrient>{
  'energyKcal': FoodNutrient.calories,
  'proteinG': FoodNutrient.protein,
  'carbohydrateG': FoodNutrient.carbohydrates,
  'fatG': FoodNutrient.fat,
  'fiberG': FoodNutrient.fiber,
  'totalSugarsG': FoodNutrient.sugar,
  'sodiumMg': FoodNutrient.sodium,
  'saturatedFatG': FoodNutrient.saturatedFat,
};
