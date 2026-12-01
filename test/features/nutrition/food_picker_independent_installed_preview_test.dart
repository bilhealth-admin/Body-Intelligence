import 'dart:async';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _corePath = 'assets/catalogs/bil_food_core.sqlite';
const _timeout = Duration(seconds: 10);

void main() {
  late AppDatabase database;
  late _SlowOwnerRecovery owner;

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    owner = _SlowOwnerRecovery(database);
  });

  tearDown(() async {
    owner.resume();
    await database.close();
  });

  for (final query in ['cuc', 'خي']) {
    test('bundled previews precede owner recovery for $query', () async {
      final foodId = await owner.addFood(
        name: 'Cucumber',
        arabicName: 'خيار',
        category: 'vegetable',
        calories: 15,
        protein: .7,
        carbs: 3.6,
        fats: .1,
        servingSize: 100,
        servingUnit: 'g',
      );
      final catalog = UsdaCoreCatalogRepository.open(_corePath);
      addTearDown(catalog.close);
      var opens = 0;
      final authority = FoodRuntimeSearchAuthority(
        owner,
        requireDeferredPickerDetails: true,
        catalogResolver: () async {
          opens++;
          return catalog;
        },
      );
      final result = StreamIterator(
        authority.searchWithPreviewsProgressively(
          query,
          limit: 50,
          remoteDebounce: const Duration(minutes: 1),
        ),
      );
      addTearDown(result.cancel);

      final first = result.moveNext().timeout(_timeout);
      await owner.scanStarted.future.timeout(_timeout);
      expect(await first, isTrue);
      expect(result.current.source, FoodRuntimeSearchSource.catalogAndLocal);
      expect(result.current.rows, isNotEmpty);
      expect(
        result.current.rows,
        everyElement(isA<CatalogNutritionPickerRow>()),
      );
      final firstIds = result.current.rows.map((row) => row.id).toSet();
      expect(owner.canResume.isCompleted, isFalse);

      // The sole search handle can already close; previews carry their origin.
      await expectLater(catalog.searchPreviews(query), throwsStateError);
      owner.resume();
      expect(await result.moveNext().timeout(_timeout), isTrue);
      expect(
        result.current.rows.whereType<SavedNutritionPickerRow>().map(
          (row) => row.food.id,
        ),
        [foodId],
      );
      expect(
        result.current.rows.whereType<CatalogNutritionPickerRow>().map(
          (row) => row.id,
        ),
        anyElement(isIn(firstIds)),
      );
      expect(opens, 1);
      expect((await owner.getFoods()).map((food) => food.id), [foodId]);
    });
  }

  test(
    'retiring a query closes a catalog that finishes opening later',
    () async {
      final pendingCatalog = Completer<UsdaCoreCatalogRepository>();
      final opening = Completer<void>();
      final authority = FoodRuntimeSearchAuthority(
        owner,
        requireDeferredPickerDetails: true,
        catalogResolver: () {
          opening.complete();
          return pendingCatalog.future;
        },
      );
      final received = <NutritionPreviewSearchResult>[];
      final subscription = authority
          .searchWithPreviewsProgressively('cuc')
          .listen(received.add);
      addTearDown(subscription.cancel);
      await opening.future.timeout(_timeout);
      await owner.scanStarted.future.timeout(_timeout);

      await subscription.cancel();
      final catalog = UsdaCoreCatalogRepository.open(_corePath);
      addTearDown(catalog.close);
      pendingCatalog.complete(catalog);
      owner.resume();
      await Future<void>.delayed(Duration.zero);
      await expectLater(catalog.searchPreviews('cuc'), throwsStateError);
      expect(received, isEmpty);
    },
  );
}

class _SlowOwnerRecovery extends FoodRepository {
  _SlowOwnerRecovery(AppDatabase database) : super(database);

  final scanStarted = Completer<void>();
  final canResume = Completer<void>();

  @override
  Future<List<Food>> search(String query, {int limit = 50}) async => const [];

  @override
  Future<List<Food>> getFoods() async {
    if (!scanStarted.isCompleted) scanStarted.complete();
    await canResume.future;
    return super.getFoods();
  }

  void resume() {
    if (!canResume.isCompleted) canResume.complete();
  }
}
