import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = 'familiar-diary-portion-owner';
  late AppDatabase database;
  late FoodRepository foods;
  late MealRepository meals;

  DateTime day(int relativeDays) => DateTime(2026, 12, 3 + relativeDays);

  setUp(() {
    database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: owner,
    );
    foods = FoodRepository(database);
    meals = MealRepository(database);
  });

  tearDown(() => database.close());

  Future<int> addFood(
    String name, {
    String unit = 'g',
    double calories = 80,
    bool caloriesKnown = true,
  }) => foods.addFood(
    name: name,
    category: 'food',
    calories: calories,
    caloriesKnown: caloriesKnown,
    protein: 3,
    carbs: 8,
    fats: 1,
    servingSize: 100,
    servingUnit: unit,
  );

  Future<MealItem> save(
    int foodId,
    int relativeDays, {
    double quantity = 100,
    bool grams = true,
    int hour = 12,
  }) async {
    final date = day(relativeDays);
    final item = await meals.addReviewedFoodAtomically(
      date: date,
      mealType: 'lunch',
      foodId: foodId,
      quantity: quantity,
      quantityInGrams: grams,
    );
    await (database.update(
      database.mealItems,
    )..where((row) => row.id.equals(item.id))).write(
      MealItemsCompanion(
        createdAt: Value(DateTime(date.year, date.month, date.day, hour)),
      ),
    );
    return meals.getMealItem(item.id);
  }

  Future<bool> repeat(FamiliarDiaryPortion portion) =>
      meals.repeatFamiliarDiaryPortion(
        sourceItemId: portion.item.id,
        expectedStamp: portion.stamp,
        date: day(0),
        occurredAt: day(0).add(const Duration(hours: 6, minutes: 20)),
        destinationMealType: 'breakfast',
      );

  Future<void> changeCatalogCalories(int foodId, double calories) =>
      foods.updateCustomFood(
        id: foodId,
        name: 'Apple juice',
        category: 'food',
        calories: calories,
        protein: 3,
        carbs: 8,
        fats: 1,
        servingSize: 100,
        servingUnit: 'ml',
      );

  test(
    'actual history outranks hints and selects the last portion with a stable five-food cap',
    () async {
      final popular = await addFood('Popular');
      final mostRecent = await addFood('Logged today');
      final earlierSameDay = await addFood('Earlier on the same day');
      final tiedFirst = await addFood('First true tie');
      final tiedSecond = await addFood('Second true tie');
      final sixth = await addFood('Previous day');
      final hintsOnly = await addFood('Hints only');
      for (var index = 0; index < 9; index++) {
        await foods.recordRecent(hintsOnly);
      }
      expect(
        (await foods.popularFoods()).map((food) => food.id),
        contains(hintsOnly),
      );

      await save(popular, -4);
      await save(popular, -2, hour: 9);
      final latest = await save(popular, -2, quantity: 165, hour: 14);
      await save(mostRecent, 0);
      await save(earlierSameDay, -1, hour: 8);
      await save(tiedSecond, -1);
      await save(tiedFirst, -1);
      await save(sixth, -2);

      final offered = await meals.familiarDiaryPortions(day(0));
      expect(offered.map((portion) => portion.item.foodId), [
        popular,
        mostRecent,
        tiedFirst,
        tiedSecond,
        earlierSameDay,
      ]);
      expect(offered.first.item.id, latest.id);
      expect(offered.first.item.quantity, 165);
      expect(
        (await meals.familiarDiaryPortions(
          day(0),
        )).map((portion) => portion.stamp),
        offered.map((portion) => portion.stamp),
      );
    },
  );

  test(
    'the 60-day window excludes older and future entries, quick calories, recipes and tombstones',
    () async {
      final eligible = await addFood('At the inclusive lower boundary');
      final expired = await addFood('One day too old');
      final future = await addFood('Future diary entry');
      final deletedItemFood = await addFood('Deleted diary item');
      final deletedMealFood = await addFood('Tombstoned meal');
      final deletedCatalogFood = await addFood('Deleted food');

      final boundary = await save(eligible, -59);
      await save(expired, -60);
      await save(future, 1);
      final deletedItem = await save(deletedItemFood, -1);
      await meals.deleteMealItem(deletedItem.id);
      final orphaned = await save(deletedMealFood, -2);
      // A restore can expose a parent tombstone with an otherwise active item.
      await (database.update(database.meals)
            ..where((row) => row.id.equals(orphaned.mealId)))
          .write(MealsCompanion(deletedAt: Value(day(-1))));
      await save(deletedCatalogFood, -3);
      await foods.deleteCustomFood(deletedCatalogFood);

      await meals.addQuickMacroEntry(
        date: day(-1),
        mealType: 'snack',
        calories: 90,
        protein: 0,
        carbohydrates: 0,
        fat: 0,
        caloriesKnown: true,
        proteinKnown: false,
        carbohydratesKnown: false,
        fatKnown: false,
      );
      await meals.addCalculatedRecipeServingAtomically(
        date: day(-1),
        mealType: 'dinner',
        foodUuid: 'calculated-recipe-watch-fixture',
        recipeName: 'Reviewed recipe',
        source: 'BIL recipe fixture',
        calories: 125,
        protein: 8,
        carbohydrates: 15,
        fat: 3,
      );

      final offered = await meals.familiarDiaryPortions(day(0));
      expect(offered.map((portion) => portion.item.id), [boundary.id]);
      expect((await meals.getMealItem(orphaned.id)).deletedAt, isNull);
    },
  );

  test(
    'repeat uses the exact historical unit evidence after a catalog refresh',
    () async {
      final appleJuice = await addFood('Apple juice', unit: 'ml', calories: 46);
      final historical = await save(
        appleJuice,
        -1,
        quantity: 175,
        grams: false,
      );
      final ownerKey = LocalDatabaseScope.keyForOwner(owner);
      final originalEvidence = MealFoodEvidence.read(
        historical,
        ownerKey: ownerKey,
      );
      expect(originalEvidence.unit, isNotNull);
      expect(historical.foodEvidenceJson, isNotNull);
      final stale = (await meals.familiarDiaryPortions(day(0))).single;
      expect(stale.unit, 'ml');
      expect(stale.calories, closeTo(80.5, 0.00001));

      await changeCatalogCalories(appleJuice, 70);
      expect(await repeat(stale), isFalse);
      expect(await meals.watchMealsForDate(day(0)).first, isEmpty);
      final refreshed = (await meals.familiarDiaryPortions(day(0))).single;
      expect(refreshed.stamp, isNot(stale.stamp));
      expect(refreshed.calories, closeTo(80.5, 0.00001));
      expect(await repeat(refreshed), isTrue);

      final destination = (await meals.watchMealsForDate(day(0)).first).single;
      final copied = destination.items.single;
      expect(destination.meal.type, 'breakfast');
      expect(destination.meal.dayKey, '2026-12-03');
      expect(
        destination.meal.date,
        day(0).add(const Duration(hours: 6, minutes: 20)),
      );
      expect(copied.id, isNot(historical.id));
      expect(copied.uuid, isNot(historical.uuid));
      expect(copied.foodId, historical.foodId);
      expect(copied.quantity, historical.quantity);
      expect(copied.servingUnitSnapshot, historical.servingUnitSnapshot);
      expect(copied.foodEvidenceJson, historical.foodEvidenceJson);
      expect(copied.nutrientEvidenceMask, historical.nutrientEvidenceMask);
      expect(copied.calories, historical.calories);
      expect(MealFoodEvidence.read(copied, ownerKey: ownerKey).isValid, isTrue);
    },
  );

  test(
    'editing or deleting the source rejects a stale offer without an entry',
    () async {
      final food = await addFood('Saved familiar food');
      final source = await save(food, -1, quantity: 90);
      final stale = (await meals.familiarDiaryPortions(day(0))).single;
      await meals.updateMealItem(id: source.id, quantity: 115);
      expect(await repeat(stale), isFalse);
      expect(await meals.watchMealsForDate(day(0)).first, isEmpty);

      final refreshed = (await meals.familiarDiaryPortions(day(0))).single;
      expect(refreshed.item.quantity, 115);
      expect(refreshed.stamp, isNot(stale.stamp));
      await meals.deleteMealItem(source.id);
      expect(await repeat(refreshed), isFalse);
      expect(await meals.watchMealsForDate(day(0)).first, isEmpty);
      expect(await meals.familiarDiaryPortions(day(0)), isEmpty);
    },
  );

  test(
    'an unknown calorie value remains unavailable on a familiar offer',
    () async {
      final unmeasured = await addFood(
        'Unmeasured energy',
        calories: 0,
        caloriesKnown: false,
      );
      await save(unmeasured, -1, quantity: 70);
      final offered = (await meals.familiarDiaryPortions(day(0))).single;
      expect(offered.calories, isNull);
      expect(await repeat(offered), isTrue);
      final destination = (await meals.watchMealsForDate(day(0)).first).single;
      expect(
        destination.items.single.nutrientEvidenceMask,
        offered.item.nutrientEvidenceMask,
      );
    },
  );
}
