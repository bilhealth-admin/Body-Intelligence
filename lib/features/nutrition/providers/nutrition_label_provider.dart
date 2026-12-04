import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/security/bil_mobile_integrity_service.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../community/services/community_owner_operation.dart';
import '../presentation/meal_vision_consent_gate.dart'
    show mealVisionConsentClient;
import '../services/nutrition_label_service.dart';

final nutritionLabelServiceProvider = Provider<NutritionLabelService?>((ref) {
  final client = mealVisionConsentClient();
  final owner = ref.watch(verifiedEntitlementOwnerIdProvider);
  final visit = ref.watch(verifiedEntitlementOwnerVisitProvider);
  if (client == null || owner == null) return null;
  var active = true;
  ref.onDispose(() => active = false);
  bool current() =>
      active &&
      client.auth.currentSession?.user.id == owner &&
      ref.read(verifiedEntitlementOwnerIdProvider) == owner &&
      ref.read(verifiedEntitlementOwnerVisitProvider) == visit;
  return NutritionLabelService(
    protect: ({required action, required payload}) =>
        CommunityOwnerOperation.run(
          client: client,
          ownerId: owner,
          isCurrentOwner: current,
          action: (_) => BilMobileIntegrityService.instance.protect(
            action: action,
            payload: payload,
          ),
        ),
    recordConsent: () => CommunityOwnerOperation.run(
      client: client,
      ownerId: owner,
      isCurrentOwner: current,
      action: (_) async =>
          await client.rpc(
            'bil_record_nutrition_label_consent_v1',
            params: {
              'p_allowed': true,
              'p_policy_version': nutritionLabelPolicyVersion,
            },
          ) ==
          true,
    ),
    exchange: ({required capability, body, requestId, isCurrent}) async {
      try {
        final response = await CommunityOwnerOperation.run(
          client: client,
          ownerId: owner,
          isCurrentOwner: () => current() && isCurrent?.call() != false,
          action: (_) => client.functions.invoke(
            'read-nutrition-label',
            method: capability ? HttpMethod.get : HttpMethod.post,
            body: body,
            headers: requestId == null
                ? null
                : {'x-idempotency-key': requestId},
          ),
        );
        return (status: response.status, data: response.data);
      } on FunctionException catch (error) {
        return (status: error.status, data: error.details);
      }
    },
  );
});

/// The authenticated server owns plan, trial and funded Boost eligibility.
/// Errors/loading/old owners never reveal an option.
final nutritionLabelCapabilityProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final owner = ref.watch(verifiedEntitlementOwnerIdProvider);
  final visit = ref.watch(verifiedEntitlementOwnerVisitProvider);
  final auth = ref.watch(verifiedEntitlementAuthClientProvider);
  final ownerFailed = ref.watch(verifiedEntitlementOwnerProvider).hasError;
  final service = ref.watch(nutritionLabelServiceProvider);
  var active = true;
  ref.onDispose(() => active = false);
  bool current() =>
      active &&
      owner != null &&
      !ownerFailed &&
      auth?.currentSession?.user.id == owner &&
      ref.read(verifiedEntitlementOwnerIdProvider) == owner &&
      ref.read(verifiedEntitlementOwnerVisitProvider) == visit;
  if (service == null || !current()) {
    return false;
  }
  return service.available(isCurrent: current);
});
