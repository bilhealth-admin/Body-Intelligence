part of 'cloud_nutrition_snapshot_codec.dart';

typedef CloudPrintedLabelApplyResult = ({
  Set<String> matchedFoods,
  Set<String> matchedMealItems,
  Set<String> skippedFoods,
  Set<String> skippedMealItems,
  Set<String> newerSharedFoods,
});

extension CloudPrintedLabelAttachmentRows on CloudNutritionSnapshotCodec {
  Future<Set<String>> printedLabelSnapshotKeys() async {
    await _checkOwner();
    final food = database.foods;
    final foodKeys =
        await (database.selectOnly(food)
              ..addColumns([food.uuid])
              ..where(
                food.isCustom.equals(true) &
                    food.deletedAt.isNull() &
                    food.printedLabelNutritionJson.isNotNull(),
              ))
            .map((row) => 'nutrition:food:${row.read(food.uuid)}')
            .get();
    final item = database.mealItems;
    final meal = database.meals;
    final mealKeys =
        await (database.selectOnly(meal, distinct: true)
              ..addColumns([meal.uuid])
              ..join([
                innerJoin(
                  item,
                  item.mealId.equalsExp(meal.id),
                  useColumns: false,
                ),
              ])
              ..where(
                meal.deletedAt.isNull() &
                    item.deletedAt.isNull() &
                    item.printedLabelNutritionJson.isNotNull(),
              ))
            .map((row) => 'nutrition:meal:${row.read(meal.uuid)}')
            .get();
    await _checkOwner();
    return {...foodKeys, ...mealKeys};
  }

  /// Bounded presence probe for the whole stage. Apply still probes the
  /// specific incoming identities, including rows with a blank label column.
  Future<bool> hasLocalPrintedLabels() async {
    await _checkOwner();
    final food = database.foods;
    final item = database.mealItems;
    final hasLocalFood =
        await (database.selectOnly(food)
              ..addColumns([food.id])
              ..where(
                food.isCustom.equals(true) &
                    food.deletedAt.isNull() &
                    food.printedLabelNutritionJson.isNotNull(),
              )
              ..limit(1))
            .getSingleOrNull();
    final hasLabels =
        hasLocalFood != null ||
        await (database.selectOnly(item)
                  ..addColumns([item.id])
                  ..where(
                    item.deletedAt.isNull() &
                        item.printedLabelNutritionJson.isNotNull(),
                  )
                  ..limit(1))
                .getSingleOrNull() !=
            null;
    await _checkOwner();
    return hasLabels;
  }

  /// Capture only existing validated labels. A missing/invalid local column
  /// cannot prove an explicit user request to clear another device's label.
  Future<CloudPrintedLabelAttachment?> capturePrintedLabels(
    CloudNutritionSnapshot snapshot,
  ) async {
    if (snapshot.scope != 'nutrition' ||
        snapshot.deleted ||
        !const {'food', 'meal'}.contains(snapshot.type)) {
      return null;
    }
    await _checkOwner();
    final targets = _PrintedLabelTargets(snapshot, ownerId);
    final foods = <String, ConfirmedPrintedLabelNutrition?>{};
    final items = <String, ConfirmedPrintedLabelNutrition?>{};
    for (final local in await _printedLabelFoods(
      targets.foods.keys,
      labelsOnly: true,
    )) {
      if (!_matchesPrintedLabelRow(targets.foods[local.uuid], local.toJson())) {
        continue;
      }
      final label = StoredPrintedLabelNutrition.readFood(local);
      if (label != null && _validPrintedFoodLabel(local, _ownerKey, label)) {
        foods[local.uuid] = label;
      }
    }
    for (final match in await _printedLabelItems(
      targets,
      targets.items.keys,
      labelsOnly: true,
    )) {
      final local = match.item;
      if (!_matchesPrintedLabelItem(targets, match)) continue;
      final evidence = MealFoodEvidence.read(local, ownerKey: _ownerKey);
      if (evidence.confirmedPrintedLabel case final label?) {
        if (local.deletedAt == null) items[local.uuid] = label;
      }
    }
    await _checkOwner();
    return CloudPrintedLabelAttachment.build(
      snapshot: snapshot,
      ownerId: ownerId,
      foods: foods,
      mealItems: items,
    );
  }

  /// The restore engine calls this in the same transaction as the accepted
  /// base rows and journal. It never creates a replacement food or meal item.
  Future<CloudPrintedLabelApplyResult> applyPrintedLabels(
    CloudNutritionSnapshot snapshot,
    CloudPrintedLabelAttachment attachment,
  ) async {
    await _checkOwner();
    final accepted = CloudPrintedLabelAttachment.decode(
      attachment.toJson(),
      snapshot: snapshot,
      ownerId: ownerId,
    )!;
    final targets = _PrintedLabelTargets(snapshot, ownerId);
    final matchedFoods = <String>{};
    final matchedItems = <String>{};
    final newerFoods = <String>{};
    for (final local in await _printedLabelFoods(accepted.foods.keys)) {
      final target = targets.foods[local.uuid]!;
      final expectedRevision = target['revision']! as int;
      if (local.revision > expectedRevision) {
        newerFoods.add(local.uuid);
        continue;
      }
      if (!_matchesPrintedLabelRow(target, local.toJson())) continue;
      final value = StoredPrintedLabelNutrition.encodeFood(
        accepted.foods[local.uuid],
        quantity: local.servingSize,
        unit: local.servingUnit,
        revision: local.revision,
      );
      if (value != local.printedLabelNutritionJson) {
        await _checkOwner();
        final count =
            await (database.update(database.foods)..where(
                  (row) =>
                      row.id.equals(local.id) &
                      row.revision.equals(local.revision),
                ))
                .write(FoodsCompanion(printedLabelNutritionJson: Value(value)));
        if (count != 1) throw StateError('Printed-label food changed.');
      }
      matchedFoods.add(local.uuid);
    }
    for (final match in await _printedLabelItems(
      targets,
      accepted.mealItems.keys,
    )) {
      final local = match.item;
      if (!_matchesPrintedLabelItem(targets, match)) continue;
      final value = accepted.mealItems[local.uuid]?.encodeForStorage();
      if (value != local.printedLabelNutritionJson) {
        await _checkOwner();
        final count =
            await (database.update(database.mealItems)..where(
                  (row) =>
                      row.id.equals(local.id) &
                      row.revision.equals(local.revision),
                ))
                .write(
                  MealItemsCompanion(printedLabelNutritionJson: Value(value)),
                );
        if (count != 1) throw StateError('Printed-label meal item changed.');
      }
      matchedItems.add(local.uuid);
    }
    await _checkOwner();
    return (
      matchedFoods: Set.unmodifiable(matchedFoods),
      matchedMealItems: Set.unmodifiable(matchedItems),
      skippedFoods: Set.unmodifiable(
        accepted.foods.keys.toSet().difference(matchedFoods),
      ),
      skippedMealItems: Set.unmodifiable(
        accepted.mealItems.keys.toSet().difference(matchedItems),
      ),
      newerSharedFoods: Set.unmodifiable(newerFoods),
    );
  }

  Future<List<Food>> _printedLabelFoods(
    Iterable<String> ids, {
    bool labelsOnly = false,
  }) async {
    final foodIds = ids.toList(growable: false);
    final foods = <Food>[];
    for (var offset = 0; offset < foodIds.length; offset += 500) {
      foods.addAll(
        await (database.select(database.foods)..where((row) {
              final matches = row.uuid.isIn(foodIds.skip(offset).take(500));
              return labelsOnly
                  ? matches &
                        row.deletedAt.isNull() &
                        row.printedLabelNutritionJson.isNotNull()
                  : matches;
            }))
            .get(),
      );
    }
    return foods;
  }

  Future<List<_LocalPrintedLabelItem>> _printedLabelItems(
    _PrintedLabelTargets targets,
    Iterable<String> ids, {
    bool labelsOnly = false,
  }) async {
    final itemIds = ids.toList(growable: false);
    if (itemIds.isEmpty) return const [];
    final meal = await (database.select(
      database.meals,
    )..where((row) => row.uuid.equals(targets.snapshot.id))).getSingleOrNull();
    if (meal == null || !_matchesPrintedLabelRow(targets.meal, meal.toJson())) {
      return const [];
    }
    final items = <_LocalPrintedLabelItem>[];
    for (var offset = 0; offset < itemIds.length; offset += 500) {
      final item = database.mealItems;
      final identity =
          item.mealId.equals(meal.id) &
          item.uuid.isIn(itemIds.skip(offset).take(500));
      final query =
          database.select(database.mealItems).join([
            innerJoin(
              database.foods,
              database.foods.id.equalsExp(database.mealItems.foodId),
            ),
          ])..where(
            labelsOnly
                ? identity &
                      item.deletedAt.isNull() &
                      item.printedLabelNutritionJson.isNotNull()
                : identity,
          );
      for (final row in await query.get()) {
        items.add((
          item: row.readTable(database.mealItems),
          foodUuid: row.readTable(database.foods).uuid,
        ));
      }
    }
    return items;
  }
}

typedef _LocalPrintedLabelItem = ({MealItem item, String foodUuid});

bool _matchesPrintedLabelRow(
  Map<String, Object?>? expected,
  Map<String, dynamic> local,
) =>
    expected != null &&
    _labelRowDigest(expected) == _labelRowDigest(_wireRow(local));

bool _matchesPrintedLabelItem(
  _PrintedLabelTargets targets,
  _LocalPrintedLabelItem local,
) {
  final expected = targets.items[local.item.uuid];
  return expected != null &&
      _labelRowDigest(expected) ==
          _labelRowDigest({
            ..._wireRow(local.item.toJson()),
            'foodUuid': local.foodUuid,
          });
}
