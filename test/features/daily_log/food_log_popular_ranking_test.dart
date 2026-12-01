import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;
  late FoodRepository repository;

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    repository = FoodRepository(database);
  });

  tearDown(() => database.close());

  test('popular foods require more than three confirmed selections', () async {
    final foodId = await repository.addFood(
      name: 'Popular food',
      category: 'food',
      calories: 100,
      protein: 10,
      carbs: 10,
      fats: 2,
      servingSize: 100,
      servingUnit: 'g',
    );

    for (var count = 0; count < 3; count++) {
      await repository.recordRecent(foodId);
    }
    expect(await repository.popularFoods(), isEmpty);

    await repository.recordRecent(foodId);
    final popular = await repository.popularFoods();
    expect(popular.map((food) => food.id), [foodId]);
  });

  test('most-used popular food has priority', () async {
    final firstId = await repository.addFood(
      name: 'First',
      category: 'food',
      calories: 100,
      protein: 10,
      carbs: 10,
      fats: 2,
      servingSize: 100,
      servingUnit: 'g',
    );
    final secondId = await repository.addFood(
      name: 'Second',
      category: 'food',
      calories: 100,
      protein: 10,
      carbs: 10,
      fats: 2,
      servingSize: 100,
      servingUnit: 'g',
    );
    for (var count = 0; count < 4; count++) {
      await repository.recordRecent(firstId);
      await repository.recordRecent(secondId);
    }
    await repository.recordRecent(firstId);

    final popular = await repository.popularFoods();
    expect(popular.map((food) => food.id), [firstId, secondId]);
  });
  test(
    'meal scope ranks active committed entries and keeps popularity rules',
    () async {
      Future<int> add(String name, int uses, int recentDay) async {
        final id = await repository.addFood(
          name: name,
          category: 'food',
          calories: 100,
          protein: 10,
          carbs: 10,
          fats: 2,
          servingSize: 100,
          servingUnit: 'g',
        );
        await database
            .into(database.recentFoods)
            .insert(
              RecentFoodsCompanion.insert(
                foodId: Value(id),
                lastUsedAt: Value(DateTime(2026, 11, recentDay)),
                useCount: Value(uses),
              ),
            );
        return id;
      }

      final apple = await add('Apple', 4, 15);
      final banana = await add('Banana', 6, 12);
      final cherry = await add('Cherry', 8, 19);
      final grapeseed = await add('Grape', 3, 30);
      final removed = await add('Pecan', 5, 18);
      final date = DateTime(2026, 11, 12);
      Future<int> addMeal(String type, {bool deleted = false}) => database
          .into(database.meals)
          .insert(
            MealsCompanion.insert(
              date: date,
              dayKey: '2026-11-12',
              type: Value(type),
              deletedAt: deleted ? Value(date) : const Value.absent(),
            ),
          );

      Future<void> item(
        int meal,
        int food,
        int day, {
        bool deleted = false,
      }) async {
        await database
            .into(database.mealItems)
            .insert(
              MealItemsCompanion.insert(
                mealId: meal,
                foodId: food,
                createdAt: Value(DateTime(2026, 11, day)),
                deletedAt: deleted ? Value(date) : const Value.absent(),
              ),
            );
      }

      final breakfast = await addMeal('breakfast');
      final lunch = await addMeal('lunch');
      final removedBreakfast = await addMeal('breakfast', deleted: true);
      await item(breakfast, apple, 15);
      await item(breakfast, banana, 11);
      await item(breakfast, banana, 12);
      await item(lunch, cherry, 19);
      await item(breakfast, cherry, 28, deleted: true);
      await item(breakfast, grapeseed, 30);
      await item(removedBreakfast, removed, 18);

      Future<List<int>> ranked(
        FoodLogPopularSort sort, {
        String? mealType,
        int limit = 30,
      }) async =>
          (await repository
                  .watchPopularFoods(
                    sort: sort,
                    mealType: mealType,
                    limit: limit,
                  )
                  .first)
              .map((food) => food.id)
              .toList();

      expect(await ranked(FoodLogPopularSort.frequent, mealType: 'breakfast'), [
        banana,
        apple,
      ]);
      expect(await ranked(FoodLogPopularSort.recent, mealType: 'breakfast'), [
        apple,
        banana,
      ]);
      expect(
        await ranked(FoodLogPopularSort.alphabetical, mealType: 'breakfast'),
        [apple, banana],
      );
      expect(
        await ranked(
          FoodLogPopularSort.reverseAlphabetical,
          mealType: 'breakfast',
          limit: 1,
        ),
        [banana],
      );
      expect(await ranked(FoodLogPopularSort.frequent, mealType: 'lunch'), [
        cherry,
      ]);
      expect(
        await ranked(FoodLogPopularSort.frequent, mealType: 'dinner'),
        isEmpty,
      );
      expect(await ranked(FoodLogPopularSort.recent), [
        cherry,
        removed,
        apple,
        banana,
      ]);
    },
  );
}
