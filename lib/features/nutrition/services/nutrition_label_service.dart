import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../domain/printed_nutrition_label_draft.dart';
import 'meal_image_gateway_contract.dart' show maximumMealImageBytes;
import 'meal_vision_image_preprocessor.dart';

const nutritionLabelPurpose = 'nutrition_label_ocr';
const nutritionLabelIntegrityAction = 'read-nutrition-label';
const nutritionLabelPolicyVersion = '1';
const maximumNutritionLabelImageBytes = 2 * 1024 * 1024;

enum NutritionLabelFailure {
  retired,
  invalidImage,
  unavailable,
  invalidResponse,
  consent,
  denied,
  quota,
  requestExpired,
}

class NutritionLabelException implements Exception {
  const NutritionLabelException(this.failure);
  final NutritionLabelFailure failure;
  @override
  String toString() => 'NutritionLabelException(${failure.name})';
}

typedef NutritionLabelExchange =
    Future<({int status, Object? data})> Function({
      required bool capability,
      Map<String, Object?>? body,
      String? requestId,
      bool Function()? isCurrent,
    });
typedef NutritionLabelProtect =
    Future<Map<String, Object?>> Function({
      required String action,
      required Map<String, Object?> payload,
    });

class NutritionLabelConsent {
  NutritionLabelConsent._(this._visit);
  final Object _visit;
}

class PreparedNutritionLabelRequest {
  PreparedNutritionLabelRequest._(
    this.requestId,
    this.locale,
    List<Map<String, String>> images,
    List<Uint8List> previews,
  ) : images = List.unmodifiable(images.map(Map<String, String>.unmodifiable)),
      previews = List.unmodifiable(previews);
  final String requestId;
  final String locale;
  final List<Map<String, String>> images;
  final List<Uint8List> previews;
}

/// A distinct purpose-bound transport. It never invokes analyze-meal or saves food.
class NutritionLabelService {
  NutritionLabelService({
    required this.exchange,
    required this.protect,
    required this.recordConsent,
    this.preprocessor = const DefaultMealVisionImagePreprocessor(),
    String Function()? requestId,
  }) : _requestId = requestId ?? (() => const Uuid().v4());
  final NutritionLabelExchange exchange;
  final NutritionLabelProtect protect;
  final Future<bool> Function() recordConsent;
  final MealVisionImagePreprocessor preprocessor;
  final String Function() _requestId;

  static void _check(bool Function() current) {
    if (!current()) {
      throw const NutritionLabelException(NutritionLabelFailure.retired);
    }
  }

  Future<bool> available({required bool Function() isCurrent}) async {
    try {
      _check(isCurrent);
      final response = await exchange(
        capability: true,
        isCurrent: isCurrent,
      ).timeout(const Duration(seconds: 8));
      _check(isCurrent);
      final data = response.data;
      return response.status == 200 &&
          data is Map &&
          data['schema_version'] == 1 &&
          data['purpose'] == nutritionLabelPurpose &&
          data['available'] == true &&
          data['policy_version'] == nutritionLabelPolicyVersion &&
          data['max_images'] == 2 &&
          data['max_image_bytes'] == maximumNutritionLabelImageBytes;
    } on Object {
      return false;
    }
  }

  /// Call only after the separate label-upload disclosure was accepted.
  Future<NutritionLabelConsent?> consent({
    required Object visit,
    required bool Function() isCurrent,
  }) async {
    _check(isCurrent);
    final accepted = await recordConsent().timeout(const Duration(seconds: 8));
    _check(isCurrent);
    return accepted ? NutritionLabelConsent._(visit) : null;
  }

  Future<PreparedNutritionLabelRequest> prepare(
    List<XFile> files, {
    required String locale,
    required bool Function() isCurrent,
  }) async {
    _check(isCurrent);
    if (files.isEmpty || files.length > 2) {
      throw const NutritionLabelException(NutritionLabelFailure.invalidImage);
    }
    final images = <Map<String, String>>[], previews = <Uint8List>[];
    for (final file in files) {
      final length = await file.length();
      _check(isCurrent);
      if (length <= 0 || length > maximumMealImageBytes) {
        throw const NutritionLabelException(NutritionLabelFailure.invalidImage);
      }
      final bytes = await file.readAsBytes();
      _check(isCurrent);
      final mime = _mime(bytes);
      if (mime == null || (file.mimeType != null && file.mimeType != mime)) {
        throw const NutritionLabelException(NutritionLabelFailure.invalidImage);
      }
      final image = await preprocessor.prepare(bytes: bytes, mimeType: mime);
      _check(isCurrent);
      final actualHash = sha256.convert(image.bytes).toString();
      if (image.bytes.isEmpty ||
          image.bytes.length > maximumNutritionLabelImageBytes ||
          _mime(image.bytes) != image.mimeType ||
          image.sha256 != actualHash ||
          !image.reencoded) {
        throw const NutritionLabelException(NutritionLabelFailure.invalidImage);
      }
      images.add({
        'mime_type': image.mimeType,
        'image_base64': base64Encode(image.bytes),
        'image_sha256': actualHash,
      });
      previews.add(Uint8List.fromList(image.bytes));
    }
    final id = _requestId();
    if (!RegExp(r'^[A-Za-z0-9_-]{16,96}$').hasMatch(id)) {
      throw const NutritionLabelException(
        NutritionLabelFailure.invalidResponse,
      );
    }
    return PreparedNutritionLabelRequest._(
      id,
      BilLocalePolicy.canonicalSupportedTag(locale) ?? 'en',
      images,
      previews,
    );
  }

  /// Explicit retries reuse this prepared request ID and pixels, with a fresh
  /// one-use integrity grant. A changed selection must be prepared again.
  Future<PrintedNutritionLabelDraft> read(
    PreparedNutritionLabelRequest request, {
    required NutritionLabelConsent consent,
    required Object visit,
    required bool Function() isCurrent,
  }) async {
    _check(isCurrent);
    if (!identical(consent._visit, visit)) {
      throw const NutritionLabelException(NutritionLabelFailure.consent);
    }
    final body = await protect(
      action: nutritionLabelIntegrityAction,
      payload: {
        'schema_version': 1,
        'purpose': nutritionLabelPurpose,
        'request_id': request.requestId,
        'requested_locale': request.locale,
        'images': request.images,
      },
    ).timeout(const Duration(seconds: 25));
    _check(isCurrent);
    final integrity = body['_integrity'];
    if (integrity is! Map ||
        integrity['grant_id'] is! String ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          caseSensitive: false,
        ).hasMatch(integrity['grant_id'] as String)) {
      throw const NutritionLabelException(NutritionLabelFailure.unavailable);
    }
    final response = await exchange(
      capability: false,
      body: body,
      requestId: request.requestId,
      isCurrent: isCurrent,
    ).timeout(const Duration(seconds: 45));
    _check(isCurrent);
    if (response.status != 200) {
      if (response.status == 409 &&
          response.data is Map &&
          (response.data as Map)['error'] == 'label_request_expired') {
        throw const NutritionLabelException(
          NutritionLabelFailure.requestExpired,
        );
      }
      throw NutritionLabelException(switch (response.status) {
        401 || 403 => NutritionLabelFailure.denied,
        402 || 429 => NutritionLabelFailure.quota,
        _ => NutritionLabelFailure.unavailable,
      });
    }
    return decodeNutritionLabelResponse(
      response.data,
      requestId: request.requestId,
      locale: request.locale,
      imageCount: request.images.length,
    );
  }
}

String? _mime(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 255 &&
      bytes[1] == 216 &&
      bytes[2] == 255) {
    return 'image/jpeg';
  }
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  if (bytes.length >= 8 &&
      List.generate(8, (i) => bytes[i] == png[i]).every((v) => v)) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
      String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP') {
    return 'image/webp';
  }
  return null;
}

const printedLabelWireFields = <String, PrintedLabelField>{
  'product_name': PrintedLabelField.productName,
  'arabic_name': PrintedLabelField.arabicName,
  'barcode': PrintedLabelField.barcode,
  'basis': PrintedLabelField.basis,
  'printed_serving_weight': PrintedLabelField.printedServingWeight,
  'package_servings': PrintedLabelField.packageServings,
  'energy': PrintedLabelField.energy,
  'protein': PrintedLabelField.protein,
  'carbohydrates': PrintedLabelField.carbohydrates,
  'fat': PrintedLabelField.fat,
  'fiber': PrintedLabelField.fiber,
  'sodium': PrintedLabelField.sodium,
  'salt': PrintedLabelField.salt,
  'potassium': PrintedLabelField.potassium,
  'calcium': PrintedLabelField.calcium,
  'magnesium': PrintedLabelField.magnesium,
  'sugar': PrintedLabelField.sugar,
  'phosphorus': PrintedLabelField.phosphorus,
  'iron': PrintedLabelField.iron,
  'vitamin_c': PrintedLabelField.vitaminC,
  'saturated_fat': PrintedLabelField.saturatedFat,
  'polyunsaturated_fat': PrintedLabelField.polyunsaturatedFat,
  'monounsaturated_fat': PrintedLabelField.monounsaturatedFat,
  'trans_fat': PrintedLabelField.transFat,
  'cholesterol': PrintedLabelField.cholesterol,
  'vitamin_a': PrintedLabelField.vitaminA,
  'total_carbohydrates': PrintedLabelField.totalCarbohydrates,
  'net_carbohydrates': PrintedLabelField.netCarbohydrates,
  'preparation_state': PrintedLabelField.preparationState,
};

PrintedNutritionLabelDraft decodeNutritionLabelResponse(
  Object? data, {
  required String requestId,
  required String locale,
  required int imageCount,
}) {
  Never invalid() => throw const NutritionLabelException(
    NutritionLabelFailure.invalidResponse,
  );
  if (data is! Map ||
      jsonEncode(data).length > 64 * 1024 ||
      data['schema_version'] != 1 ||
      data['purpose'] != nutritionLabelPurpose ||
      data['request_id'] != requestId ||
      data['response_locale'] != locale) {
    invalid();
  }
  final fields = data['fields'];
  if (fields is! List || fields.isEmpty || fields.length > 120) invalid();
  String? text(Object? value, int max, {bool optional = false}) {
    if (value == null && optional) return null;
    if (value is! String ||
        value.trim().isEmpty ||
        value.length > max ||
        value.codeUnits.any((code) => code < 32 || code == 127)) {
      invalid();
    }
    return value.trim();
  }

  final readings = <PrintedLabelReading>[];
  for (final value in fields) {
    if (value is! Map ||
        !printedLabelWireFields.containsKey(value['field']) ||
        value['image_index'] is! int ||
        (value['image_index'] as int) < 0 ||
        (value['image_index'] as int) >= imageCount ||
        value['needs_confirmation'] != true ||
        value.keys.any(
          (key) => !const {
            'field',
            'raw_text',
            'raw_unit',
            'column',
            'image_index',
            'needs_confirmation',
          }.contains(key),
        )) {
      invalid();
    }
    readings.add(
      PrintedLabelReading(
        field: printedLabelWireFields[value['field']]!,
        rawText: text(value['raw_text'], 160)!,
        rawUnit: text(value['raw_unit'], 24, optional: true),
        column: text(value['column'], 80, optional: true),
        imageIndex: value['image_index'] as int,
        requiresConfirmation: true,
      ),
    );
  }
  return PrintedNutritionLabelDraft.fromReadings(readings: readings);
}
