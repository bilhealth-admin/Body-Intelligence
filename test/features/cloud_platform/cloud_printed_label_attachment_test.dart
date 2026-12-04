import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/stored_printed_label_nutrition.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_nutrition_snapshot_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = 'fixture-printed-label-owner';
  const scope = {'nutrition'};
  final date = DateTime(2026, 12, 2);
  late AppDatabase origin, peer;
  late CloudNutritionSnapshotCodec source, target;
  var current = true;

  setUp(() async {
    current = true;
    origin = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: owner,
    );
    peer = AppDatabase.forTesting(NativeDatabase.memory(), localOwnerId: owner);
    for (final database in [origin, peer]) {
      await LocalDataAccountBoundary(database).bindAuthenticatedOwner(owner);
    }
    source = CloudNutritionSnapshotCodec(
      origin,
      ownerId: owner,
      ownerIsCurrent: () => true,
    );
    target = CloudNutritionSnapshotCodec(
      peer,
      ownerId: owner,
      ownerIsCurrent: () => current,
    );
  });
  tearDown(() async {
    await origin.close();
    await peer.close();
  });

  final historical = ConfirmedPrintedLabelNutrition(
    printedBasis: ProductLabelBasis.per100Grams,
    netCarbohydratesGrams: 7,
    preparationState: 'cooked',
  );
  final qualified = ConfirmedPrintedLabelNutrition(
    printedBasis: ProductLabelBasis.per100Milliliters,
    carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
    declaredCarbohydratesGrams: 8,
    netCarbohydratesGrams: 0,
    polyolsGrams: 3,
    marketDeclaration: 'Reviewed available carbohydrate panel',
  );

  Future<MealItem> add(
    String foodUuid,
    ConfirmedPrintedLabelNutrition label, {
    double? total,
    double? fiber,
    String mealType = 'lunch',
  }) async {
    final food = await FoodRepository(origin).addFood(
      uuid: foodUuid,
      name: 'Synthetic label $foodUuid',
      category: 'custom',
      calories: 80,
      protein: 3,
      carbs: total ?? 0,
      carbsKnown: total != null,
      fats: 1,
      fiber: fiber,
      servingSize: label.basisQuantity,
      servingUnit: label.basisUnit,
      printedLabelNutrition: label,
    );
    return MealRepository(origin).addReviewedFoodAtomically(
      date: date,
      mealType: mealType,
      foodId: food,
      quantity: 50,
      quantityInGrams: label.basisUnit == 'g',
    );
  }

  Future<CloudNutritionSnapshot> one(String type) async =>
      (await source.capture(
        scopes: scope,
      )).singleWhere((value) => value.type == type);

  CloudNutritionSnapshot withData(
    CloudNutritionSnapshot snapshot,
    Map<String, Object?> data,
  ) => CloudNutritionSnapshot(
    scope: snapshot.scope,
    type: snapshot.type,
    id: snapshot.id,
    deleted: snapshot.deleted,
    data: data,
  );

  Future<CloudPrintedLabelAttachment> capture(
    CloudNutritionSnapshot snapshot,
  ) async => (await source.capturePrintedLabels(snapshot))!;

  test(
    'baseline stays unchanged, first peer receives both label schemas and exact zero',
    () async {
      await add('cold-liquid', qualified, mealType: 'breakfast');
      await add('cooked-food', historical, total: 14, fiber: 3);
      final base = await source.capture(scopes: scope);
      final baseBytes = jsonEncode(
        base.map((record) => record.toJson()).toList(),
      );
      expect(baseBytes, isNot(contains('printedLabelNutritionJson')));
      expect(await source.hasLocalPrintedLabels(), isTrue);
      expect(await target.hasLocalPrintedLabels(), isFalse);
      for (final snapshot in base) {
        final side = await capture(snapshot);
        final decoded = CloudPrintedLabelAttachment.decode(
          jsonDecode(jsonEncode(side.toJson())),
          snapshot: snapshot,
          ownerId: owner,
        );
        expect(decoded!.fingerprint, side.fingerprint);
        await peer.transaction(() async {
          await target.apply(snapshot);
          final matches = await target.applyPrintedLabels(snapshot, decoded);
          expect(matches.matchedFoods, side.foods.keys.toSet());
          expect(matches.matchedMealItems, side.mealItems.keys.toSet());
        });
      }
      expect(
        jsonEncode(base.map((record) => record.toJson()).toList()),
        baseBytes,
      );
      expect(await target.hasLocalPrintedLabels(), isTrue);
      final saved = {
        for (final row in await peer.select(peer.foods).get())
          row.uuid: StoredPrintedLabelNutrition.readFood(row),
      };
      expect(saved['cold-liquid']!.toJson(), qualified.toJson());
      expect(saved['cooked-food']!.toJson(), historical.toJson());
      final rows = (await peer.select(peer.mealItems).get())
          .map((row) => MealFoodEvidence.read(row))
          .toList();
      final liquid = rows.singleWhere(
        (row) => row.item.servingUnitSnapshot == 'ml',
      );
      final solid = rows.singleWhere(
        (row) => row.item.servingUnitSnapshot == 'g',
      );
      expect(liquid.netCarbohydrates, 0);
      expect(liquid.carbohydratesExcludingFiber, 4);
      expect(liquid.printedPolyolsGrams, 1.5);
      expect(solid.printedNetCarbohydrates, 3.5);
    },
  );

  test(
    'absent legacy metadata is different from a bound explicit clear',
    () async {
      final item = await add('cooked-food', historical, total: 14, fiber: 3);
      final base = await one('meal');
      final side = await capture(base);
      await peer.transaction(() async {
        await target.apply(base);
        await target.applyPrintedLabels(base, side);
      });
      expect(
        CloudPrintedLabelAttachment.decode(
          null,
          snapshot: base,
          ownerId: owner,
        ),
        isNull,
      );
      await target.apply(base);
      expect(
        (await peer.select(peer.mealItems).getSingle())
            .printedLabelNutritionJson,
        isNotNull,
      );

      final clear = CloudPrintedLabelAttachment.build(
        snapshot: base,
        ownerId: owner,
        mealItems: {item.uuid: null},
      )!;
      final validated = CloudPrintedLabelAttachment.decode(
        clear.toJson(),
        snapshot: base,
        ownerId: owner,
      )!;
      expect(validated.foods, isEmpty);
      expect(validated.mealItems.containsKey(item.uuid), isTrue);
      expect(validated.mealItems[item.uuid], isNull);
      final applied = await peer.transaction(
        () => target.applyPrintedLabels(base, clear),
      );
      expect(applied.matchedMealItems, {item.uuid});
      expect(
        (await peer.select(peer.mealItems).getSingle())
            .printedLabelNutritionJson,
        isNull,
      );
      expect(
        (await peer.select(peer.foods).getSingle()).printedLabelNutritionJson,
        isNotNull,
      );
    },
  );

  test(
    'wrong owner, body digest, relation, basis or malformed attachment is rejected',
    () async {
      final item = await add('cold-liquid', qualified);
      final base = await one('meal');
      final side = await capture(base);
      final raw = side.toJson();
      final items = (raw['mealItems']! as Map).cast<String, Object?>();
      final binding = (items[item.uuid]! as Map).cast<String, Object?>();
      Object? decode(
        Object? value, {
        CloudNutritionSnapshot? against,
        String currentOwner = owner,
      }) => CloudPrintedLabelAttachment.decode(
        value,
        snapshot: against ?? base,
        ownerId: currentOwner,
      );
      expect(
        () => decode(raw, currentOwner: 'another owner'),
        throwsFormatException,
      );
      expect(() => decode({...raw, 'extra': true}), throwsFormatException);
      for (final update in <Map<String, Object?>>[
        {'mealUuid': 'wrong-meal'},
        {'foodUuid': 'wrong-food'},
        {'projectionSha256': 'mismatch'},
        {'label': historical.encodeForStorage()},
        {'label': '{corrupt'},
        {'operation': 'clear'},
      ]) {
        expect(
          () => decode({
            ...raw,
            'mealItems': {
              item.uuid: {...binding, ...update},
            },
          }),
          throwsFormatException,
        );
      }

      final originalItems = (base.data['items']! as List)
          .cast<Map<String, Object?>>();
      final changedBase = withData(base, {
        ...base.data,
        'items': [
          {...originalItems.single, 'quantity': 70.0},
        ],
      });
      expect(() => decode(raw, against: changedBase), throwsFormatException);
      final foodBase = await one('food');
      final foodSide = await capture(foodBase);
      final food = (foodBase.data['food']! as Map).cast<String, Object?>();
      final newRevision = withData(foodBase, {
        ...foodBase.data,
        'food': {...food, 'revision': 2},
      });
      expect(
        () => decode(foodSide.toJson(), against: newRevision),
        throwsFormatException,
      );
    },
  );

  for (final fixture in [
    (label: historical, total: 14.0, fiber: 3.0),
    (label: qualified, total: null, fiber: null),
  ]) {
    test(
      'sealed item binding follows a legacy quantity edit in ${fixture.label.basisUnit}',
      () async {
        final item = await add(
          'item-binding-product',
          fixture.label,
          total: fixture.total,
          fiber: fixture.fiber,
        );
        final original = await one('meal');
        final attachment = CloudPrintedLabelAttachment.build(
          snapshot: original,
          ownerId: owner,
          mealItems: {item.uuid: fixture.label},
        )!;
        final clear = CloudPrintedLabelAttachment.build(
          snapshot: original,
          ownerId: owner,
          mealItems: {item.uuid: null},
        )!;
        String? bindingFor(
          CloudNutritionSnapshot snapshot,
          ConfirmedPrintedLabelNutrition? label,
        ) => CloudPrintedLabelAttachment.mealItemSidecarBinding(
          snapshot: snapshot,
          ownerId: owner,
          itemId: item.uuid,
          label: label,
        );
        final binding = bindingFor(original, fixture.label);
        expect(binding, matches(r'^[0-9a-f]{64}$'));
        expect(bindingFor(original, null), binding);

        // Use the normal diary quantity writer on a V2-only restored base.
        await target.apply(original);
        final restored = await peer.select(peer.mealItems).getSingle();
        expect(restored.printedLabelNutritionJson, isNull);
        await MealRepository(
          peer,
        ).updateMealItem(id: restored.id, quantity: 75);
        final updated = (await target.capture(
          scopes: scope,
        )).singleWhere((row) => row.type == 'meal');
        expect(bindingFor(updated, fixture.label), binding);
        expect(
          () => CloudPrintedLabelAttachment.decode(
            attachment.toJson(),
            snapshot: updated,
            ownerId: owner,
          ),
          throwsFormatException,
        );
        CloudPrintedLabelAttachment? rebind(
          CloudNutritionSnapshot snapshot,
          CloudPrintedLabelAttachment previous,
        ) => CloudPrintedLabelAttachment.rebindMealItemSidecar(
          previous.toJson(),
          binding: binding!,
          snapshot: snapshot,
          ownerId: owner,
          itemId: item.uuid,
        );

        final rebound = rebind(updated, attachment)!;
        expect(rebound.mealItems[item.uuid]!.toJson(), fixture.label.toJson());
        final applied = await target.applyPrintedLabels(updated, rebound);
        expect(applied.matchedMealItems, {item.uuid});
        final after = await peer.select(peer.mealItems).getSingle();
        expect(after.quantity, 75);
        expect(
          MealFoodEvidence.read(after).printedNetCarbohydrates,
          fixture.label.netCarbohydratesGrams! * 0.75,
        );

        final reboundClear = rebind(updated, clear)!;
        expect(reboundClear.mealItems, {item.uuid: null});
        await target.applyPrintedLabels(updated, reboundClear);
        final cleared = await peer.select(peer.mealItems).getSingle();
        expect(cleared.printedLabelNutritionJson, isNull);

        final itemWire = (updated.data['items']! as List).single as Map;
        final foodWire = (updated.data['foods']! as List).single as Map;
        final differentFood = withData(updated, {
          ...updated.data,
          'items': [
            {...itemWire, 'foodUuid': 'different-product'},
          ],
          'foods': [
            {...foodWire, 'uuid': 'different-product'},
          ],
        });
        expect(rebind(differentFood, attachment), isNull);
        final forgedProjection = withData(updated, {
          ...updated.data,
          'items': [
            {...itemWire, 'carbs': 999.0},
          ],
        });
        expect(rebind(forgedProjection, attachment), isNull);
      },
    );
  }
  test(
    'newer shared food is not overwritten and the historical meal keeps its own label',
    () async {
      final item = await add('shared-food', historical, total: 14, fiber: 3);
      final standalone = await one('food');
      await target.apply(standalone);
      final oldPeer = await peer.select(peer.foods).getSingle();
      final revised = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        netCarbohydratesGrams: 3,
      );
      await FoodRepository(peer).updateCustomFood(
        id: oldPeer.id,
        name: 'Newer shared food',
        category: 'custom',
        calories: 85,
        protein: 3,
        carbs: 10,
        fats: 1,
        fiber: 2,
        servingSize: 100,
        servingUnit: 'g',
        printedLabelNutrition: Value(revised),
      );
      final meal = await one('meal');
      final side = await capture(meal);
      final matches = await peer.transaction(() async {
        await target.apply(meal);
        return target.applyPrintedLabels(meal, side);
      });
      expect(matches.newerSharedFoods, {'shared-food'});
      expect(matches.skippedFoods, {'shared-food'});
      expect(matches.matchedMealItems, {item.uuid});
      expect(
        StoredPrintedLabelNutrition.readFood(
          await peer.select(peer.foods).getSingle(),
        )!.toJson(),
        revised.toJson(),
      );
      expect(
        MealFoodEvidence.read(
          await peer.select(peer.mealItems).getSingle(),
        ).printedNetCarbohydrates,
        3.5,
      );
    },
  );

  test(
    'corrupt or stale local label does not produce a clear and lost owner blocks apply',
    () async {
      final item = await add('shared-food', historical, total: 14, fiber: 3);
      final base = await one('meal');
      final side = await capture(base);
      await (origin.update(
        origin.foods,
      )..where((row) => row.uuid.equals('shared-food'))).write(
        const FoodsCompanion(printedLabelNutritionJson: Value('corrupt')),
      );
      await (origin.update(
        origin.mealItems,
      )..where((row) => row.uuid.equals(item.uuid))).write(
        const MealItemsCompanion(printedLabelNutritionJson: Value('corrupt')),
      );
      expect(await source.capturePrintedLabels(base), isNull);

      await target.apply(base);
      current = false;
      await expectLater(
        peer.transaction(() => target.applyPrintedLabels(base, side)),
        throwsStateError,
      );
      expect(
        (await peer.select(peer.foods).getSingle()).printedLabelNutritionJson,
        isNull,
      );
      expect(
        (await peer.select(peer.mealItems).getSingle())
            .printedLabelNutritionJson,
        isNull,
      );
    },
  );
}
