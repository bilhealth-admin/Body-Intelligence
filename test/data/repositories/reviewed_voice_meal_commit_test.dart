import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;
  late MealRepository meals;
  late List<({int foodId, double quantity, bool quantityInGrams})> items;
  final date = DateTime(2026, 11, 27);
  const request = 'reviewed-diary-test-request';

  setUp(() async {
    database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'voice-review-repository-fixture',
    );
    meals = MealRepository(database);
    final foods = FoodRepository(database);
    final chicken = await foods.addFood(
      name: 'Chicken by weight',
      category: 'poultry',
      calories: 100,
      protein: 20,
      carbs: 0,
      fats: 3,
      servingSize: 100,
      servingUnit: 'g',
    );
    final bread = await foods.addFood(
      name: 'Bread loaf by piece',
      category: 'bread',
      calories: 200,
      protein: 8,
      carbs: 39,
      fats: 2,
      servingSize: 1,
      servingUnit: 'piece',
      source: 'label',
      verified: true,
    );
    items = [
      (foodId: chicken, quantity: 120, quantityInGrams: true),
      (foodId: bread, quantity: .5, quantityInGrams: false),
    ];
  });

  tearDown(() async => database.close());

  test(
    'confirmed mixed portions persist once across identical retries',
    () async {
      Future<int> save() => meals.addReviewedVoiceItemsAtomically(
        date: date,
        mealType: 'lunch',
        reviewRequestId: request,
        items: items,
        isCurrent: () => true,
      );
      final attempts = await Future.wait([save(), save()]);
      expect(attempts.toSet(), hasLength(1));
      expect(await save(), attempts.first);
      final rows = await database.select(database.mealItems).get();
      expect(rows, hasLength(2));
      expect(rows.map((row) => (row.quantity, row.servingUnitSnapshot)), [
        (120, 'g'),
        (.5, 'piece'),
      ]);
      expect(
        (await database.select(database.preferences).get()).where(
          (row) => row.key.startsWith('voiceMealCommitV1.'),
        ),
        hasLength(1),
      );
      await expectLater(
        meals.addReviewedVoiceItemsAtomically(
          date: date,
          mealType: 'lunch',
          reviewRequestId: request,
          items: [
            (foodId: items[0].foodId, quantity: 150, quantityInGrams: true),
            items[1],
          ],
          isCurrent: () => true,
        ),
        throwsStateError,
      );
      expect(await database.select(database.mealItems).get(), hasLength(2));
    },
  );

  test(
    'retiring the review during a batch rolls back meal and receipt',
    () async {
      var checks = 0;
      await expectLater(
        meals.addReviewedVoiceItemsAtomically(
          date: date,
          mealType: 'lunch',
          reviewRequestId: request,
          items: items,
          isCurrent: () => ++checks < 5,
        ),
        throwsStateError,
      );
      expect(checks, 5);
      expect(await database.select(database.mealItems).get(), isEmpty);
      expect(await database.select(database.meals).get(), isEmpty);
      expect(
        (await database.select(database.preferences).get()).where(
          (row) => row.key.startsWith('voiceMealCommitV1.'),
        ),
        isEmpty,
      );
      await meals.addReviewedVoiceItemsAtomically(
        date: date,
        mealType: 'lunch',
        reviewRequestId: request,
        items: items,
        isCurrent: () => true,
      );
      expect(await database.select(database.mealItems).get(), hasLength(2));
    },
  );

  test('an unavailable second food leaves no partial first food', () async {
    await expectLater(
      meals.addReviewedVoiceItemsAtomically(
        date: date,
        mealType: 'lunch',
        reviewRequestId: request,
        items: [
          items[0],
          (foodId: 9999999, quantity: .5, quantityInGrams: false),
        ],
        isCurrent: () => true,
      ),
      throwsStateError,
    );
    expect(await database.select(database.meals).get(), isEmpty);
    expect(await database.select(database.mealItems).get(), isEmpty);
    expect(
      (await database.select(database.preferences).get()).where(
        (row) => row.key.startsWith('voiceMealCommitV1.'),
      ),
      isEmpty,
    );
  });
}
