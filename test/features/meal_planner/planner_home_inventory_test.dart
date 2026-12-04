import 'dart:convert';

import 'package:body_intelligence_log/features/meal_planner/services/released_meal_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = 'account_owner_a';
  final updated = DateTime.utc(2026, 11, 30, 22, 35);
  final planDay = DateTime(2026, 12, 2);

  PlannerStockBalance stock(
    String key,
    double amount,
    PlannerPantryUnit unit, {
    PlannerStockSource source = PlannerStockSource.manual,
    DateTime? expiresOn,
  }) => PlannerStockBalance(
    groceryKey: key,
    amount: amount,
    unit: unit,
    source: source,
    updatedAt: updated,
    expiresOn: expiresOn,
  );

  test('uses exact identities and only subtracts compatible unit families', () {
    final inventory = PlannerHomeInventory.empty(owner)
        .withStock(stock('yogurt', .25, PlannerPantryUnit.kg))
        .withStock(stock('oil', .125, PlannerPantryUnit.l))
        .withStock(stock('carrot', 4, PlannerPantryUnit.piece));
    final targets = [
      const PlannerGroceryItem('yogurt', 'Yogurt', 500, grams: true),
      const PlannerGroceryItem('oil', 'Oil', 150, unit: PlannerPantryUnit.ml),
      const PlannerGroceryItem('oil', 'Oil in grams', 150, grams: true),
      const PlannerGroceryItem(
        'carrot',
        'Carrot',
        3,
        unit: PlannerPantryUnit.piece,
      ),
      const PlannerGroceryItem('carrot', 'Legacy carrot', 3),
      const PlannerGroceryItem(
        'carrot:cooked',
        'Carrot',
        3,
        unit: PlannerPantryUnit.piece,
      ),
    ];

    expect(
      [for (final item in targets) inventory.coverage(item, through: planDay)],
      [
        (needed: 500, covered: 250, remaining: 250),
        (needed: 150, covered: 125, remaining: 25),
        (needed: 150, covered: 0, remaining: 150),
        (needed: 3, covered: 3, remaining: 0),
        (needed: 3, covered: 0, remaining: 3),
        (needed: 3, covered: 0, remaining: 3),
      ],
    );
    expect(targets[1].withAmount(60).measurement, PlannerPantryUnit.ml);
    expect(inventory.coverage(targets[1].withAmount(60), through: planDay), (
      needed: 60,
      covered: 60,
      remaining: 0,
    ));
  });

  test(
    'expiry applies through the selected civil day and retains the balance',
    () {
      const item = PlannerGroceryItem(
        'milk',
        'Milk',
        .5,
        unit: PlannerPantryUnit.l,
      );
      final balance = stock(
        'milk',
        375,
        PlannerPantryUnit.ml,
        expiresOn: DateTime(2026, 12, 2, 23, 59),
      );
      final inventory = PlannerHomeInventory.empty(owner).withStock(balance);
      final reloaded = PlannerHomeInventory.decode(
        inventory.encode(),
        expectedOwnerKey: owner,
      );

      expect(reloaded.stockByKey['milk']!.expiresOn, DateTime.utc(2026, 12, 2));
      expect(
        reloaded.coverage(item, through: DateTime(2026, 12, 2, 23)).remaining,
        .125,
      );
      expect(
        reloaded.coverage(item, through: DateTime(2026, 12, 3)).remaining,
        .5,
      );
      expect(reloaded.stockByKey['milk']!.amount, 375);
      expect(reloaded.encode(), inventory.encode());
    },
  );

  test(
    'serving changes, replacement and clearing demand never consume stock',
    () {
      final inventory = PlannerHomeInventory.empty(owner)
          .withStock(
            stock(
              'rice',
              125,
              PlannerPantryUnit.g,
              source: PlannerStockSource.purchase,
            ),
          )
          .withStock(stock('beans', 300, PlannerPantryUnit.g));
      final wire = inventory.encode();
      final plans = <List<PlannerGroceryItem>>[
        const [PlannerGroceryItem('rice', 'Rice', 200, grams: true)],
        const [PlannerGroceryItem('rice', 'Rice', 300, grams: true)],
        const [PlannerGroceryItem('beans', 'Beans', 100, grams: true)],
        const [],
      ];
      expect(
        [
          for (final plan in plans)
            [
              for (final row in plan)
                inventory.coverage(row, through: planDay).remaining,
            ],
        ],
        [
          [75],
          [175],
          [0],
          [],
        ],
      );
      expect(inventory.encode(), wire);
      expect(inventory.stockByKey['rice']!.updatedAt, updated);
      expect(inventory.stockByKey['rice']!.source, PlannerStockSource.purchase);
      expect(inventory.withoutStock('rice').stockByKey.keys, ['beans']);
      expect(inventory.stockByKey.keys, containsAll(['rice', 'beans']));
    },
  );

  test(
    'leftovers keep confirmed servings scoped to the exact recipe revision',
    () {
      final balance = PlannerLeftoverBalance(
        recipeId: 'stew:sample',
        releaseFingerprint: 'revision:1',
        servings: 1.5,
        updatedAt: updated,
        expiresOn: planDay,
      );
      final inventory = PlannerHomeInventory.empty(owner).withLeftover(balance);
      final reloaded = PlannerHomeInventory.decode(
        inventory.encode(),
        expectedOwnerKey: owner,
      );
      final laterRecipe = PlannerLeftoverBalance.keyForRecipe(
        'stew:sample',
        releaseFingerprint: 'revision:2',
      );
      final legacyRecipe = PlannerLeftoverBalance.keyForRecipe('stew:sample');

      expect(
        reloaded.leftoverServings(balance.recipeKey, through: planDay),
        1.5,
      );
      expect(reloaded.leftoverServings(laterRecipe, through: planDay), isNull);
      expect(reloaded.leftoverServings(legacyRecipe, through: planDay), isNull);
      expect(
        reloaded.leftoverServings(
          balance.recipeKey,
          through: DateTime(2026, 12, 3),
        ),
        isNull,
      );
      expect(reloaded.leftoversByRecipe[balance.recipeKey]!.servings, 1.5);
      expect(
        reloaded.withoutLeftover(balance.recipeKey).leftoversByRecipe,
        isEmpty,
      );
    },
  );

  test('confirmed use is idempotent after reopening and after undo', () {
    final old = PlannerHomeInventory.empty(
      owner,
    ).withStock(stock('oil', .5, PlannerPantryUnit.l, expiresOn: planDay));
    final original = PlannerHomeInventory.decode(
      old.encode(),
      expectedOwnerKey: owner,
    );
    final number = original.nextStockUseNumber;

    PlannerHomeInventory use(PlannerHomeInventory inventory) =>
        inventory.useStock(
          groceryKey: 'oil',
          number: number,
          amount: .125,
          unit: PlannerPantryUnit.l,
          usedAt: planDay,
        );

    final remaining = use(original);
    final reloaded = PlannerHomeInventory.decode(
      remaining.encode(),
      expectedOwnerKey: owner,
    );
    expect(reloaded.stockByKey['oil']!.amount, .375);
    expect(reloaded.lastStockUseByKey['oil']!.amount, .125);
    expect(reloaded.lastStockUseByKey['oil']!.number, number);
    expect(use(reloaded), same(reloaded));
    expect(
      reloaded
          .coverage(
            const PlannerGroceryItem(
              'oil',
              'Oil',
              500,
              unit: PlannerPantryUnit.ml,
            ),
            through: planDay,
          )
          .remaining,
      125,
    );

    final reversed = reloaded.undoStockUse(
      groceryKey: 'oil',
      number: number,
      undoneAt: planDay,
    );
    final reopened = PlannerHomeInventory.decode(
      reversed.encode(),
      expectedOwnerKey: owner,
    );
    expect(reopened.stockByKey['oil']!.amount, .5);
    expect(reopened.stockByKey['oil']!.expiresOn, DateTime.utc(2026, 12, 2));
    expect(reopened.lastStockUseByKey, isEmpty);
    expect(use(reopened), same(reopened));
    expect(
      reopened.undoStockUse(
        groceryKey: 'oil',
        number: number,
        undoneAt: planDay,
      ),
      same(reopened),
    );
  });

  test(
    'full use retains undo; later counts keep undo from overwriting stock',
    () {
      final inventory = PlannerHomeInventory.empty(owner)
          .withStock(stock('eggs', 2, PlannerPantryUnit.piece))
          .withStock(stock('milk', 1, PlannerPantryUnit.l));
      final used = inventory.useStock(
        groceryKey: 'eggs',
        number: inventory.nextStockUseNumber,
        amount: 2,
        unit: PlannerPantryUnit.piece,
        usedAt: planDay,
      );
      final reloaded = PlannerHomeInventory.decode(
        used.encode(),
        expectedOwnerKey: owner,
      );
      final receipt = reloaded.lastStockUseByKey['eggs']!;
      expect(reloaded.stockByKey['eggs'], isNull);
      final unrelated = reloaded.withStock(
        stock('milk', 2, PlannerPantryUnit.l),
      );
      final restored = unrelated.undoStockUse(
        groceryKey: receipt.groceryKey,
        number: receipt.number,
        undoneAt: planDay,
      );
      expect(restored.stockByKey['eggs']!.amount, 2);
      expect(restored.stockByKey['milk']!.amount, 2);
      final recounted = reloaded.withStock(
        stock('eggs', 5, PlannerPantryUnit.piece),
      );
      expect(
        recounted.undoStockUse(
          groceryKey: receipt.groceryKey,
          number: receipt.number,
          undoneAt: planDay,
        ),
        same(recounted),
      );

      final envelope = jsonDecode(used.encode()) as Map<String, dynamic>;
      envelope['stockUseSequence'] = 0;
      expect(
        () => PlannerHomeInventory.decode(
          jsonEncode(envelope),
          expectedOwnerKey: owner,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'rejects expiry, wrong unit and unavailable quantity without mutation',
    () {
      final inventory = PlannerHomeInventory.empty(
        owner,
      ).withStock(stock('milk', .5, PlannerPantryUnit.l, expiresOn: planDay));
      for (final (amount, unit, day) in [
        (.5, PlannerPantryUnit.l, DateTime(2026, 12, 3)),
        (500.0, PlannerPantryUnit.ml, planDay),
        (.6, PlannerPantryUnit.l, planDay),
        (0.0, PlannerPantryUnit.l, planDay),
        (double.nan, PlannerPantryUnit.l, planDay),
      ]) {
        expect(
          inventory.useStock(
            groceryKey: 'milk',
            number: inventory.nextStockUseNumber,
            amount: amount,
            unit: unit,
            usedAt: day,
          ),
          same(inventory),
        );
      }
    },
  );

  test(
    'portable owner data rejects corruption instead of becoming another balance',
    () {
      expect(
        PlannerHomeInventory.decode(null, expectedOwnerKey: owner).stockByKey,
        isEmpty,
      );
      final inventory = PlannerHomeInventory.empty(
        owner,
      ).withStock(stock('eggs', 2, PlannerPantryUnit.piece));
      expect(
        () => PlannerHomeInventory.decode(
          inventory.encode(),
          expectedOwnerKey: 'account_owner_b',
        ),
        throwsFormatException,
      );
      expect(
        () => stock('eggs', double.nan, PlannerPantryUnit.piece),
        throwsFormatException,
      );
      expect(
        () => stock('eggs', 0, PlannerPantryUnit.piece),
        throwsFormatException,
      );

      final envelope = jsonDecode(inventory.encode()) as Map<String, dynamic>;
      final rows = (envelope['stock'] as List).cast<Map<String, dynamic>>();
      for (final invalid in [
        [rows.single, rows.single],
        [
          {...rows.single, 'expiresOn': '2026-11-31'},
        ],
        [
          {...rows.single, 'unit': 'unconfirmed'},
        ],
        [
          {...rows.single, 'source': 'inferred'},
        ],
      ]) {
        final broken = jsonEncode({...envelope, 'stock': invalid});
        expect(
          () => PlannerHomeInventory.decode(broken, expectedOwnerKey: owner),
          throwsFormatException,
        );
      }
    },
  );
}
