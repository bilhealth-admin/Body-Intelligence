import 'dart:typed_data';

import 'package:body_intelligence_log/features/nutrition/domain/printed_nutrition_label_draft.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_vision_image_preprocessor.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_label_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

class _Pixels implements MealVisionImagePreprocessor {
  Uint8List? output;
  String? reportedHash;
  void Function()? after;
  @override
  Future<MealVisionPreparedImage> prepare({
    required List<int> bytes,
    required String mimeType,
  }) async {
    final clean = output ?? Uint8List.fromList(bytes);
    after?.call();
    return MealVisionPreparedImage(
      bytes: clean,
      mimeType: 'image/png',
      sha256: reportedHash ?? sha256.convert(clean).toString(),
      width: 8,
      height: 8,
      reencoded: true,
      orientationCorrected: false,
    );
  }
}

XFile syntheticLabelImage() => XFile.fromData(
  Uint8List.fromList(img.encodePng(img.Image(width: 8, height: 8))),
  mimeType: 'image/png',
  name: 'synthetic-label.png',
);

Map<String, Object?> labelResponse(String requestId, {String locale = 'ar'}) =>
    {
      'schema_version': 1,
      'purpose': nutritionLabelPurpose,
      'request_id': requestId,
      'response_locale': locale,
      'fields': [
        {
          'field': 'basis',
          'raw_text': 'لكل ١٠٠ مل',
          'image_index': 0,
          'needs_confirmation': true,
        },
        {
          'field': 'energy',
          'raw_text': '٤١٨٫٤',
          'raw_unit': 'kJ',
          'image_index': 0,
          'needs_confirmation': true,
        },
        {
          'field': 'sodium',
          'raw_text': '0',
          'raw_unit': 'mg',
          'image_index': 0,
          'needs_confirmation': true,
        },
      ],
    };

class _Fixture {
  final pixels = _Pixels();
  final events = <String>[];
  final posts = <Map<String, Object?>>[];
  final requestIds = <String?>[];
  bool current = true, grantConsent = true;
  void Function()? onConsent, onProtect, onPost;
  int nextStatus = 200, ids = 0, grants = 0;
  Object? overrideData;
  late final service = NutritionLabelService(
    preprocessor: pixels,
    requestId: () => 'synthetic_label_request_${++ids}',
    recordConsent: () async {
      events.add('consent');
      onConsent?.call();
      return grantConsent;
    },
    protect: ({required action, required payload}) async {
      expect(action, 'read-nutrition-label');
      events.add('integrity');
      onProtect?.call();
      grants++;
      return {
        ...payload,
        '_integrity': {
          'grant_id':
              '00000000-0000-4000-8000-${grants.toString().padLeft(12, '0')}',
        },
      };
    },
    exchange: ({required capability, body, requestId, isCurrent}) async {
      if (capability) {
        return (
          status: nextStatus,
          data:
              overrideData ??
              {
                'schema_version': 1,
                'purpose': nutritionLabelPurpose,
                'available': true,
                'policy_version': '1',
                'max_images': 2,
                'max_image_bytes': 2097152,
              },
        );
      }
      events.add('upload');
      posts.add(body!);
      requestIds.add(requestId);
      onPost?.call();
      return (
        status: nextStatus,
        data: overrideData ?? labelResponse(requestId!),
      );
    },
  );
  Future<PreparedNutritionLabelRequest> prepare([int count = 1]) =>
      service.prepare(
        List.generate(count, (_) => syntheticLabelImage()),
        locale: 'ar',
        isCurrent: () => current,
      );
  Future<NutritionLabelConsent?> consent(Object visit) =>
      service.consent(visit: visit, isCurrent: () => current);
}

Matcher failure(NutritionLabelFailure expected) =>
    isA<NutritionLabelException>().having(
      (error) => error.failure,
      'failure',
      expected,
    );

void main() {
  test('new printed qualifiers decode without rewriting legacy fields', () {
    final data = labelResponse('synthetic_label_request_1');
    (data['fields']! as List<Map<String, Object>>).addAll([
      {
        'field': 'carbohydrates',
        'raw_text': '10',
        'raw_unit': 'g',
        'image_index': 0,
        'needs_confirmation': true,
      },
      {
        'field': 'net_carbohydrates',
        'raw_text': '7',
        'raw_unit': 'g',
        'image_index': 0,
        'needs_confirmation': true,
      },
      {
        'field': 'preparation_state',
        'raw_text': 'cooked',
        'image_index': 0,
        'needs_confirmation': true,
      },
    ]);
    final draft = decodeNutritionLabelResponse(
      data,
      requestId: 'synthetic_label_request_1',
      locale: 'ar',
      imageCount: 1,
    );
    expect(draft.prefill(PrintedLabelField.carbohydrates), isNull);
    expect(draft.prefill(PrintedLabelField.totalCarbohydrates), isNull);
    expect(draft.prefill(PrintedLabelField.netCarbohydrates)!.amount, 7);
    expect(draft.prefill(PrintedLabelField.preparationState)!.text, 'cooked');
    expect(
      draft
          .field(PrintedLabelField.preparationState)
          .readings
          .single
          .confidence,
      isNull,
    );
  });

  test(
    'deployed capability validates exact purpose policy and limits',
    () async {
      final f = _Fixture();
      expect(await f.service.available(isCurrent: () => f.current), isTrue);
      for (final data in [
        null,
        {'available': true},
        {
          'schema_version': 2,
          'purpose': nutritionLabelPurpose,
          'available': true,
        },
        {'schema_version': 1, 'purpose': 'meal_vision_ai', 'available': true},
      ]) {
        f.overrideData = data ?? false;
        expect(await f.service.available(isCurrent: () => f.current), isFalse);
      }
      f.current = false;
      expect(await f.service.available(isCurrent: () => f.current), isFalse);
      expect(f.posts, isEmpty);
    },
  );

  test('count and MIME mismatches fail before any upload or consent', () async {
    final f = _Fixture();
    for (final count in [0, 3]) {
      await expectLater(
        f.prepare(count),
        throwsA(failure(NutritionLabelFailure.invalidImage)),
      );
    }
    final wrongMime = XFile.fromData(
      await syntheticLabelImage().readAsBytes(),
      mimeType: 'image/jpeg',
    );
    await expectLater(
      f.service.prepare([wrongMime], locale: 'ar', isCurrent: () => true),
      throwsA(failure(NutritionLabelFailure.invalidImage)),
    );
    expect(f.events, isEmpty);
  });

  test(
    'sanitized output is bounded and hash checked before transmission',
    () async {
      final f = _Fixture();
      f.pixels.reportedHash = 'incorrect';
      await expectLater(
        f.prepare(),
        throwsA(failure(NutritionLabelFailure.invalidImage)),
      );
      f.pixels.reportedHash = null;
      f.pixels.output = Uint8List(maximumNutritionLabelImageBytes + 1)
        ..setAll(0, [137, 80, 78, 71, 13, 10, 26, 10]);
      await expectLater(
        f.prepare(),
        throwsA(failure(NutritionLabelFailure.invalidImage)),
      );
      expect(f.posts, isEmpty);
    },
  );

  test(
    'two prepared images use exact contract and immutable wire pixels',
    () async {
      final f = _Fixture(), visit = Object();
      final request = await f.prepare(2);
      final encoded = request.images.first['image_base64'];
      request.previews.first[0] = 0;
      expect(request.images.first['image_base64'], encoded);
      expect(
        () => request.images.first['mime_type'] = 'image/jpeg',
        throwsUnsupportedError,
      );
      final consent = (await f.consent(visit))!;
      final draft = await f.service.read(
        request,
        consent: consent,
        visit: visit,
        isCurrent: () => true,
      );
      expect(f.events, ['consent', 'integrity', 'upload']);
      expect(f.posts.single.keys.toSet(), {
        'schema_version',
        'purpose',
        'request_id',
        'requested_locale',
        'images',
        '_integrity',
      });
      expect((f.posts.single['images'] as List).length, 2);
      expect(f.requestIds.single, request.requestId);
      expect(draft.prefill(PrintedLabelField.sodium)!.amount, 0);
      expect(draft.prefill(PrintedLabelField.energy)!.amount, 418.4);
    },
  );

  test('failed consent does not mint upload permission', () async {
    final f = _Fixture()..grantConsent = false;
    expect(await f.consent(Object()), isNull);
    expect(f.events, ['consent']);
    expect(f.posts, isEmpty);
  });

  test(
    'consent is bound to exact visit and cannot follow a later account visit',
    () async {
      final f = _Fixture(), visit = Object();
      final request = await f.prepare(), consent = (await f.consent(visit))!;
      await expectLater(
        f.service.read(
          request,
          consent: consent,
          visit: Object(),
          isCurrent: () => true,
        ),
        throwsA(failure(NutritionLabelFailure.consent)),
      );
      expect(f.posts, isEmpty);
    },
  );

  test(
    'retirement after preparation consent or integrity prevents upload',
    () async {
      for (final phase in ['pixels', 'consent', 'integrity']) {
        final f = _Fixture(), visit = Object();
        if (phase == 'pixels') f.pixels.after = () => f.current = false;
        try {
          final request = await f.prepare();
          if (phase == 'consent') f.onConsent = () => f.current = false;
          final consent = (await f.consent(visit))!;
          if (phase == 'integrity') f.onProtect = () => f.current = false;
          await f.service.read(
            request,
            consent: consent,
            visit: visit,
            isCurrent: () => f.current,
          );
          fail('retired $phase continued');
        } on NutritionLabelException catch (error) {
          expect(error.failure, NutritionLabelFailure.retired);
        }
        expect(f.posts, isEmpty, reason: phase);
      }
    },
  );

  test(
    'uncertain retry keeps request and pixels while renewing integrity',
    () async {
      final f = _Fixture(), visit = Object();
      final request = await f.prepare(), consent = (await f.consent(visit))!;
      f.nextStatus = 503;
      await expectLater(
        f.service.read(
          request,
          consent: consent,
          visit: visit,
          isCurrent: () => true,
        ),
        throwsA(failure(NutritionLabelFailure.unavailable)),
      );
      f.nextStatus = 200;
      await f.service.read(
        request,
        consent: consent,
        visit: visit,
        isCurrent: () => true,
      );
      expect(f.requestIds, [request.requestId, request.requestId]);
      expect(f.posts[0]['images'], f.posts[1]['images']);
      expect(f.posts[0]['_integrity'], isNot(f.posts[1]['_integrity']));
    },
  );

  test(
    'terminal expired request is distinguishable from uncertain transport',
    () async {
      final f = _Fixture(), visit = Object();
      final request = await f.prepare(), consent = (await f.consent(visit))!;
      f.nextStatus = 409;
      f.overrideData = {'error': 'label_request_expired'};
      await expectLater(
        f.service.read(
          request,
          consent: consent,
          visit: visit,
          isCurrent: () => true,
        ),
        throwsA(failure(NutritionLabelFailure.requestExpired)),
      );
      expect((await f.prepare()).requestId, isNot(request.requestId));
    },
  );

  test('stale response is rejected after server completion', () async {
    final f = _Fixture(), visit = Object();
    final request = await f.prepare(), consent = (await f.consent(visit))!;
    f.onPost = () => f.current = false;
    await expectLater(
      f.service.read(
        request,
        consent: consent,
        visit: visit,
        isCurrent: () => f.current,
      ),
      throwsA(failure(NutritionLabelFailure.retired)),
    );
  });

  test(
    'decoder rejects wrong identity locale purpose columns and field schema',
    () {
      for (final changed in <Map<String, Object?>>[
        {'request_id': 'other'},
        {'response_locale': 'en'},
        {'purpose': 'meal_vision_ai'},
        {'schema_version': 2},
        {
          'fields': [
            {
              'field': 'energy',
              'raw_text': '2',
              'image_index': 2,
              'needs_confirmation': true,
            },
          ],
        },
        {
          'fields': [
            {
              'field': 'energy',
              'raw_text': '2',
              'image_index': 0,
              'needs_confirmation': false,
            },
          ],
        },
        {
          'fields': [
            {
              'field': 'energy',
              'raw_text': '2',
              'image_index': 0,
              'needs_confirmation': true,
              'confidence': 1,
            },
          ],
        },
        {
          'fields': [
            {
              'field': 'energy',
              'raw_text': '2',
              'image_index': 0,
              'needs_confirmation': true,
              'column': '',
            },
          ],
        },
      ]) {
        expect(
          () => decodeNutritionLabelResponse(
            {...labelResponse('synthetic_label_request_1'), ...changed},
            requestId: 'synthetic_label_request_1',
            locale: 'ar',
            imageCount: 1,
          ),
          throwsA(failure(NutritionLabelFailure.invalidResponse)),
        );
      }
    },
  );
}
