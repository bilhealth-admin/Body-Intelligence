import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/features/meal_planner/services/planner_pantry_photo_recognition.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_vision_image_preprocessor.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/meal_vision_image_fixtures.dart';

const purpose = 'pantry_photo_ingredients';

void main() {
  test('only confirmed bytes are reencoded, purpose bound, and sent', () async {
    var calls = 0;
    final ids = <String?>[];
    final service = PlannerPantryPhotoRecognition(
      exchange: ({body, requestId, required isCurrent, required abort}) async {
        calls++;
        ids.add(requestId);
        expect(isCurrent(), true);
        expect(body!['purpose'], purpose);
        expect(body['consent'], true);
        expect(body['requested_locale'], 'ar');
        expect(body['mime_type'], 'image/jpeg');
        expect(base64Decode(body['image_base64'] as String).take(3), [
          0xff,
          0xd8,
          0xff,
        ]);
        return (
          status: 200,
          data: {
            'purpose': purpose,
            'schema_version': 1,
            'request_id': requestId,
            'response_locale': 'ar',
            'candidates': [
              {'name': 'بصل', 'confidence': .6, 'amount': 99},
              {'name': 'بصل', 'confidence': .9, 'expiry': '2026-12-03'},
            ],
          },
        );
      },
    );
    final abort = Completer<void>();
    addTearDown(abort.complete);
    final bytes = validMealVisionPngBytes();
    Future<List<PantryPhotoSuggestion>?> call(bool confirmed) =>
        service.recognize(
          bytes,
          locale: 'ar',
          uploadConfirmed: confirmed,
          isCurrent: () => true,
          abort: abort.future,
        );
    expect(await call(false), isNull);
    expect(calls, 0);
    expect(await call(true), [(name: 'بصل', confidence: .9)]);
    expect(await call(true), [(name: 'بصل', confidence: .9)]);
    expect(calls, 2);
    expect(ids.first, ids.last);
    expect(ids.first, hasLength(64));
  });

  test(
    'capability checks send no photo and identify a revoked master switch',
    () async {
      var calls = 0;
      final service = PlannerPantryPhotoRecognition(
        exchange:
            ({body, requestId, required isCurrent, required abort}) async {
              calls++;
              expect(body, isNull);
              expect(requestId, isNull);
              return (
                status: 403,
                data: {'error': 'meal_vision_ai_consent_required'},
              );
            },
      );
      final abort = Completer<void>();
      addTearDown(abort.complete);
      expect(
        await service.availability(isCurrent: () => true, abort: abort.future),
        PantryPhotoRecognitionAvailability.privacyDisabled,
      );
      expect(calls, 1);
    },
  );

  test('owner retirement during preprocessing stops the upload', () async {
    var current = true;
    final abort = Completer<void>();
    addTearDown(abort.complete);
    final service = PlannerPantryPhotoRecognition(
      preprocessor: _RetiringNormalizer(() => current = false),
      exchange: ({body, requestId, required isCurrent, required abort}) {
        fail('Retired requests must not dispatch');
      },
    );
    expect(
      await service.recognize(
        validMealVisionJpegBytes(),
        locale: 'en',
        uploadConfirmed: true,
        isCurrent: () => current,
        abort: abort.future,
      ),
      isNull,
    );
  });
}

class _RetiringNormalizer implements MealVisionImagePreprocessor {
  _RetiringNormalizer(this.retire);
  final void Function() retire;

  @override
  Future<MealVisionPreparedImage> prepare({
    required List<int> bytes,
    required String mimeType,
  }) async {
    final prepared = await const DefaultMealVisionImagePreprocessor().prepare(
      bytes: bytes,
      mimeType: mimeType,
    );
    retire();
    return prepared;
  }
}
