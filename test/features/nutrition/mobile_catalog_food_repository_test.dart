import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:body_intelligence_log/features/nutrition/domain/serving_measure.dart';

import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/composite_food_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/mobile_catalog_food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/offline_barcode_resolver.dart';

class _SelectRecorder implements Database {
  _SelectRecorder(this.database);

  final Database database;
  final queries = <String>[];

  @override
  ResultSet select(String sql, [List<Object?> parameters = const []]) {
    queries.add(sql);
    return database.select(sql, parameters);
  }

  @override
  void createFunction({
    required String functionName,
    required ScalarFunction function,
    AllowedArgumentCount argumentCount = const AllowedArgumentCount.any(),
    bool deterministic = false,
    bool directOnly = true,
    bool subtype = false,
  }) => database.createFunction(
    functionName: functionName,
    function: function,
    argumentCount: argumentCount,
    deterministic: deterministic,
    directOnly: directOnly,
    subtype: subtype,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Database database;
  late MobileCatalogFoodRepository repository;
  const catalogSchema = '''
      CREATE TABLE catalog_metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE food(bil_food_id TEXT PRIMARY KEY, food_kind TEXT NOT NULL, name_en TEXT, name_ar TEXT, normalized_name TEXT, quality_score REAL NOT NULL, market_code TEXT, updated_at TEXT NOT NULL);
      CREATE TABLE alias(alias_id INTEGER PRIMARY KEY AUTOINCREMENT, bil_food_id TEXT NOT NULL, language TEXT NOT NULL, name TEXT NOT NULL, normalized_name TEXT NOT NULL, name_type TEXT NOT NULL);
      CREATE TABLE nutrient(bil_food_id TEXT NOT NULL, bil_nutrient_id TEXT NOT NULL, amount REAL NOT NULL, unit TEXT NOT NULL, basis TEXT NOT NULL, confidence REAL NOT NULL);
      CREATE TABLE portion(portion_id INTEGER PRIMARY KEY, bil_food_id TEXT NOT NULL, amount REAL NOT NULL, unit_code TEXT NOT NULL, gram_weight REAL, description_en TEXT, description_ar TEXT, confidence REAL NOT NULL);
      CREATE TABLE barcode(normalized_gtin TEXT NOT NULL, bil_food_id TEXT NOT NULL, market_code TEXT, confidence REAL NOT NULL);
      CREATE VIRTUAL TABLE food_fts USING fts5(bil_food_id UNINDEXED, name_en, name_ar, aliases, tokenize='unicode61 remove_diacritics 2');
  ''';

  setUp(() {
    database = sqlite3.openInMemory()..execute(catalogSchema);
    database.execute('''
      INSERT INTO catalog_metadata VALUES('profile', '{"profile_id":"core-eg"}');
      INSERT INTO food VALUES('bil-food-1','generic','Milk','حليب','milk',98,'EG','2026-07-27T00:00:00Z');
      INSERT INTO alias(bil_food_id,language,name,normalized_name,name_type) VALUES('bil-food-1','en','Skimmed milk','skimmed milk','alias');
      INSERT INTO nutrient VALUES('bil-food-1','protein',10,'g','100g',0.95);
      INSERT INTO nutrient VALUES('bil-food-1','usda:1008',42,'KCAL','per_100g',0.98);
      INSERT INTO nutrient VALUES('bil-food-1','usda:1003',3.4,'G','per_100g',0.98);
      INSERT INTO nutrient VALUES('bil-food-1','usda:1004',1,'G','per_100g',0.98);
      INSERT INTO nutrient VALUES('bil-food-1','usda:1005',5,'G','per_100g',0.98);
      INSERT INTO nutrient VALUES('bil-food-1','usda:1079',0.2,'G','per_100g',0.98);
      INSERT INTO nutrient VALUES('bil-food-1','usda:1093',44,'MG','per_100g',0.98);
      INSERT INTO nutrient VALUES('bil-food-1','usda:1092',150,'MG','per_100g',0.98);
      INSERT INTO portion VALUES(1,'bil-food-1',1,'cup',240,'cup',NULL,0.9);
      INSERT INTO barcode VALUES('6221234567891','bil-food-1','EG',0.95);
      INSERT INTO food_fts(bil_food_id,name_en,name_ar,aliases) VALUES('bil-food-1','Milk','حليب','Skimmed milk');
    ''');
    repository = MobileCatalogFoodRepository.fromDatabase(database);
  });

  tearDown(() {
    repository.close();
    database.close();
  });

  test(
    'compact mobile search matches legacy rows and defers extra nutrients',
    () async {
      final recorder = _SelectRecorder(database);
      final compact = MobileCatalogFoodRepository.fromDatabase(recorder);
      addTearDown(compact.close);
      database.execute(
        "INSERT INTO nutrient VALUES('bil-food-1','USDA::1090',17,'MG','per_100g',0.99)",
      );
      database.execute(
        "INSERT INTO nutrient VALUES('bil-food-1','usda:1008',999,'KCAL','per_serving',0.99)",
      );
      for (final query in ['', 'milk', 'حلي']) {
        final expected = (await repository.searchUnified(query)).single;
        recorder.queries.clear();
        final preview = (await compact.searchPreviews(query)).single;
        expect(recorder.queries, hasLength(4));
        expect(recorder.queries, everyElement(isNot(contains('SELECT *'))));
        expect(
          recorder.queries.where((sql) => sql.contains('FROM nutrient')).single,
          contains('bil_is_preview_nutrient'),
        );
        final food = expected.food;
        expect(preview.id, food.id);
        expect(preview.name, food.name);
        expect(preview.arabicName, food.arabicName);
        expect(preview.keywords, food.keywords);
        expect(preview.barcode, food.barcode);
        expect(preview.score, expected.score);
        expect(preview.reasons, expected.reasons);
        expect(preview.calories, food.knownValue(FoodNutrient.calories));
        expect(preview.protein, food.knownValue(FoodNutrient.protein));
        expect(
          preview.carbohydrates,
          food.knownValue(FoodNutrient.carbohydrates),
        );
        expect(preview.fat, food.knownValue(FoodNutrient.fat));
        expect(preview.serving.grams, 100);
        expect(await repository.hydratePreview(preview), isNull);
        final hydrated = await compact.hydratePreview(preview);
        expect(hydrated?.knownValue(FoodNutrient.magnesium), 17);
      }
    },
  );

  test(
    'USDA calories use the same priority in previews and the saved food',
    () async {
      final initial = (await repository.searchPreviews('milk')).single;
      final before = await repository.hydratePreview(initial);
      expect(before?.knownValue(FoodNutrient.saturatedFat), isNull);
      database.execute('''
        INSERT INTO nutrient VALUES('bil-food-1','USDA::2048',40,'KCAL','per_100g',0.8);
        INSERT INTO nutrient VALUES('bil-food-1','usda:2047',44,'KCAL','per_100g',0.96);
        INSERT INTO nutrient VALUES('bil-food-1','usda:1258',0,'G','per_100g',0.98);
        INSERT INTO nutrient VALUES('bil-food-1','usda:2048',999,'KCAL','per_serving',0.99);
      ''');
      Future<void> expectCalories(double amount) async {
        final preview = (await repository.searchPreviews('milk')).single;
        expect(preview.calories, amount);
        final full = await repository.hydratePreview(preview);
        expect(full?.knownValue(FoodNutrient.calories), amount);
        expect(full?.knownValue(FoodNutrient.saturatedFat), 0);
      }

      await expectCalories(40);
      database.execute(
        "UPDATE nutrient SET amount=-1 WHERE bil_nutrient_id='USDA::2048'",
      );
      await expectCalories(44);
      database.execute(
        "UPDATE nutrient SET unit='KJ' WHERE bil_nutrient_id='usda:2047'",
      );
      await expectCalories(42);
    },
  );

  test(
    'a composite preview survives reopen and never crosses pack IDs',
    () async {
      final root = Directory.systemTemp.createTempSync('bil-catalog-origin-');
      addTearDown(() => root.deleteSync(recursive: true));

      File buildPack(
        String pack, {
        required String name,
        required int kcal,
        required String code,
      }) {
        final file = File('${root.path}/$pack.sqlite');
        database.execute('VACUUM INTO ?', [file.path]);
        final draft = sqlite3.open(file.path);
        try {
          draft.execute(
            "UPDATE food SET name_en = ? WHERE bil_food_id = 'bil-food-1'",
            [name],
          );
          draft.execute(
            "UPDATE food_fts SET name_en = ? WHERE bil_food_id = 'bil-food-1'",
            [name],
          );
          draft.execute("UPDATE barcode SET normalized_gtin = ?", [code]);
          draft.execute(
            "UPDATE nutrient SET amount = ? WHERE bil_nutrient_id = 'usda:1008'",
            [kcal],
          );
        } finally {
          draft.close();
        }
        return file;
      }

      final first = buildPack(
        'first',
        name: 'First milk',
        kcal: 42,
        code: '6221234567891',
      );
      final second = buildPack(
        'second',
        name: 'Second milk',
        kcal: 55,
        code: '6221234567808',
      );

      final composite = CompositeFoodCatalogRepository([
        MobileCatalogFoodRepository.open(first.path),
        MobileCatalogFoodRepository.open(second.path),
      ]);
      addTearDown(composite.close);
      expect(composite.supportsPreviews, isTrue);
      expect((await composite.findById('bil-food-1'))?.name, 'First milk');
      final previews = await composite.searchPreviews('milk');
      final legacy = await composite.searchUnified('milk');
      expect(
        previews.map((row) => row.name),
        legacy.map((hit) => hit.food.name),
      );
      expect(previews, hasLength(2));
      expect(previews[0].id, previews[1].id);
      expect(previews[0].origin, isNot(previews[1].origin));
      final selected = previews.singleWhere(
        (preview) => preview.name == 'Second milk',
      );
      expect(selected.calories, 55);
      expect((await composite.hydratePreview(selected))?.name, 'Second milk');
      composite.close();

      final reopened = CompositeFoodCatalogRepository([
        MobileCatalogFoodRepository.open(first.path),
        MobileCatalogFoodRepository.open(second.path),
      ]);
      addTearDown(reopened.close);
      final hydrated = await reopened.hydratePreview(selected);
      expect(hydrated?.id, selected.id);
      expect(hydrated?.name, 'Second milk');
      expect(hydrated?.knownValue(FoodNutrient.calories), 55);
      reopened.close();

      second.setLastModifiedSync(DateTime.utc(2020, 1, 1));
      final changed = CompositeFoodCatalogRepository([
        MobileCatalogFoodRepository.open(first.path),
        MobileCatalogFoodRepository.open(second.path),
      ]);
      addTearDown(changed.close);
      expect(await changed.hydratePreview(selected), isNull);
    },
  );

  test('opens only the BIL delivery schema and exposes metadata', () {
    expect(repository.profileId, 'core-eg');
  });

  test(
    'a precise Arabic phrase survives an oversubscribed catalog merge',
    () async {
      const query = 'ساندويش شاورما دجاج';
      const exactName = 'Chicken shawarma sandwich';
      final exactDatabase = sqlite3.openInMemory();
      addTearDown(exactDatabase.close);
      exactDatabase.execute(catalogSchema);
      exactDatabase.execute('''
      INSERT INTO food VALUES('precise','branded','$exactName','ساندويش شاورما دجاج بخبز اللافاش','chicken shawarma sandwich',95,'US','2026-07-27T00:00:00Z');
      INSERT INTO food_fts(bil_food_id,name_en,name_ar) VALUES('precise','$exactName','ساندويش شاورما دجاج بخبز اللافاش');
    ''');
      database.execute('''
      UPDATE food SET name_en='Chicken breast', name_ar='صدر دجاج' WHERE bil_food_id='bil-food-1';
      UPDATE food_fts SET name_en='Chicken breast', name_ar='صدر دجاج', aliases='' WHERE bil_food_id='bil-food-1';
    ''');
      for (var i = 0; i < 12; i++) {
        database.execute(
          'INSERT INTO food_fts(bil_food_id,name_en) VALUES(?,?)',
          ['other-$i', 'Cucumber'],
        );
      }

      final exact = MobileCatalogFoodRepository.fromDatabase(exactDatabase);
      addTearDown(exact.close);
      final other = (await repository.searchPreviews(query)).single;
      final match = (await exact.searchPreviews(query)).single;
      expect(other.score, greaterThan(match.score));

      final composite = CompositeFoodCatalogRepository([repository, exact]);
      expect(
        (await composite.searchPreviews(query, limit: 1)).single.id,
        'precise',
      );
      expect(
        (await composite.searchUnified(query, limit: 1)).single.food.id,
        'precise',
      );
    },
  );

  test('only contributed rows forfeit verification in a mixed pack', () async {
    database.execute('''
      CREATE TABLE barcode_contribution(bil_food_id TEXT PRIMARY KEY REFERENCES food(bil_food_id));
      INSERT INTO food VALUES('contributed','branded','Contributed milk','حليب مشارك','contributed milk',90,'EG','2026-07-27T00:00:00Z');
      INSERT INTO food_fts(bil_food_id,name_en,name_ar) VALUES('contributed','Contributed milk','حليب مشارك');
      INSERT INTO barcode_contribution VALUES('contributed');
    ''');
    final mixed = MobileCatalogFoodRepository.fromDatabase(database);
    addTearDown(mixed.close);

    final previews = await mixed.searchPreviews('milk');
    final byId = {for (final preview in previews) preview.id: preview};
    expect(byId['bil-food-1']!.verified, isTrue);
    final contribution = byId['contributed']!;
    expect(contribution.verified, isFalse);
    expect((await mixed.hydratePreview(contribution))!.verified, isFalse);
    expect((await mixed.findById('bil-food-1'))!.verified, isTrue);
  });

  test(
    'legacy Open Food Facts packs keep barcode data without a badge',
    () async {
      database.execute('''
      INSERT INTO catalog_metadata VALUES
        ('partner_scope','isolated_qa'),
        ('partner_supplier','Open Food Facts contributors | label pending');
    ''');
      final legacy = MobileCatalogFoodRepository.fromDatabase(database);
      addTearDown(legacy.close);

      final preview = (await legacy.searchPreviews('حليب')).single;
      expect(preview.verified, isFalse);
      final food = (await legacy.findByBarcode('6221234567891'))!;
      expect(food.id, preview.id);
      expect(food.verified, isFalse);
      expect(food.knownValue(FoodNutrient.calories), preview.calories);
      expect(food.knownValue(FoodNutrient.calories), 42);
    },
  );

  test('attributed servings require an exact unambiguous pack record', () async {
    const foodId = '75409661-ed06-5666-b53e-2a1e09624f5b';
    const name = 'Foul moudamas';
    const citation = 'Hoteit et al. Food composition study';
    database.execute('''
      INSERT INTO food VALUES('$foodId','prepared','$name','فول مدمس','foul moudamas',90,'LB','2026-07-27T00:00:00Z');
      INSERT INTO portion VALUES(2,'$foodId',1,'serving',100,'1/2 cup','نصف كوب',0.9);
      INSERT INTO portion VALUES(3,'$foodId',100,'g',100,NULL,NULL,0.9);
    ''');
    Future<DocumentedFoodCountServing?> lookup({
      String id = foodId,
      String foodName = name,
      String source = mobileCatalogFoodSource,
    }) => repository.findDocumentedServing(
      foodId: id,
      foodName: foodName,
      foodSource: source,
    );
    expect(await lookup(), isNull);
    database.execute('''
      INSERT INTO catalog_metadata VALUES
        ('partner_supplier','$citation'), ('partner_market','LB'),
        ('partner_scope','isolated_qa'), ('partner_rights_sha256','${'b' * 64}'),
        ('source_master_sha256','${'a' * 64}');
    ''');
    final measure = (await lookup())!.measure;
    expect(measure.id, 'mobile:$foodId:portion:2');
    expect(measure.label, '1/2 cup');
    expect(measure.arabicLabel, 'نصف كوب');
    expect(measure.unit, 'serving');
    expect(measure.grams, 100);
    expect(measure.attribution, (marketCode: 'LB', citation: citation));
    expect(await lookup(foodName: 'Foul with tahini'), isNull);
    expect(await lookup(id: 'bil-food-1'), isNull);
    expect(await lookup(source: 'local'), isNull);

    final secondHandle = MobileCatalogFoodRepository.fromDatabase(database);
    final combined = CompositeFoodCatalogRepository([repository, secondHandle]);
    expect(
      await combined.findDocumentedMobileServing(
        foodId: foodId,
        foodName: name,
        foodSource: mobileCatalogFoodSource,
      ),
      isNull,
    );
    secondHandle.close();

    database.execute(
      "UPDATE food SET market_code = 'EG' WHERE bil_food_id = '$foodId'",
    );
    expect(await lookup(), isNull);
    database.execute(
      "UPDATE food SET market_code = 'LB' WHERE bil_food_id = '$foodId'",
    );
    database.execute(
      "INSERT INTO portion VALUES(4,'$foodId',1,'serving',200,'1 cup',NULL,0.9)",
    );
    expect(await lookup(), isNull);
  });

  test(
    'maps catalog rows to UnifiedFood without external source ids',
    () async {
      final food = await repository.findById('bil-food-1');
      expect(food, isNotNull);
      expect(food!.id, 'bil-food-1');
      expect(food.sourceLabel, 'bil-mobile-catalog');
      expect(food.serving.grams, 100);
      expect(food.serving.unit, 'g');
      expect(food.knownValue(FoodNutrient.protein), 3.4);
      expect(food.knownValue(FoodNutrient.calories), 42);
      expect(food.knownValue(FoodNutrient.fat), 1);
      expect(food.knownValue(FoodNutrient.carbohydrates), 5);
      expect(food.knownValue(FoodNutrient.fiber), 0.2);
      expect(food.knownValue(FoodNutrient.sodium), 44);
      expect(food.knownValue(FoodNutrient.potassium), 150);
    },
  );

  test(
    'uses a source product label and attribution when English is missing',
    () async {
      database.execute('''
      INSERT INTO catalog_metadata VALUES('attribution', 'Open Food Facts contributors (ODbL-1.0)');
      INSERT INTO food VALUES('regional-product','branded',NULL,NULL,'lentilles vertes',85,'JO','2026-11-29T00:00:00Z');
      INSERT INTO alias(bil_food_id,language,name,normalized_name,name_type) VALUES('regional-product','und','Retail brand','retail brand','brand');
      INSERT INTO alias(bil_food_id,language,name,normalized_name,name_type) VALUES('regional-product','und','Lentilles vertes','lentilles vertes','source');
      INSERT INTO food_fts(bil_food_id,aliases) VALUES('regional-product','retail brand lentilles vertes ندى');
    ''');
      final entry = (await repository.searchUnified('lentilles')).single.food;
      expect(entry.id, 'regional-product');
      expect(entry.name, 'Lentilles vertes');
      expect((await repository.searchUnified('ندى')).single.food.id, entry.id);
      expect(entry.sourceLabel, 'bil-mobile-catalog');
      expect(
        repository.metadata['attribution'],
        'Open Food Facts contributors (ODbL-1.0)',
      );
    },
  );

  test('per-serving nutrients cannot replace the per-100g basis', () async {
    database.execute(
      "INSERT INTO nutrient VALUES('bil-food-1','usda:1008',999,'KCAL','per_serving',0.99)",
    );
    database.execute(
      "INSERT INTO nutrient VALUES('bil-food-1','usda:1090',17,'MG','per_serving',0.99)",
    );
    final food = (await repository.findById('bil-food-1'))!;
    expect(food.knownValue(FoodNutrient.calories), 42);
    expect(food.knownValue(FoodNutrient.magnesium), isNull);
    expect(food.serving.grams, 100);
  });

  test('offline search uses existing explainable search pipeline', () async {
    final hits = await repository.searchUnified('skimmed milk');
    expect(hits, hasLength(1));
    expect(hits.single.food.id, 'bil-food-1');
    expect(hits.single.reasons, isNotEmpty);
  });

  test(
    'barcode resolver returns canonical food and preserves ambiguity rules',
    () async {
      final result = await repository.resolveBarcode('6221234567891');
      expect(result.status, BarcodeResolutionStatus.resolved);
      expect(result.food?.id, 'bil-food-1');
    },
  );

  test('repository is read-only and closes deterministically', () {
    repository.close();
    expect(repository.getAll, throwsStateError);
  });

  test('invalid catalog schema is rejected', () {
    final invalid = sqlite3.openInMemory();
    addTearDown(invalid.close);
    expect(
      () => MobileCatalogFoodRepository.fromDatabase(invalid),
      throwsStateError,
    );
  });
}
