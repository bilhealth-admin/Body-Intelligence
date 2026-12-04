import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../community/services/community_owner_operation.dart';
import '../../nutrition/presentation/meal_vision_consent_gate.dart'
    show mealVisionConsentClient;
import '../../nutrition/services/food_search_normalizer.dart';
import '../../nutrition/services/meal_vision_image_preprocessor.dart';

const _purpose = 'pantry_photo_ingredients';
const _policyVersion = '1';
const _maxImageBytes = 2 * 1024 * 1024;

final plannerPantryPhotoRecognitionProvider =
    Provider<PlannerPantryPhotoRecognition?>((ref) {
      if (kIsWeb ||
          !const {
            TargetPlatform.iOS,
            TargetPlatform.android,
          }.contains(defaultTargetPlatform)) {
        return null;
      }
      final client = mealVisionConsentClient();
      final owner = ref.watch(verifiedEntitlementOwnerIdProvider);
      final visit = ref.watch(verifiedEntitlementOwnerVisitProvider);
      if (client == null || owner == null) return null;
      final retired = Completer<void>();
      ref.onDispose(retired.complete);
      bool current() =>
          !retired.isCompleted &&
          client.auth.currentSession?.user.id == owner &&
          ref.read(verifiedEntitlementOwnerIdProvider) == owner &&
          ref.read(verifiedEntitlementOwnerVisitProvider) == visit;

      return PlannerPantryPhotoRecognition(
        exchange:
            ({body, requestId, required isCurrent, required abort}) async {
              try {
                final response = await CommunityOwnerOperation.run(
                  client: client,
                  ownerId: owner,
                  isCurrentOwner: () => current() && isCurrent(),
                  action: (_) => client.functions.invoke(
                    'analyze-meal',
                    method: body == null ? HttpMethod.get : HttpMethod.post,
                    queryParameters: const {'purpose': _purpose},
                    body: body,
                    headers: requestId == null
                        ? null
                        : {'x-idempotency-key': requestId},
                    abortSignal: Future.any([abort, retired.future]),
                  ),
                );
                return (status: response.status, data: response.data);
              } on FunctionException catch (error) {
                return (status: error.status, data: error.details);
              }
            },
      );
    });

enum PantryPhotoRecognitionAvailability { ready, privacyDisabled, unavailable }

typedef PantryPhotoSuggestion = ({String name, double confidence});

typedef PantryPhotoExchange =
    Future<({int status, Object? data})> Function({
      Map<String, Object?>? body,
      String? requestId,
      required bool Function() isCurrent,
      required Future<void> abort,
    });

/// Sends only a metadata-free copy of the image explicitly approved for this
/// session. The response is a list of suggestions, never saved nutrition.
final class PlannerPantryPhotoRecognition {
  const PlannerPantryPhotoRecognition({
    required this.exchange,
    this.preprocessor = const DefaultMealVisionImagePreprocessor(),
  });

  final PantryPhotoExchange exchange;
  final MealVisionImagePreprocessor preprocessor;

  Future<PantryPhotoRecognitionAvailability> availability({
    required bool Function() isCurrent,
    required Future<void> abort,
  }) async {
    try {
      if (!isCurrent()) return PantryPhotoRecognitionAvailability.unavailable;
      final result = await exchange(
        isCurrent: isCurrent,
        abort: abort,
      ).timeout(const Duration(seconds: 8));
      final data = result.data;
      if (!isCurrent() || data is! Map) {
        return PantryPhotoRecognitionAvailability.unavailable;
      }
      if (result.status == 403 &&
          data['error'] == 'meal_vision_ai_consent_required') {
        return PantryPhotoRecognitionAvailability.privacyDisabled;
      }
      if (result.status == 200 &&
          data['purpose'] == _purpose &&
          data['schema_version'] == 1 &&
          data['policy_version'] == _policyVersion &&
          data['max_image_bytes'] == _maxImageBytes &&
          data['available'] == true) {
        return PantryPhotoRecognitionAvailability.ready;
      }
    } on Object {
      // The offline barcode and text flows do not depend on this capability.
    }
    return PantryPhotoRecognitionAvailability.unavailable;
  }

  Future<List<PantryPhotoSuggestion>?> recognize(
    Uint8List bytes, {
    required String locale,
    required bool uploadConfirmed,
    required bool Function() isCurrent,
    required Future<void> abort,
  }) async {
    if (!uploadConfirmed || !isCurrent()) return null;
    final mimeType = _sourceMime(bytes);
    if (mimeType == null) return null;
    try {
      final image = await preprocessor.prepare(
        bytes: bytes,
        mimeType: mimeType,
      );
      if (!isCurrent() ||
          !image.reencoded ||
          image.mimeType != 'image/jpeg' ||
          _sourceMime(image.bytes) != 'image/jpeg' ||
          image.bytes.length > _maxImageBytes ||
          sha256.convert(image.bytes).toString() != image.sha256) {
        return null;
      }
      final tag = BilLocalePolicy.canonicalSupportedTag(locale) ?? 'en';
      final requestId = sha256
          .convert(
            utf8.encode('$_purpose:$_policyVersion:$tag:${image.sha256}'),
          )
          .toString();
      final reply = await exchange(
        requestId: requestId,
        isCurrent: isCurrent,
        abort: abort,
        body: {
          'purpose': _purpose,
          'schema_version': 1,
          'consent': true,
          'policy_version': _policyVersion,
          'requested_locale': tag,
          'mime_type': image.mimeType,
          'image_base64': base64Encode(image.bytes),
        },
      ).timeout(const Duration(seconds: 58));
      if (!isCurrent() || reply.data is! Map) return null;
      final data = reply.data as Map;
      if (reply.status == 422 && data['error'] == 'non_food_or_unrecognized') {
        return const [];
      }
      final candidates = data['candidates'];
      if (reply.status != 200 ||
          data['purpose'] != _purpose ||
          data['schema_version'] != 1 ||
          data['request_id'] != requestId ||
          data['response_locale'] != tag ||
          candidates is! List ||
          candidates.length > 12) {
        return null;
      }
      final names = <String, PantryPhotoSuggestion>{};
      for (final row in candidates) {
        if (row is! Map ||
            row['name'] is! String ||
            row['confidence'] is! num) {
          return null;
        }
        final name = (row['name'] as String).trim();
        final score = (row['confidence'] as num).toDouble();
        final key = FoodSearchNormalizer.normalize(name);
        if (name.length > 150 ||
            key.isEmpty ||
            !score.isFinite ||
            score < 0 ||
            score > 1) {
          return null;
        }
        if ((names[key]?.confidence ?? -1) < score) {
          names[key] = (name: name, confidence: score);
        }
      }
      return List.unmodifiable(names.values);
    } on Object {
      return null;
    }
  }
}

String? _sourceMime(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8 &&
      listEquals(bytes.sublist(0, 8), const [
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ])) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'image/webp';
  }
  return null;
}
