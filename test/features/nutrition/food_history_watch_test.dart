import 'dart:async';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FoodRepository repository;
  late int original;
  late int added;

  setUp(() async {
    final database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: '11111111-1111-4111-8111-111111111111',
    );
    addTearDown(database.close);
    repository = FoodRepository(database);
    Future<int> food(String name) => repository.addFood(
      name: name,
      category: 'fruit',
      calories: 10,
      protein: 1,
      carbs: 1,
      fats: 1,
      servingSize: 100,
      servingUnit: 'g',
    );

    original = await food('Apple');
    added = await food('Pear');
  });

  test('favorites include changes made after the first snapshot', () async {
    await repository.setFavorite(original, true);
    final rows = StreamIterator(repository.watchFavorites());
    addTearDown(rows.cancel);

    expect(await rows.moveNext(), isTrue);
    expect(rows.current.map((food) => food.id), [original]);

    // The iterator pauses after each value. This write must still appear
    // without another mutation when the subscriber resumes.
    await repository.setFavorite(added, true);
    expect(await rows.moveNext().timeout(const Duration(seconds: 2)), isTrue);
    expect(rows.current.map((food) => food.id), [original, added]);
  });

  test('recent foods include changes made after the first snapshot', () async {
    await repository.recordRecent(original);
    final rows = StreamIterator(repository.watchRecent(limit: 2));
    addTearDown(rows.cancel);

    expect(await rows.moveNext(), isTrue);
    expect(rows.current.map((food) => food.id), [original]);

    await repository.recordRecent(added);
    expect(await rows.moveNext().timeout(const Duration(seconds: 2)), isTrue);
    expect(
      rows.current.map((food) => food.id),
      unorderedEquals([original, added]),
    );
  });
}
