import 'package:flutter/foundation.dart';

import '../../wellness/domain/recipe_content_localizer.dart';
import 'released_meal_plan.dart';

/// A read-only review of the visible grocery list. Internal item identities and
/// pantry status remain local, even if the user later chooses a partner.
final class PlannerGroceryExport {
  PlannerGroceryExport({
    required this.title,
    required this.text,
    required Iterable<PlannerGroceryExportItem> items,
  }) : items = List.unmodifiable(items);

  final String title;
  final String text;
  final List<PlannerGroceryExportItem> items;
}

final class PlannerGroceryExportItem {
  const PlannerGroceryExportItem({
    required this.item,
    required this.remaining,
    required this.purchased,
    required this.markedAtHome,
  });

  final PlannerGroceryItem item;
  final double remaining;
  final bool purchased;
  final bool markedAtHome;

  bool get needsPurchase => !purchased && !markedAtHome && remaining != 0;
}

enum PlannerGroceryPartnerAvailability {
  approvalRequired,
  unsupportedMarket,
  unsupportedPlatform,
  noItemsNeeded,
  quantitiesNeedReview,
  ready,
}

typedef ApprovedGroceryPageRequest =
    Future<String?> Function({
      required String verifiedMarket,
      required Map<String, Object?> shoppingList,
    });

/// The adapter accepts an approved, server-side list-creation transport.
/// Leave the transport absent until the app and markets have partner approval.
/// The transport creates review pages only and owns credentials and caching.
final class InstacartGroceryReviewConnector {
  InstacartGroceryReviewConnector({
    required Iterable<String> approvedMarkets,
    this.requestReviewPage,
  }) : _approvedMarkets = Set.unmodifiable(
         approvedMarkets.map(_normalizeMarket),
       );

  final Set<String> _approvedMarkets;
  final ApprovedGroceryPageRequest? requestReviewPage;
  static const _marketCountries = {'US', 'CA'};
  static const _platforms = {TargetPlatform.android, TargetPlatform.iOS};

  PlannerGroceryPartnerAvailability availability({
    required PlannerGroceryExport list,
    required String verifiedMarket,
    required TargetPlatform? platform,
  }) {
    final market = _normalizeMarket(verifiedMarket);
    if (!_marketCountries.contains(market)) {
      return PlannerGroceryPartnerAvailability.unsupportedMarket;
    }
    if (!_platforms.contains(platform)) {
      return PlannerGroceryPartnerAvailability.unsupportedPlatform;
    }
    if (requestReviewPage == null || !_approvedMarkets.contains(market)) {
      return PlannerGroceryPartnerAvailability.approvalRequired;
    }
    final outstanding = list.items.where((row) => row.needsPurchase);
    if (outstanding.isEmpty) {
      return PlannerGroceryPartnerAvailability.noItemsNeeded;
    }
    if (outstanding.any(
      (row) =>
          row.item.measurement == null ||
          !row.remaining.isFinite ||
          row.remaining <= 0 ||
          !row.item.amount.isFinite ||
          row.remaining > row.item.amount ||
          row.item.title.trim().isEmpty,
    )) {
      return PlannerGroceryPartnerAvailability.quantitiesNeedReview;
    }
    return PlannerGroceryPartnerAvailability.ready;
  }

  Future<Uri?> createReviewLink({
    required PlannerGroceryExport list,
    required String verifiedMarket,
    required TargetPlatform? platform,
    required bool userConfirmed,
    required bool Function() isCurrent,
  }) async {
    if (!userConfirmed ||
        !isCurrent() ||
        availability(
              list: list,
              verifiedMarket: verifiedMarket,
              platform: platform,
            ) !=
            PlannerGroceryPartnerAvailability.ready) {
      return null;
    }
    try {
      final link = await requestReviewPage!(
        verifiedMarket: _normalizeMarket(verifiedMarket),
        shoppingList: {
          'title': list.title,
          'link_type': 'shopping_list',
          'line_items': [
            for (final row in list.items.where((r) => r.needsPurchase))
              {
                'name': _partnerName(row.item),
                'display_text': row.item.title,
                'line_item_measurements': [
                  {
                    'quantity': row.remaining,
                    'unit': switch (row.item.measurement!) {
                      PlannerPantryUnit.piece => 'each',
                      final unit => unit.name,
                    },
                  },
                ],
              },
          ],
        },
      );
      if (!isCurrent() || link == null) return null;
      return _officialShoppingList(link);
    } on Object {
      // The owner can still copy or share the same read-only list.
      return null;
    }
  }

  static String _partnerName(PlannerGroceryItem item) =>
      switch (item.ingredientId) {
        final ingredient? => RecipeContentLocalizer.ingredientName(
          ingredient,
          'en',
        ),
        null => item.title,
      };

  static String _normalizeMarket(String value) => value.trim().toUpperCase();

  static Uri? _officialShoppingList(String link) {
    if (link.length > 4096) return null;
    final uri = Uri.tryParse(link);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'www.instacart.com' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasFragment ||
        !RegExp(r'^/store/shopping_lists/[a-zA-Z0-9_-]+$').hasMatch(uri.path)) {
      return null;
    }
    return uri;
  }
}
