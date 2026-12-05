import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/catalog_food_preview.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_presentation_localizer.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_rice_identity.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

class _SelectRecorder implements Database {
  _SelectRecorder(this._database);

  final Database _database;
  final queries = <({String sql, List<Object?> parameters})>[];

  @override
  ResultSet select(String sql, [List<Object?> parameters = const []]) {
    queries.add((sql: sql, parameters: parameters));
    return _database.select(sql, parameters);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'bundled food hydration retains known saturated fat and real zero',
    () async {
      final database = sqlite3.open(
        'assets/catalogs/bil_food_core.sqlite',
        mode: OpenMode.readOnly,
      );
      addTearDown(database.close);
      final repository = UsdaCoreCatalogRepository.fromDatabase(database);
      addTearDown(repository.close);
      for (final match in [
        'sat_fat_g = 0',
        'sat_fat_g > 0',
        'sat_fat_g IS NULL',
      ]) {
        final row = database
            .select(
              'SELECT fdc_id,sat_fat_g FROM foods WHERE $match '
              'AND energy_kcal > 0 AND carbs_g >= 0 ORDER BY fdc_id LIMIT 1',
            )
            .single;
        final hydrated = await repository.findById('usda:${row['fdc_id']}');
        expect(hydrated, isNotNull);
        expect(
          hydrated?.knownValue(FoodNutrient.saturatedFat),
          row['sat_fat_g'],
        );
      }
    },
  );

  test(
    'USDA previews retain full browse and Arabic alias search order',
    () async {
      final repository = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(repository.close);
      final CatalogFoodPreviewRepository catalog = repository;
      expect(await catalog.searchPreviews('apple', limit: 0), isEmpty);
      for (final query in ['', 'apple', 'أرز جاف', 'حليب كامل الدسم']) {
        final previews = await catalog.searchPreviews(query, limit: 12);
        final full = await catalog.searchUnified(query, limit: 12);
        expect(previews, isNotEmpty, reason: query);
        expect(
          previews.map((preview) => preview.id),
          full.map((hit) => hit.food.id),
        );
        for (var i = 0; i < previews.length; i++) {
          final preview = previews[i];
          final hit = full[i];
          final food = hit.food;
          expect(preview.score, hit.score);
          expect(preview.reasons, hit.reasons);
          expect(preview.name, food.name);
          expect(preview.arabicName, food.arabicName);
          expect(preview.category, food.category);
          expect(preview.keywords, food.keywords);
          expect(preview.barcode, food.barcode);
          expect(preview.source, food.source);
          expect(preview.sourceLabel, food.sourceLabel);
          expect(preview.verified, food.verified);
          expect(preview.calories, food.knownValue(FoodNutrient.calories));
          expect(preview.protein, food.knownValue(FoodNutrient.protein));
          expect(
            preview.carbohydrates,
            food.knownValue(FoodNutrient.carbohydrates),
          );
          expect(preview.fat, food.knownValue(FoodNutrient.fat));
          expect((preview.serving.amount, preview.serving.unit), (100, 'g'));
        }
      }
    },
  );

  test(
    'negative USDA carbohydrate stays raw and out of diary search',
    () async {
      final raw = sqlite3.open(
        'assets/catalogs/bil_food_core.sqlite',
        mode: OpenMode.readOnly,
      );
      addTearDown(raw.close);
      final catalog = UsdaCoreCatalogRepository.fromDatabase(raw);
      addTearDown(catalog.close);
      final rows = raw.select(
        'SELECT fdc_id, source_dataset, energy_kcal, carbs_g FROM foods '
        'WHERE carbs_g < 0 ORDER BY fdc_id',
      );
      expect(rows, hasLength(10));
      for (final row in rows) {
        expect(row['source_dataset'], 'foundation');
        final food = (await catalog.findById('usda:${row['fdc_id']}'))!;
        expect(food.knownValue(FoodNutrient.calories), row['energy_kcal']);
        expect(food.knownValue(FoodNutrient.carbohydrates), isNull);
        expect(food.verified, isFalse);
        final previews = await catalog.searchPreviews(food.name);
        expect(previews.map((p) => p.id), isNot(contains(food.id)));
      }
      final browse = await catalog.searchPreviews('', limit: 30);
      expect(browse, hasLength(30));
      for (final row in browse) {
        expect(
          [row.calories, row.protein, row.carbohydrates, row.fat],
          everyElement(
            isA<double>().having((n) => n >= 0, 'nonnegative', true),
          ),
        );
      }
      final zero = (await catalog.findById('usda:333374'))!;
      expect(zero.knownValue(FoodNutrient.carbohydrates), 0);
      expect(zero.verified, isTrue);
      expect(
        (await catalog.searchUnified(zero.name)).map((hit) => hit.food.id),
        contains(zero.id),
      );
    },
  );

  test(
    'catalog review preserves a previously logged carbohydrate snapshot',
    () async {
      final catalog = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(catalog.close);
      final revised = (await catalog.findById('usda:2727571'))!;
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final foods = FoodRepository(database);
      final meals = MealRepository(database);
      // Seed a prior complete catalog basis to exercise a real refresh by FDC ID.
      final prior = await foods.addFood(
        uuid: revised.id,
        name: revised.name,
        category: 'foundation',
        calories: 150,
        protein: 20,
        carbs: 4,
        fats: 6,
        source: revised.sourceLabel,
        isCustom: false,
        verified: true,
      );
      final meal = await meals.createMeal(
        date: DateTime(2026, 10, 18),
        name: 'lunch',
        type: 'lunch',
      );
      await meals.addMealItem(
        mealId: meal,
        foodId: prior,
        quantity: 50,
        quantityInGrams: true,
      );
      final before = await database.select(database.mealItems).getSingle();
      expect(
        MealFoodEvidence.read(before).value(TrackedNutrient.carbohydrates),
        2,
      );
      final refreshed = await foods.materializeUnifiedFood(revised);
      expect(refreshed.id, prior);
      expect(refreshed.verified, isFalse);
      expect(
        UnifiedFood.evidenceFromMask(
          refreshed.nutrientEvidenceMask,
          FoodNutrient.carbohydrates,
        ),
        isFalse,
      );
      final after = await database.select(database.mealItems).getSingle();
      expect(after, before);
    },
  );

  test(
    'a USDA preview ID hydrates full evidence after reopening its catalog',
    () async {
      const asset = 'assets/catalogs/bil_food_core.sqlite';
      final database = sqlite3.open(asset, mode: OpenMode.readOnly);
      final recorder = _SelectRecorder(database);
      final catalog = UsdaCoreCatalogRepository.fromDatabase(recorder);
      late CatalogFoodPreview selected;
      try {
        recorder.queries.clear();
        final previews = await catalog.searchPreviews(
          'rice red unenriched dry raw',
          limit: 8,
        );
        selected = previews.singleWhere((row) => row.id == 'usda:2710838');
        expect(selected.name, 'Rice, red, unenriched, dry, raw');
        expect(selected.calories, 369.828);
        expect(recorder.queries, hasLength(2));
        expect(recorder.queries.first.sql, contains('FROM search_alias'));
        final search = recorder.queries.last;
        expect(search.sql, contains('food_fts MATCH ?'));
        expect(search.sql, isNot(contains('SELECT *')));
        expect(search.sql, isNot(contains('magnesium_mg')));
        final plan = database
            .select('EXPLAIN QUERY PLAN ${search.sql}', search.parameters)
            .map((row) => row['detail'] as String);
        expect(plan, contains(contains('food_fts VIRTUAL TABLE INDEX')));
        expect(plan, contains(contains('idx_foods_fdc_id')));
      } finally {
        catalog.close();
        database.close();
      }
      final reopened = UsdaCoreCatalogRepository.open(asset);
      addTearDown(reopened.close);
      final food = (await reopened.findById(selected.id))!;
      expect(food.id, selected.id);
      expect(food.name, selected.name);
      expect(food.sourceLabel, selected.sourceLabel);
      expect(food.knownValue(FoodNutrient.magnesium), 125.5);
    },
  );

  test(
    'official survey food keeps its nutrients and documented cup when logged',
    () async {
      final catalog = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(catalog.close);
      final food = (await catalog.findById('usda:2709784'))!;
      expect(food.name, 'Cucumber, raw');
      expect(food.sourceLabel, 'USDA FoodData Central — fndds');
      expect(food.knownValue(FoodNutrient.calories), 16);
      expect(food.knownValue(FoodNutrient.protein), 0.62);
      expect(food.knownValue(FoodNutrient.carbohydrates), 2.95);
      expect(food.knownValue(FoodNutrient.fat), 0.18);
      expect(food.knownValue(FoodNutrient.iron), 0);

      final cup = catalog.findDocumentedCupServing(
        foodId: food.id,
        foodName: food.name,
        foodSource: food.sourceLabel,
      )!;
      expect(cup.catalogVersion, 'usda-core-2026-04-v3-fndds');
      expect(
        (cup.measure.amount, cup.measure.unit, cup.measure.grams),
        (1, 'cup', 120),
      );

      final incomplete = (await catalog.findById('usda:2705383'))!;
      expect(incomplete.knownValue(FoodNutrient.calories), isNull);
      expect(incomplete.knownValue(FoodNutrient.protein), isNull);
      expect(incomplete.verified, isFalse);

      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final foods = FoodRepository(database);
      final meals = MealRepository(database);
      final local = await foods.materializeUnifiedFood(food);
      final mealId = await meals.createMeal(
        date: DateTime(2026, 11, 29),
        name: 'lunch',
        type: 'lunch',
      );
      await meals.addMealItem(
        mealId: mealId,
        foodId: local.id,
        quantity: cup.measure.grams,
        quantityInGrams: true,
      );
      final item = await (database.select(
        database.mealItems,
      )..where((row) => row.mealId.equals(mealId))).getSingle();
      expect(item.calories, closeTo(19.2, 0.001));
      final evidence = MealFoodEvidence.read(item);
      expect(evidence.value(TrackedNutrient.protein), closeTo(0.744, 0.001));
      expect(
        evidence.value(TrackedNutrient.carbohydrates),
        closeTo(3.54, 0.001),
      );
      expect(evidence.value(TrackedNutrient.fat), closeTo(0.216, 0.001));
    },
  );

  test(
    'official magnesium survives catalog, local food and gram-scaled meal evidence',
    () async {
      final catalog = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(catalog.close);
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final foods = FoodRepository(database);
      final meals = MealRepository(database);
      final mealId = await meals.createMeal(
        date: DateTime(2026, 10, 18),
        name: 'breakfast',
        type: 'breakfast',
      );
      for (final (id, magnesium) in [
        (170457, 11.0),
        (168898, 112.0),
        (171477, 29.0),
      ]) {
        final source = (await catalog.findById('usda:$id'))!;
        expect(source.knownValue(FoodNutrient.magnesium), magnesium);
        final local = await foods.materializeUnifiedFood(source);
        expect(local.magnesium, magnesium);
        expect(
          UnifiedFood.evidenceFromMask(
            local.nutrientEvidenceMask,
            FoodNutrient.magnesium,
          ),
          isTrue,
        );
        await meals.addMealItem(
          mealId: mealId,
          foodId: local.id,
          quantity: 200,
          quantityInGrams: true,
        );
      }
      final items = await (database.select(
        database.mealItems,
      )..where((row) => row.mealId.equals(mealId))).get();
      expect(items, hasLength(3));
      expect(items.map((item) => item.calories), [36.0, 726.0, 330.0]);
      expect(
        items.map(
          (item) =>
              MealFoodEvidence.read(item).value(TrackedNutrient.magnesium),
        ),
        [22.0, 224.0, 58.0],
      );
    },
  );

  test(
    'bundled USDA core opens and returns attributed search results',
    () async {
      final repository = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(repository.close);

      final hits = await repository.searchUnified('apple', limit: 10);

      expect(hits, isNotEmpty);
      expect(hits.first.food.id, startsWith('usda:'));
      expect(hits.first.food.sourceLabel, startsWith('USDA FoodData Central'));
      expect(hits.first.food.verified, isTrue);
    },
  );

  test(
    'everyday search prefers a diary-usable complete nutrient row',
    () async {
      final repository = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(repository.close);

      final hits = await repository.searchUnified('egg', limit: 10);

      expect(hits, isNotEmpty);
      final first = hits.first.food;
      expect(first.nutrient(FoodNutrient.calories).isKnown, isTrue);
      expect(first.nutrient(FoodNutrient.calories).value, greaterThan(0));
      expect(first.nutrient(FoodNutrient.protein).isKnown, isTrue);
      expect(first.nutrient(FoodNutrient.carbohydrates).isKnown, isTrue);
      expect(first.nutrient(FoodNutrient.fat).isKnown, isTrue);
    },
  );

  test('bundled core advertises its immutable offline contract', () {
    final repository = UsdaCoreCatalogRepository.open(
      'assets/catalogs/bil_food_core.sqlite',
    );
    addTearDown(repository.close);

    expect(repository.metadata['catalog_role'], 'offline_core');
    expect(repository.metadata['excluded_sources'], 'branded');
    expect(
      repository.metadata['online_enrichment'],
      'USDA FoodData Central + Open Food Facts',
    );
  });

  test(
    'Arabic leaf preparation selects the corresponding real USDA record',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final authority = FoodRuntimeSearchAuthority(
        FoodRepository(database),
        catalogResolver: () async => UsdaCoreCatalogRepository.open(
          'assets/catalogs/bil_food_core.sqlite',
        ),
      );
      final raw = await authority.searchDetailed(
        'أوراق الجوت النيئة',
        includeNetwork: false,
        includeCommunity: false,
        limit: 8,
      );
      expect(raw.foods.map((food) => food.uuid), ['usda:168419']);
      expect(raw.foods.single.arabicName, 'أوراق ملوخية نيئة');
      expect(raw.foods.single.calories, 34);
      final boiled = await authority.searchDetailed(
        'الجوت مسلوق',
        includeNetwork: false,
        includeCommunity: false,
        limit: 8,
      );
      expect(boiled.foods.map((food) => food.uuid), contains('usda:168420'));
      expect(
        boiled.foods.map((food) => food.uuid),
        isNot(contains('usda:168419')),
      );
      final noSalt = boiled.foods.singleWhere(
        (food) => food.uuid == 'usda:168420',
      );
      expect(noSalt.arabicName, 'أوراق ملوخية مسلوقة ومصفّاة دون ملح');
      expect(noSalt.calories, 37);
      expect(noSalt.servingUnit, 'g');
      expect(noSalt.servingSize, 100);
    },
  );

  test('runtime search authority materializes a real USDA result', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final authority = FoodRuntimeSearchAuthority(
      FoodRepository(database),
      catalogResolver: () async => UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      ),
    );

    final result = await authority.searchDetailed('apple', limit: 5);

    expect(result.source, FoodRuntimeSearchSource.catalogAndLocal);
    expect(result.foods, isNotEmpty);
    final food = result.foods.first;
    expect(food.uuid, startsWith('usda:'));
    expect(food.source, startsWith('USDA FoodData Central'));
    expect(food.verified, isTrue);
    expect(food.isCustom, isFalse);
    expect(food.calories, greaterThan(0));
    expect(food.protein, greaterThanOrEqualTo(0));
    expect(food.carbs, greaterThanOrEqualTo(0));
    expect(food.fats, greaterThanOrEqualTo(0));
    expect(food.sodium, greaterThanOrEqualTo(0));
    expect(food.potassium, greaterThanOrEqualTo(0));
    for (final nutrient in const <FoodNutrient>[
      FoodNutrient.calories,
      FoodNutrient.protein,
      FoodNutrient.carbohydrates,
      FoodNutrient.fat,
      FoodNutrient.sodium,
      FoodNutrient.potassium,
    ]) {
      expect(
        UnifiedFood.evidenceFromMask(food.nutrientEvidenceMask, nutrient),
        isTrue,
        reason: nutrient.name,
      );
    }
  });

  test(
    'nutrientless USDA components are not verified search candidates',
    () async {
      final repository = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(repository.close);

      final hits = await repository.searchUnified('apple', limit: 250);
      expect(hits, isNotEmpty);
      expect(hits.map((hit) => hit.food.id), isNot(contains('usda:1105782')));
      expect(
        hits.every(
          (hit) => const <FoodNutrient>[
            FoodNutrient.calories,
            FoodNutrient.protein,
            FoodNutrient.carbohydrates,
            FoodNutrient.fat,
          ].every(hit.food.hasEvidence),
        ),
        isTrue,
      );

      final component = await repository.findById('usda:1105782');
      expect(component, isNotNull);
      expect(component!.name, 'APPLES, FUJI');
      expect(component.nutrients, isEmpty);
      expect(component.verified, isFalse);
    },
  );

  test('real bundled catalog resolves supported writing systems', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final authority = FoodRuntimeSearchAuthority(
      FoodRepository(database),
      catalogResolver: () async => UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      ),
    );

    for (final query in ['яблоко', 'りんご', '苹果', 'सेब', 'تفاح']) {
      final result = await authority.searchDetailed(query, limit: 3);
      expect(result.foods, isNotEmpty, reason: query);
      expect(
        result.foods.any((food) => food.name.toLowerCase().contains('apple')),
        isTrue,
        reason: query,
      );
    }
  });

  test('Arabic watermelon query reaches the bundled USDA food row', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final authority = FoodRuntimeSearchAuthority(
      FoodRepository(database),
      catalogResolver: () async => UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      ),
    );

    final result = await authority.searchDetailed('بطيخ', limit: 5);

    expect(result.foods, isNotEmpty);
    expect(
      result.foods.any(
        (food) => food.name.toLowerCase().contains('watermelon'),
      ),
      isTrue,
    );
  });

  test(
    'packaged rice crackers keep their ID, serving and Arabic label',
    () async {
      final catalog = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(catalog.close);

      for (final query in ['rice crackers', 'مقرمشات الأرز']) {
        final previews = await catalog.searchPreviews(query, limit: 20);
        final crackers = previews.singleWhere((row) => row.id == 'usda:173161');
        expect(crackers.name, 'Rice crackers', reason: query);
        expect(crackers.arabicName, 'مقرمشات الأرز');
        expect(crackers.calories, 416);
        expect(crackers.serving.grams, 100);
        final hydrated = await catalog.findById(crackers.id);
        expect(hydrated?.id, crackers.id);
        expect(hydrated?.name, crackers.name);
        expect(hydrated?.arabicName, crackers.arabicName);
        expect(hydrated?.knownValue(FoodNutrient.calories), crackers.calories);
      }

      for (final id in ['usda:169704', 'usda:2708403', 'usda:2708408']) {
        final grain = (await catalog.findById(id))!;
        expect(FoodRiceIdentity.fromName(grain.name), FoodRiceIdentity.grain);
        expect(
          FoodPresentationLocalizer.hasSafeSearchDisplayName(
            name: grain.name,
            arabicName: grain.arabicName,
            localeTag: 'ar',
          ),
          isTrue,
        );
      }

      final generic = await catalog.searchPreviews('رز', limit: 30);
      final grain = generic.firstWhere((row) => row.id == 'usda:2512381');
      final crackers = (await catalog.searchPreviews(
        'rice crackers',
        limit: 20,
      )).singleWhere((row) => row.id == 'usda:173161');
      final incoming = CatalogNutritionPickerRow(crackers);
      final retained = CatalogNutritionPickerRow(grain);

      // A retained grain still beats a newly arrived cracker before the display
      // limit. An explicit cracker query preserves the incoming result order.
      expect(
        mergeRetainedNutritionPreviewRows(
          [incoming],
          [retained, incoming],
          limit: 1,
          query: 'رز',
        ).single.id,
        'usda:2512381',
      );
      expect(
        mergeRetainedNutritionPreviewRows(
          [incoming],
          [retained],
          limit: 1,
          query: 'rice crackers',
        ).single.id,
        'usda:173161',
      );
    },
  );

  test('Arabic compound query still finds an authored food concept', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final authority = FoodRuntimeSearchAuthority(
      FoodRepository(database),
      catalogResolver: () async => UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      ),
    );

    final result = await authority.searchDetailed('بطيخ الكيوي', limit: 5);

    expect(
      result.foods.any(
        (food) => food.name.toLowerCase().contains('watermelon'),
      ),
      isTrue,
    );
  });

  test(
    'bundled core does not return parts or neighbours as named dishes',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final authority = FoodRuntimeSearchAuthority(
        FoodRepository(database),
        catalogResolver: () async => UsdaCoreCatalogRepository.open(
          'assets/catalogs/bil_food_core.sqlite',
        ),
      );
      for (final query in [
        'ساندويش شاورما دجاج',
        'ساندويش شاورما لحم',
        'خبز بلدي مصري',
        'فول مدمس',
        'جريش',
        'قرصان',
        'أرز كبسة مطبوخ',
      ]) {
        final result = await authority.searchDetailed(
          query,
          limit: 20,
          includeNetwork: false,
          includeCommunity: false,
        );
        expect(result.catalogUsed, isTrue, reason: query);
        expect(result.degraded, isFalse, reason: query);
        expect(result.foods, isEmpty, reason: query);
      }
      expect(await database.select(database.foods).get(), isEmpty);
    },
  );

  test(
    'bundled Arabic cucumber and okra preserve spelling and prefixes',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final authority = FoodRuntimeSearchAuthority(
        FoodRepository(database),
        catalogResolver: () async => UsdaCoreCatalogRepository.open(
          'assets/catalogs/bil_food_core.sqlite',
        ),
      );
      for (final (query, identity) in [
        ('خي', 'cucumber'),
        ('خيا', 'cucumber'),
        ('خيار', 'cucumber'),
        ('بام', 'okra'),
        ('بامي', 'okra'),
        ('باميه', 'okra'),
        ('بامية', 'okra'),
        ('طعمية', 'falafel'),
      ]) {
        final result = await authority.searchDetailed(
          query,
          limit: 20,
          includeNetwork: false,
          includeCommunity: false,
        );
        expect(
          result.foods.any(
            (food) => food.name.toLowerCase().contains(identity),
          ),
          isTrue,
          reason: query,
        );
      }
    },
  );

  test('bundled banana prefixes keep fruit separate from pepper', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final authority = FoodRuntimeSearchAuthority(
      FoodRepository(database),
      catalogResolver: () async => UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      ),
    );

    for (final query in const ['م', 'مو', 'موز', 'banana']) {
      final result = await authority.searchDetailed(
        query,
        limit: 30,
        includeNetwork: false,
        includeCommunity: false,
      );
      expect(result.catalogUsed, isTrue, reason: query);
      final ids = result.foods.map((food) => food.uuid);
      expect(ids, contains('usda:173944'), reason: query);
      expect(ids, isNot(contains('usda:169394')), reason: query);
    }

    final pepper = await authority.searchDetailed(
      'pepper banana',
      limit: 30,
      includeNetwork: false,
      includeCommunity: false,
    );
    expect(pepper.catalogUsed, isTrue);
    expect(pepper.foods.map((food) => food.uuid), contains('usda:169394'));
  });

  test(
    'real catalog never collapses duck rows to one lossy Arabic word',
    () async {
      final repository = UsdaCoreCatalogRepository.open(
        'assets/catalogs/bil_food_core.sqlite',
      );
      addTearDown(repository.close);

      final hits = await repository.searchUnified('duck', limit: 20);

      expect(hits, isNotEmpty);
      expect(hits.map((hit) => hit.food.arabicName), isNot(contains('بط')));
    },
  );
}
