import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'pairs foods by distinct committed past meals on the same account',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final foods = FoodRepository(database);
      final meals = MealRepository(database);
      final chosenDay = DateTime(2026, 12, 3);

      Future<int> createFood(String name) => foods.addFood(
        name: name,
        category: 'QA pairing',
        calories: 100,
        protein: 2,
        carbs: 18,
        fats: 1,
        servingSize: 100,
        servingUnit: 'g',
      );

      final chosen = await createFood('Chosen');
      final frequent = await createFood('Frequent');
      final second = await createFood('Second');
      final oneOff = await createFood('Only one meal, repeated lines');
      final removed = await createFood('Removed pairing');
      final currentOrFuture = await createFood('Not from this history');

      Future<List<MealItem>> record(int day, List<int> ids) async => [
        for (final id in ids)
          await meals.addReviewedFoodAtomically(
            date: DateTime(2026, 12, day),
            mealType: 'breakfast',
            foodId: id,
            quantity: 100,
            quantityInGrams: true,
          ),
      ];

      final deletion = await record(-2, [chosen, frequent, removed]);
      await record(-1, [chosen, frequent, second, removed]);
      await record(1, [chosen, oneOff, oneOff]);
      await record(2, [chosen, frequent, second]);
      await record(3, [chosen, currentOrFuture]);
      await record(4, [chosen, currentOrFuture]);
      await meals.deleteMealItem(deletion.last.id);

      final result = await meals.frequentFoodsPairedWith(
        foodId: chosen,
        beforeDay: chosenDay,
      );
      expect(result.map((food) => food.id), [frequent, second]);
      expect(
        await meals.frequentFoodsPairedWith(
          foodId: oneOff,
          beforeDay: chosenDay,
        ),
        isEmpty,
      );
    },
  );
}
