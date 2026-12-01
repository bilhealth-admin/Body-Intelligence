import 'dart:io';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/food_basis_evidence.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_image_gateway_contract.dart';
import 'package:body_intelligence_log/features/nutrition/services/regional_barcode_network_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _label = 'Synthetic reviewed package label';

void main() {
  late _Diary diary;
  setUp(() => diary = _Diary());
  tearDown(() => diary.close());

  test(
    'new volume barcode diary evidence leaves prior gram meals intact',
    () async {
      const barcode = '6281007032261';
      diary = _Diary(
        AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: 'barcode-volume-owner',
        ),
      );
      final database = diary.database;
      final foods = FoodRepository(database);
      final meals = MealRepository(database);
      final legacyId = await foods.addFood(
        uuid: 'off:$barcode',
        name: 'Whole milk historical import',
        category: 'drink',
        barcode: barcode,
        servingSize: 100,
        servingUnit: 'g',
        calories: 62,
        protein: 3,
        carbs: 5,
        fats: 3,
        source: 'Open Food Facts',
        isCustom: false,
      );
      await meals.addReviewedMealItemsAtomically(
        date: DateTime(2026, 11, 20),
        mealType: 'breakfast',
        items: [(foodId: legacyId, quantity: 250)],
        quantitiesInGrams: true,
      );
      final historicalItem =
          (await database.select(database.mealItems).get()).single;
      final offline = await diary
          .authority(_noNetwork())
          .lookupBarcodeJourney(barcode);
      expect(offline.found, isFalse);
      expect(offline.product?.name, 'Whole milk historical import');

      final gateway = _FixtureGateway(
        (gtin, decoder) => decoder.decodeGatewayForTesting(200, {
          'status': 'found',
          'gtin': gtin,
          'payload': {
            'gtin': gtin,
            'provider': 'open_facts',
            'product_type': 'food',
            'name': 'Whole milk',
            'nutrition_basis': '100ml',
            'nutrition_basis_contract': 'bil-off-basis-v1',
            'serving_size': 250,
            'serving_unit': 'ml',
            'package_size': 1000,
            'package_unit': 'ml',
            'nutrients': const [],
            'volume_nutrients': [
              {'name': 'Energy', 'unit': 'kcal', 'amount': 62},
              {'name': 'Protein', 'unit': 'g', 'amount': 3},
              {'name': 'Carbohydrate', 'unit': 'g', 'amount': 5},
              {'name': 'Fat', 'unit': 'g', 'amount': 3},
            ],
          },
        }, gtin),
      );
      final resolved = await diary
          .authority(gateway)
          .lookupBarcodeJourney(barcode);
      expect(resolved.found, isTrue);
      expect(resolved.volume?.servingMl, 250);
      expect(resolved.volume?.packageMl, 1000);
      final food = resolved.foods.single;
      expect(food.id, isNot(legacyId));
      expect(
        (food.servingSize, food.servingUnit, food.calories),
        (100, 'ml', 62),
      );
      expect(FoodBasisEvidence.read(food).catalog?.basisGrams, isNull);
      expect(FoodBasisEvidence.read(food).isCatalog, isTrue);

      for (final (index, (quantity, calories)) in [
        (100.0, 62.0),
        (250.0, 155.0),
        (1000.0, 620.0),
      ].indexed) {
        await meals.addReviewedMealItemsAtomically(
          date: DateTime(2026, 11, 21 + index),
          mealType: 'breakfast',
          items: [(foodId: food.id, quantity: quantity)],
          quantitiesInGrams: false,
        );
        final items = await database.select(database.mealItems).get();
        final item = items.singleWhere(
          (entry) => entry.foodId == food.id && entry.quantity == quantity,
        );
        final unit = MealFoodEvidence.read(item).unit!;
        expect(
          (unit.basisQuantity, unit.unit, item.calories),
          (100, 'ml', calories),
        );
        expect(
          unit.ownerKey,
          LocalDatabaseScope.keyForOwner(database.localOwnerId),
        );
        expect(_known(item, TrackedNutrient.fiber), isFalse);
        expect(
          items.singleWhere((entry) => entry.id == historicalItem.id),
          historicalItem,
        );
      }
    },
  );

  for (final (id, type, portionCalories, fat) in const [
    (61, 'whole', 64.0, 3.5),
    (62, 'low fat', 49.0, 1.5),
    (63, 'fat free', 34.0, 0.0),
  ]) {
    test(
      'QA $id genuine lookup isolates same-brand milk $type by GTIN',
      () async {
        final rows = [
          for (final (ref, variety, energy, lipid) in const [
            (61, 'whole', 64.0, 3.5),
            (62, 'low fat', 49.0, 1.5),
            (63, 'fat free', 34.0, 0.0),
          ])
            _Milk(ref, variety, energy, lipid),
        ];
        final online = _FixtureGateway((gtin, decoder) {
          final row = rows.singleWhere((row) => _gtin(row.id) == gtin);
          return decoder.found(
            gtin,
            '${row.type} milk',
            calories: row.calories,
            fat: row.fat,
          );
        });
        final authority = diary.authority(online);
        for (final row in rows.reversed) {
          final lookup = await authority.lookupBarcodeJourney(_gtin(row.id));
          expect(lookup.foods.single.name, '${row.type} milk');
        }
        final food = await diary.readOne(authority, _gtin(id));
        expect(food.name, '$type milk');
        expect(food.fats, fat);
        expect(food.source, 'Open Food Facts');
        expect(online.lookups, hasLength(3));
        await diary.assertNoMeal();
        final entry = await diary.commit(food, 125);
        expect(entry.calories, closeTo(portionCalories * 1.25, 0.0001));
        expect(entry.fats, closeTo(fat * 1.25, 0.0001));
        expect(_known(entry, TrackedNutrient.fat), isTrue);
      },
    );
  }

  for (final (id, size, energy) in [(64, 100.0, 110.0), (65, 170.0, 187.0)]) {
    test(
      'QA $id same-name yogurt preserves the selected package weight',
      () async {
        for (final (key, grams, kcal) in [
          (64, 100.0, 110.0),
          (65, 170.0, 187.0),
        ]) {
          await diary.label(
            key,
            'Yogurt from the same fixture brand',
            amount: grams,
            unit: 'g',
            calories: kcal,
          );
        }
        final chosen = await diary.readOne(
          diary.authority(_noNetwork()),
          _gtin(id),
        );
        expect(chosen.servingSize, size);
        expect(chosen.servingUnit, 'g');
        final logged = await diary.commit(chosen, size);
        expect(logged.quantity, size);
        expect(logged.calories, closeTo(energy, 0.0001));
      },
    );
  }

  test('QA 37 one documented 170 g serving survives SQLite reopen', () async {
    // Published label reference: Lucerne Dairy Farms Lowfat Yogurt, Vanilla.
    // https://smartlabel.labelinsight.com/product/4687088/nutrition
    const name = 'Lucerne Lowfat Yogurt, Vanilla';
    const barcode = '021130078622';
    const source = 'Product label (entered by user)';
    const owner = 'qa-label-weight-owner';
    final directory = await Directory.systemTemp.createTemp('bil-label-37-');
    final file = File(
      '${directory.path}${Platform.pathSeparator}'
      '${LocalDatabaseScope.databaseFileName(owner)}',
    );
    addTearDown(() async {
      for (final suffix in ['', '-shm', '-wal', '-journal']) {
        final databaseFile = File('${file.path}$suffix');
        if (await databaseFile.exists()) await databaseFile.delete();
      }
      await directory.delete();
    });

    AppDatabase open() =>
        AppDatabase.forTesting(NativeDatabase(file), localOwnerId: owner);
    final basis = ProductLabelBasis.perServing.storageBasis(
      printedServingGrams: 170,
    );
    expect(basis, (amount: 170.0, unit: 'g'));
    final serving = mealImageReviewedQuantity(
      amount: 1,
      unit: 'serving',
      servingSize: basis.amount,
      servingUnit: basis.unit,
    )!;
    expect(serving, (
      quantity: 170.0,
      quantityInGrams: true,
      servingFactor: 1.0,
    ));

    final writer = open();
    late int entryId;
    try {
      final foodId = await FoodRepository(writer).addFood(
        name: name,
        category: 'custom',
        barcode: barcode,
        servingSize: basis.amount,
        servingUnit: basis.unit,
        calories: 170,
        protein: 5,
        carbs: 33,
        fats: 1.5,
        fiber: 0,
        sodium: ProductLabelSodiumUnit.milligrams.toMilligrams(105),
        sugar: 27,
        potassium: 270,
        calcium: 260,
        source: source,
      );
      await MealRepository(writer).addReviewedMealItemsAtomically(
        date: DateTime(2026, 11, 24),
        mealType: 'lunch',
        quantitiesInGrams: serving.quantityInGrams,
        items: [(foodId: foodId, quantity: serving.quantity)],
      );
      final items = await writer.select(writer.mealItems).get();
      entryId = items.single.id;
    } finally {
      await writer.close();
    }

    final reader = open();
    try {
      final food = (await reader.select(reader.foods).get()).single;
      final item = (await reader.select(reader.mealItems).get()).single;
      final storedBasis = FoodBasisEvidence.read(
        food,
        ownerKey: reader.localStorageScope,
      );
      final evidence = MealFoodEvidence.read(
        item,
        ownerKey: reader.localStorageScope,
      );
      expect(food.barcode, barcode);
      expect(
        (food.servingSize, food.servingUnit, food.source),
        (170, 'g', source),
      );
      expect(storedBasis.isValid, isTrue);
      expect(storedBasis.basisGrams, 170);
      final otherKey = LocalDatabaseScope.keyForOwner('qa-other-label-owner');
      expect(FoodBasisEvidence.read(food, ownerKey: otherKey).isValid, isFalse);
      expect(MealFoodEvidence.read(item, ownerKey: otherKey).isValid, isFalse);
      expect(
        (
          item.id,
          item.foodId,
          item.quantity,
          item.servingSizeSnapshot,
          item.servingUnitSnapshot,
        ),
        (entryId, food.id, 170, 170, 'g'),
      );
      expect(evidence.isValid, isTrue);
      expect(evidence.portion?.quantity.grams, 170);
      expect(evidence.portion?.food.source.ref, source);
      const printedValues = {
        TrackedNutrient.calories: 170.0,
        TrackedNutrient.protein: 5.0,
        TrackedNutrient.carbohydrates: 33.0,
        TrackedNutrient.fat: 1.5,
        TrackedNutrient.fiber: 0.0,
        TrackedNutrient.sodium: 105.0,
        TrackedNutrient.sugar: 27.0,
        TrackedNutrient.potassium: 270.0,
        TrackedNutrient.calcium: 260.0,
      };
      for (final value in printedValues.entries) {
        expect(evidence.value(value.key), value.value, reason: value.key.name);
      }
      expect(evidence.value(TrackedNutrient.magnesium), isNull);
    } finally {
      await reader.close();
    }
  });

  test('QA 37 only the printed mass of one serving changes its basis', () {
    expect(ProductLabelBasis.perServing.storageBasis(), (
      amount: 1.0,
      unit: 'serving',
    ));
    expect(
      ProductLabelBasis.per100Grams.storageBasis(printedServingGrams: 170),
      (amount: 100.0, unit: 'g'),
    );
    expect(
      ProductLabelBasis.per100Milliliters.storageBasis(
        printedServingGrams: 170,
      ),
      (amount: 100.0, unit: 'ml'),
    );
    for (final invalid in [0.0, -1.0, 100001.0, double.nan, double.infinity]) {
      expect(
        () => ProductLabelBasis.perServing.storageBasis(
          printedServingGrams: invalid,
        ),
        throwsFormatException,
      );
    }
  });

  test('QA 67 two slices use two values from the one-slice column', () async {
    const basis = ProductLabelBasis.perServing;
    await diary.label(
      67,
      'Cheese, one slice',
      amount: basis.amount,
      unit: basis.unit,
      calories: 71,
      protein: 4,
    );
    final chosen = await diary.readOne(
      diary.authority(_noNetwork()),
      _gtin(67),
    );
    final item = await diary.commit(chosen, 2);
    expect(item.quantity, 2);
    expect(item.servingSizeSnapshot, 1);
    expect(item.servingUnitSnapshot, 'serving');
    expect((item.calories, item.protein), (142, 8));
  });

  test('QA 68 150 mL juice applies its printed 100 mL basis', () async {
    const basis = ProductLabelBasis.per100Milliliters;
    await diary.label(
      68,
      'Juice fixture',
      amount: basis.amount,
      unit: basis.unit,
      calories: 46,
      carbs: 9,
      sodium: 10,
    );
    final chosen = await diary.readOne(
      diary.authority(_noNetwork()),
      _gtin(68),
    );
    final item = await diary.commit(chosen, 150);
    expect(item.quantity, 150);
    expect(item.servingSizeSnapshot, 100);
    expect(item.servingUnitSnapshot, 'ml');
    expect((item.calories, item.carbs, item.sodium), (69, 13.5, 15));
  });

  test('QA 69 amount consumed is not the labeled bottle count', () async {
    const basis = ProductLabelBasis.perServing;
    await diary.label(
      69,
      'Drink in a four-serving bottle',
      amount: basis.amount,
      unit: basis.unit,
      calories: 72,
    );
    final chosen = await diary.readOne(
      diary.authority(_noNetwork()),
      _gtin(69),
    );
    await diary.assertNoMeal();
    final part = await diary.commit(chosen, 1.5);
    expect(part.servingUnitSnapshot, 'serving');
    expect((part.quantity, part.calories), (1.5, 108));
  });

  test(
    'QA 70 printed bread piece weight survives identical product names',
    () async {
      await diary.label(
        70,
        'Bakery flatbread',
        amount: 38,
        unit: 'g',
        calories: 102,
      );
      await diary.label(
        71,
        'Bakery flatbread',
        amount: 56,
        unit: 'g',
        calories: 151,
      );
      final chosen = await diary.readOne(
        diary.authority(_noNetwork()),
        _gtin(70),
      );
      expect(chosen.servingSize, 38);
      final pieceAndHalf = await diary.commit(chosen, 57);
      expect(pieceAndHalf.quantity, 57);
      expect(pieceAndHalf.calories, closeTo(153, 0.0001));
    },
  );

  test(
    'QA 76 an authoritative empty lookup writes neither food nor meal',
    () async {
      final gateway = _FixtureGateway(
        (code, decoder) => decoder.decodeGatewayForTesting(404, {
          'status': 'unresolved',
          'gtin': code,
        }, code),
      );
      final result = await diary
          .authority(gateway)
          .lookupBarcodeJourney(_gtin(76));
      expect(result.status, FoodRuntimeBarcodeStatus.notFound);
      expect(gateway.lookups, [_gtin(76)]);
      expect(await diary.database.select(diary.database.foods).get(), isEmpty);
      await diary.assertNoMeal();
    },
  );

  test('QA 77 bad check-digit bypasses the catalog and gateway', () async {
    final gateway = _noNetwork();
    final good = _gtin(77);
    final wrong = (int.parse(good[good.length - 1]) + 1) % 10;
    final malformed = good.replaceRange(good.length - 1, good.length, '$wrong');
    final result = await diary
        .authority(gateway)
        .lookupBarcodeJourney(malformed);
    expect(result.status, FoodRuntimeBarcodeStatus.invalid);
    expect(result.foods, isEmpty);
    expect(gateway.lookups, isEmpty);
    await diary.assertNoMeal();
  });

  test(
    'QA 78 missing sugar stays unknown while an explicit zero fat is known',
    () async {
      final gateway = _FixtureGateway(
        (gtin, decoder) => decoder.found(
          gtin,
          'Labeled product without sugar evidence',
          calories: 170,
          fat: 0,
        ),
      );
      final food = await diary.readOne(diary.authority(gateway), _gtin(78));
      final item = await diary.commit(food, 80);
      expect((item.calories, item.fats, item.sugar), (136, 0, 0));
      expect(_known(item, TrackedNutrient.fat), isTrue);
      expect(_known(item, TrackedNutrient.sugar), isFalse);
    },
  );

  test(
    'QA 79 reopens a saved package from disk before any network lookup',
    () async {
      const owner = 'qa-barcode-cache-owner';
      final directory = await Directory.systemTemp.createTemp(
        'bil-barcode-79-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File(
        '${directory.path}${Platform.pathSeparator}'
        '${LocalDatabaseScope.databaseFileName(owner)}',
      );
      _Diary open() => _Diary(
        AppDatabase.forTesting(NativeDatabase(file), localOwnerId: owner),
      );

      final code = _gtin(79);
      final otherCode = _gtin(80);
      final capableGateway = _FixtureGateway(
        (gtin, decoder) => decoder.found(
          gtin,
          'Same synthetic brand name',
          calories: gtin == code ? 80 : 120,
          fat: 1,
        ),
      );
      final writer = open();
      final Food first;
      try {
        final authority = writer.authority(capableGateway);
        await writer.readOne(authority, otherCode);
        first = await writer.readOne(authority, code);
        expect(capableGateway.lookups, [otherCode, code]);
        await writer.assertNoMeal();
      } finally {
        await writer.database.close();
      }

      final reopened = open();
      addTearDown(reopened.database.close);
      final offline = _noNetwork();
      final result = await reopened
          .authority(offline)
          .lookupBarcodeJourney(code);
      expect(result.source, FoodRuntimeSearchSource.localOnly);
      expect(result.normalizedBarcode, code);
      final resolved = result.foods.single;
      expect(
        (resolved.id, resolved.uuid, resolved.barcode),
        (first.id, first.uuid, code),
      );
      expect(
        (resolved.servingSize, resolved.servingUnit, resolved.calories),
        (100, 'g', 80),
      );
      expect(resolved.source, 'Open Food Facts');
      expect(resolved.nutrientEvidenceMask, first.nutrientEvidenceMask);
      expect(offline.lookups, isEmpty);
      await reopened.assertNoMeal();
      final entry = await reopened.commit(resolved, 50);
      expect((entry.quantity, entry.calories), (50, 40));
      expect(offline.lookups, isEmpty);
    },
  );

  test('QA 79 the regional cache retains provider attribution', () async {
    final code = _gtin(79);
    final cache = _FixtureGateway((gtin, decoder) {
      final match = decoder.found(gtin, 'Cached package', calories: 80, fat: 1);
      return RegionalBarcodeLookup(
        food: match.food,
        product: match.product,
        source: 'regional-cache',
        fromCache: true,
      );
    });
    final result = await diary.authority(cache).lookupBarcodeJourney(code);
    expect(result.source, FoodRuntimeSearchSource.localOnly);
    expect(result.normalizedBarcode, code);
    expect(result.foods.single.source, 'Open Food Facts');
    expect(result.foods.single.calories, 80);
  });

  test(
    'QA 80 wrong product or outage is unavailable, never a completed miss',
    () async {
      final code = _gtin(80);
      final conflicting = _FixtureGateway(
        (gtin, decoder) => decoder.decodeGatewayForTesting(200, {
          'status': 'found',
          'gtin': gtin,
          'payload': {'gtin': _gtin(79), 'name': 'Wrong package'},
        }, gtin),
      );
      final offline = _FixtureGateway(
        (gtin, decoder) => decoder.decodeGatewayForTesting(503, {
          'error': 'provider temporarily unavailable',
        }, gtin),
      );
      for (final gateway in [conflicting, offline]) {
        final result = await diary
            .authority(gateway)
            .lookupBarcodeJourney(code);
        expect(result.status, FoodRuntimeBarcodeStatus.degraded);
        expect(result.foods, isEmpty);
        expect(gateway.lookups, [code]);
      }
      expect(await diary.database.select(diary.database.foods).get(), isEmpty);
      await diary.assertNoMeal();
    },
  );
}

class _Milk {
  const _Milk(this.id, this.type, this.calories, this.fat);
  final int id;
  final String type;
  final double calories;
  final double fat;
}

bool _known(MealItem meal, TrackedNutrient nutrient) =>
    NutrientEvidenceMask.contains(meal.nutrientEvidenceMask, nutrient);

String _gtin(int number) {
  final suffix = number.toString().padLeft(2, '0');
  final body = '9200000000$suffix';
  var sum = 0;
  for (var index = 0; index < body.length; index++) {
    sum += int.parse(body[index]) * (index.isEven ? 1 : 3);
  }
  final check = (10 - sum % 10) % 10;
  return '$body$check';
}

class _Diary {
  _Diary([this._database]);

  AppDatabase? _database;
  AppDatabase get database =>
      _database ??= AppDatabase.forTesting(NativeDatabase.memory());

  Future<void> close() async {
    await _database?.close();
  }

  FoodRuntimeSearchAuthority authority(_FixtureGateway gateway) =>
      FoodRuntimeSearchAuthority(
        FoodRepository(database),
        catalogResolver: () async => null,
        networkBarcodeResolver: gateway,
      );

  Future<void> label(
    int id,
    String name, {
    required double amount,
    required String unit,
    required double calories,
    double protein = 2,
    double carbs = 5,
    double? sodium,
  }) async {
    await FoodRepository(database).addFood(
      name: name,
      category: 'packaged',
      barcode: _gtin(id),
      servingSize: amount,
      servingUnit: unit,
      calories: calories,
      protein: protein,
      carbs: carbs,
      fats: 1,
      sodium: sodium,
      source: _label,
    );
  }

  Future<Food> readOne(FoodRuntimeSearchAuthority finder, String code) async {
    final result = await finder.lookupBarcodeJourney(code);
    expect(result.status, FoodRuntimeBarcodeStatus.found);
    expect(result.normalizedBarcode, code);
    final item = result.foods.single;
    expect(item.barcode, code);
    return item;
  }

  Future<void> assertNoMeal() async {
    expect(await database.select(database.mealItems).get(), isEmpty);
    expect(await database.select(database.meals).get(), isEmpty);
  }

  Future<MealItem> commit(Food food, double amount) async {
    final date = DateTime(2026, 11, 24);
    final mealId = await MealRepository(database)
        .addReviewedMealItemsAtomically(
          date: date,
          mealType: 'lunch',
          quantitiesInGrams: food.servingUnit == 'g',
          items: [(foodId: food.id, quantity: amount)],
        );
    final meal = (await database.select(database.meals).get()).single;
    final item = (await database.select(database.mealItems).get()).single;
    expect((meal.id, meal.dayKey, meal.type), (mealId, '2026-11-24', 'lunch'));
    final evidence = MealFoodEvidence.read(item);
    expect(evidence.isValid, isTrue);
    final source =
        evidence.unit?.source ??
        evidence.portion?.food.source.ref ??
        item.foodSourceSnapshot;
    expect((item.mealId, item.foodId, source), (mealId, food.id, food.source));
    return item;
  }
}

_FixtureGateway _noNetwork() => _FixtureGateway(
  (_, _) => throw StateError('No external network in fixture'),
);

class _FixtureGateway extends RegionalBarcodeNetworkResolver {
  _FixtureGateway(this.lookup);
  final RegionalBarcodeLookup Function(String code, _FixtureGateway decoder)
  lookup;
  final lookups = <String>[];

  @override
  Future<RegionalBarcodeLookup> resolve(String barcode) async {
    lookups.add(barcode);
    return lookup(barcode, this);
  }

  RegionalBarcodeLookup found(
    String code,
    String name, {
    required double calories,
    required double fat,
  }) => decodeGatewayForTesting(200, {
    'status': 'found',
    'gtin': code,
    'payload': {
      'gtin': code,
      'name': name,
      'brand': 'Same synthetic brand',
      'product_type': 'food',
      'provider': 'open_facts',
      'nutrition_basis_contract': 'bil-off-basis-v1',
      'nutrition_basis': '100g',
      'nutrients': [
        {'name': 'Energy', 'amount': calories},
        {'name': 'Protein', 'amount': 3.5},
        {'name': 'Carbohydrate', 'amount': 5},
        {'name': 'Fat', 'amount': fat},
      ],
    },
  }, code);
}
