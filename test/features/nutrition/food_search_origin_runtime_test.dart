import 'dart:async';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/unified_food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;
  late FoodRepository repository;

  setUp(() async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    repository = FoodRepository(database);
    await repository.getFoods();
  });
  tearDown(() async => database.close());

  test(
    'owner SQLite matches are emitted while the installed catalog waits',
    () async {
      await repository.addFood(
        name: 'Apple',
        arabicName: 'تفاح',
        category: 'fruit',
        servingSize: 100,
        servingUnit: 'g',
        calories: 52,
        protein: 0.3,
        carbs: 14,
        fats: 0.2,
      );
      final catalog = Completer<UnifiedFoodRepository?>();
      final opening = Completer<void>();
      final authority = FoodRuntimeSearchAuthority(
        repository,
        catalogResolver: () {
          opening.complete();
          return catalog.future;
        },
      );
      final results = StreamIterator<NutritionPreviewSearchResult>(
        authority.searchWithPreviewsProgressively('ت'),
      );
      addTearDown(() async {
        await results.cancel();
        if (!catalog.isCompleted) catalog.complete(null);
      });

      expect(
        await results.moveNext().timeout(const Duration(seconds: 5)),
        isTrue,
      );
      expect(results.current.source, FoodRuntimeSearchSource.localOnly);
      expect(results.current.rows.single.name, 'Apple');
      await opening.future.timeout(const Duration(seconds: 5));
      expect(catalog.isCompleted, isFalse);
    },
  );

  test(
    'retiring a selection rolls back the pending food cache write',
    () async {
      final catalog = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(catalog.close);
      final selected = (await catalog.findById('usda:2710838'))!;
      var checks = 0;
      await expectLater(
        repository.materializeUnifiedFood(
          selected,
          isCurrent: () => ++checks < 3,
        ),
        throwsStateError,
      );
      expect(checks, 3);
      expect(await repository.getFoods(), isEmpty);

      expect(
        (await repository.materializeUnifiedFood(selected)).uuid,
        selected.id,
      );
      expect((await repository.getFoods()).single.uuid, selected.id);
    },
  );
}
