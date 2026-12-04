import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/environment/app_environment.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../profile/providers/user_profile_provider.dart';
import 'planner_grocery_export.dart';

final class PlannerGroceryPartnerAccess {
  const PlannerGroceryPartnerAccess({
    required this.market,
    required this.platform,
    required this.connector,
  });

  final String market;
  final TargetPlatform platform;
  final InstacartGroceryReviewConnector connector;
}

/// Dev/approved build admission plus server-side availability for the current
/// account. These lookups do not send a grocery list or open a partner page.
final plannerGroceryPartnerAccessProvider =
    FutureProvider.autoDispose<PlannerGroceryPartnerAccess?>((ref) async {
      const enabled = bool.fromEnvironment('BIL_INSTACART_REVIEW_ENABLED');
      const configuredMarkets = String.fromEnvironment(
        'BIL_INSTACART_REVIEW_MARKETS',
      );
      if (!enabled || kIsWeb || !AppEnvironment.supabaseRuntimeReady) {
        return null;
      }
      final platform = defaultTargetPlatform;
      if (platform != TargetPlatform.iOS &&
          platform != TargetPlatform.android) {
        return null;
      }

      final owner = ref.watch(preferencesRepositoryProvider).localOwnerId;
      final ownerVisit = ref.watch(verifiedEntitlementOwnerVisitProvider);
      final client = Supabase.instance.client;
      if (owner == null || client.auth.currentUser?.id != owner) return null;
      final storefront = ref.watch(storefrontPurchaseClientProvider);
      bool current() =>
          ref.mounted &&
          ref.read(preferencesRepositoryProvider).localOwnerId == owner &&
          ref.read(verifiedEntitlementOwnerVisitProvider) == ownerVisit &&
          client.auth.currentUser?.id == owner;

      try {
        final storeCountry = await storefront.countryCode().timeout(
          const Duration(seconds: 4),
        );
        if (!current()) return null;
        final market = switch (storeCountry.trim().toUpperCase()) {
          'US' || 'USA' => 'US',
          'CA' || 'CAN' => 'CA',
          _ => null,
        };
        final markets = configuredMarkets
            .split(',')
            .map((part) => part.trim().toUpperCase());
        if (market == null || !markets.contains(market)) return null;

        Future<Map<String, dynamic>?> request(Map<String, Object?> body) async {
          final session = client.auth.currentSession;
          if (!current() || session == null || session.user.id != owner) {
            return null;
          }
          final result = await client.functions.invoke(
            'grocery-review-link-v1',
            headers: {'Authorization': 'Bearer ${session.accessToken}'},
            body: body,
            abortSignal: Future<void>.delayed(const Duration(seconds: 17)),
          );
          final data = result.data;
          return current() && data is Map<String, dynamic> ? data : null;
        }

        final available = await request({
          'action': 'availability',
          'market': market,
        });
        if (!current() || available?['available'] != true) return null;
        return PlannerGroceryPartnerAccess(
          market: market,
          platform: platform,
          connector: InstacartGroceryReviewConnector(
            approvedMarkets: [market],
            requestReviewPage:
                ({required verifiedMarket, required shoppingList}) async {
                  if (verifiedMarket != market || !current()) return null;
                  final result = await request({
                    'action': 'create_review',
                    'market': market,
                    'shopping_list': shoppingList,
                  });
                  final link = result?['url'];
                  return link is String ? link : null;
                },
          ),
        );
      } on Object {
        return null;
      }
    });
