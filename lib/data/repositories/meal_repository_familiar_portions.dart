part of 'meal_repository.dart';

/// A portion previously committed in this owner's diary, including its
/// immutable nutrition evidence and the quantity the user actually used.
final class FamiliarDiaryPortion {
  FamiliarDiaryPortion._(
    this.item,
    this.name,
    this.unit,
    this.calories,
    this.stamp,
  );

  final MealItem item;
  final String name;
  final String unit;
  final double? calories;
  final String stamp;
}

extension FamiliarDiaryPortions on MealRepository {
  Future<List<FamiliarDiaryPortion>> familiarDiaryPortions(DateTime day) async {
    final items = _database.mealItems;
    final meals = _database.meals;
    final foods = _database.foods;
    final uses = items.id.count();
    final latestDay = meals.dayKey.max();
    final latestEntry = items.createdAt.max();
    final start = dayKeyFor(DateTime(day.year, day.month, day.day - 59));
    final end = dayKeyFor(day);
    final ranked =
        _database.selectOnly(items).join([
            innerJoin(
              meals,
              meals.id.equalsExp(items.mealId),
              useColumns: false,
            ),
            innerJoin(
              foods,
              foods.id.equalsExp(items.foodId),
              useColumns: false,
            ),
          ])
          ..addColumns([items.foodId, uses, latestDay, latestEntry])
          ..where(
            _eligibleFamiliarRows() & meals.dayKey.isBetweenValues(start, end),
          )
          ..groupBy([items.foodId])
          ..orderBy([
            OrderingTerm.desc(uses),
            OrderingTerm.desc(latestDay),
            OrderingTerm.desc(latestEntry),
            OrderingTerm.asc(items.foodId),
          ]);

    final output = <FamiliarDiaryPortion>[];
    for (final row in await ranked.get()) {
      final foodId = row.read(items.foodId)!;
      final newest =
          await (_familiarDetails()
                ..where(
                  items.foodId.equals(foodId) &
                      meals.dayKey.isBetweenValues(start, end),
                )
                ..orderBy([
                  OrderingTerm.desc(meals.dayKey),
                  OrderingTerm.desc(items.createdAt),
                  OrderingTerm.desc(items.id),
                ])
                ..limit(1))
              .getSingleOrNull();
      if (newest == null) continue;
      final portion = _presentFamiliarRow(newest);
      if (portion == null) continue;
      output.add(portion);
      if (output.length == 5) break;
    }
    return output;
  }

  /// Replays the reviewed historical portion. A changed or removed source
  /// cannot silently be replaced with a newer portion or different nutrients.
  Future<bool> repeatFamiliarDiaryPortion({
    required int sourceItemId,
    required String expectedStamp,
    required DateTime date,
    required DateTime occurredAt,
    required String destinationMealType,
  }) => _database.transaction(() async {
    final items = _database.mealItems;
    final source =
        await (_familiarDetails()..where(items.id.equals(sourceItemId)))
            .getSingleOrNull();
    if (source == null) return false;
    final portion = _presentFamiliarRow(source);
    if (portion == null || portion.stamp != expectedStamp) return false;

    final mealId = await createMeal(
      date: date,
      name: destinationMealType,
      type: destinationMealType,
      occurredAt: occurredAt,
    );
    await _appendCopiedDiaryItem(portion.item, mealId);
    return true;
  });

  JoinedSelectStatement<HasResultSet, dynamic> _familiarDetails() {
    final items = _database.mealItems;
    final meals = _database.meals;
    final foods = _database.foods;
    return _database.select(items).join([
      innerJoin(meals, meals.id.equalsExp(items.mealId), useColumns: false),
      innerJoin(foods, foods.id.equalsExp(items.foodId)),
    ])..where(_eligibleFamiliarRows());
  }

  Expression<bool> _eligibleFamiliarRows() {
    final items = _database.mealItems;
    final meals = _database.meals;
    final foods = _database.foods;
    const blockedSources = {
      'quick_add',
      VisionFoodEvidence.source,
      ...UnitFoodEvidence.importedMealSummarySources,
    };
    return items.deletedAt.isNull() &
        meals.deletedAt.isNull() &
        foods.deletedAt.isNull() &
        foods.uuid.like('$qaSharedFoodIdPrefix%').not() &
        (foods.category.isNull() |
            foods.category.isNotIn(const ['quick_add', 'calculated-recipe'])) &
        foods.source.isNotIn(blockedSources) &
        items.foodSourceSnapshot.isNotIn(blockedSources) &
        items.foodSourceSnapshot
            .like('${RecipeServingEvidence.sourcePrefix}%')
            .not();
  }

  FamiliarDiaryPortion? _presentFamiliarRow(TypedResult row) {
    final food = row.readTable(_database.foods);
    final item = row.readTable(_database.mealItems);
    final evidence = MealFoodEvidence.read(item, ownerKey: _coachOwnerKey);
    final name = (evidence.foodName ?? food.name).trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final unit = item.servingUnitSnapshot.trim();
    if (!evidence.isValid ||
        evidence.recipe != null ||
        evidence.vision != null ||
        evidence.portion?.food.source.kind ==
            CoachFoodSourceKind.calculatedRecipe ||
        evidence.portion?.food.source.kind == CoachFoodSourceKind.estimated ||
        evidence.portion?.quantity.evidence.kind ==
            CoachFoodQuantityKind.estimated ||
        UnitFoodEvidence.importedMealSummarySources.contains(
          evidence.unit?.source,
        ) ||
        !item.quantity.isFinite ||
        item.quantity <= 0 ||
        item.quantity > 100000 ||
        name.isEmpty ||
        unit.isEmpty ||
        unit.runes.length > 24) {
      return null;
    }
    final title = String.fromCharCodes(name.runes.take(100));
    return FamiliarDiaryPortion._(
      item,
      title,
      unit,
      evidence.value(TrackedNutrient.calories),
      sha256
          .convert(
            utf8.encode(
              jsonEncode([item.toJson(), food.toJson(), title, unit]),
            ),
          )
          .toString(),
    );
  }
}
