import 'dart:async';

import 'package:body_intelligence_log/features/meal_planner/services/planner_grocery_export.dart';
import 'package:body_intelligence_log/features/meal_planner/services/released_meal_plan.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _officialLink =
    'https://www.instacart.com/store/shopping_lists/test-list';

PlannerGroceryExport _list(Iterable<PlannerGroceryExportItem> items) =>
    PlannerGroceryExport(
      title: 'Grocery list',
      text: 'Reviewed list',
      items: items,
    );

PlannerGroceryExportItem _row(
  String key,
  String title,
  double amount,
  PlannerPantryUnit? unit, {
  double? remaining,
  bool purchased = false,
  bool markedAtHome = false,
}) => PlannerGroceryExportItem(
  item: PlannerGroceryItem(key, title, amount, unit: unit),
  remaining: remaining ?? amount,
  purchased: purchased,
  markedAtHome: markedAtHome,
);

void main() {
  final item = _row(
    'local:rice',
    'Rice',
    375,
    PlannerPantryUnit.g,
    remaining: 125,
  );
  test(
    'a partner needs an approved market, mobile platform and reviewed quantity',
    () async {
      var requests = 0;
      final connector = InstacartGroceryReviewConnector(
        approvedMarkets: ['US'],
        requestReviewPage:
            ({required verifiedMarket, required shoppingList}) async {
              requests++;
              return _officialLink;
            },
      );
      final list = _list([item]);
      final differentMarket = connector.availability(
        list: list,
        verifiedMarket: 'CA',
        platform: TargetPlatform.android,
      );
      expect(
        differentMarket,
        PlannerGroceryPartnerAvailability.approvalRequired,
      );
      expect(
        connector.availability(
          list: list,
          verifiedMarket: 'JO',
          platform: TargetPlatform.android,
        ),
        PlannerGroceryPartnerAvailability.unsupportedMarket,
      );
      expect(
        connector.availability(
          list: list,
          verifiedMarket: 'US',
          platform: null,
        ),
        PlannerGroceryPartnerAvailability.unsupportedPlatform,
      );
      expect(
        connector.availability(
          list: _list([item, _row('legacy:beans', 'Beans', 2, null)]),
          verifiedMarket: 'US',
          platform: TargetPlatform.android,
        ),
        PlannerGroceryPartnerAvailability.quantitiesNeedReview,
      );
      expect(
        connector.availability(
          list: _list([
            _row('legacy:beans', 'Beans', 2, null, purchased: true),
          ]),
          verifiedMarket: 'US',
          platform: TargetPlatform.android,
        ),
        PlannerGroceryPartnerAvailability.noItemsNeeded,
      );
      expect(
        await connector.createReviewLink(
          list: list,
          verifiedMarket: 'US',
          platform: TargetPlatform.android,
          userConfirmed: false,
          isCurrent: () => true,
        ),
        isNull,
      );
      expect(requests, 0);
    },
  );

  test(
    'only exact measured shopping shortages leave the reviewed export',
    () async {
      Map<String, Object?>? submitted;
      final list = _list([
        item,
        _row('local:onion', 'Onion', 2, PlannerPantryUnit.piece),
        _row('local:milk', 'Milk', .5, PlannerPantryUnit.l, remaining: .125),
        _row('local:oil', 'Oil', 200, PlannerPantryUnit.ml, remaining: 0),
        _row('local:salt', 'Salt', 2, PlannerPantryUnit.g, markedAtHome: true),
        _row('local:eggs', 'Eggs', 8, PlannerPantryUnit.piece, purchased: true),
      ]);
      final connector = InstacartGroceryReviewConnector(
        approvedMarkets: ['US', 'CA'],
        requestReviewPage:
            ({required verifiedMarket, required shoppingList}) async {
              expect(verifiedMarket, 'CA');
              submitted = shoppingList;
              return _officialLink;
            },
      );
      expect(
        await connector.createReviewLink(
          list: list,
          verifiedMarket: ' ca ',
          platform: TargetPlatform.iOS,
          userConfirmed: true,
          isCurrent: () => true,
        ),
        Uri.parse(_officialLink),
      );
      expect(submitted, {
        'title': 'Grocery list',
        'link_type': 'shopping_list',
        'line_items': [
          {
            'name': 'Rice',
            'display_text': 'Rice',
            'line_item_measurements': [
              {'quantity': 125.0, 'unit': 'g'},
            ],
          },
          {
            'name': 'Onion',
            'display_text': 'Onion',
            'line_item_measurements': [
              {'quantity': 2.0, 'unit': 'each'},
            ],
          },
          {
            'name': 'Milk',
            'display_text': 'Milk',
            'line_item_measurements': [
              {'quantity': .125, 'unit': 'l'},
            ],
          },
        ],
      });
      expect(list.items.first.item.key, 'local:rice');
      expect(list.text, 'Reviewed list');
    },
  );

  test('failed, unsafe, or stale responses retain the reviewed list', () async {
    final list = _list([item]);
    Future<Uri?> create(
      ApprovedGroceryPageRequest request, {
      required bool Function() current,
    }) =>
        InstacartGroceryReviewConnector(
          approvedMarkets: ['US'],
          requestReviewPage: request,
        ).createReviewLink(
          list: list,
          verifiedMarket: 'US',
          platform: TargetPlatform.android,
          userConfirmed: true,
          isCurrent: current,
        );
    expect(
      await create(
        ({required verifiedMarket, required shoppingList}) async =>
            throw StateError('Synthetic broker error'),
        current: () => true,
      ),
      isNull,
    );
    for (final link in [
      'https://www.instacart.com.evil.test/store/shopping_lists/test-list',
      'https://www.instacart.com/store/checkout',
      'http://www.instacart.com/store/shopping_lists/test-list',
    ]) {
      expect(
        await create(
          ({required verifiedMarket, required shoppingList}) async => link,
          current: () => true,
        ),
        isNull,
      );
    }
    var current = true;
    final reply = Completer<String>();
    final pending = create(
      ({required verifiedMarket, required shoppingList}) => reply.future,
      current: () => current,
    );
    current = false;
    reply.complete(_officialLink);
    expect(await pending, isNull);
    expect(list.items, [item]);
    expect(list.text, 'Reviewed list');
  });
}
