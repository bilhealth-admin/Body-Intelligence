import 'dart:async';
import 'dart:typed_data';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_image_analysis_service.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_vision_image_preprocessor.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  test(
    'legacy photo stops when the diary visit ends during preparation',
    () async {
      final imageWork = _HeldImagePreparation();
      var current = true;
      var requests = 0;
      final service = MealImageAnalysisService(
        schemaVersion: 1,
        endpoint: 'https://example.invalid/meal',
        accessToken: () => 'fixture',
        imagePreprocessor: imageWork,
        gatewayPost: ({required uri, required headers, required body}) async {
          requests++;
          return const MealImageGatewayResponse(statusCode: 503, body: '{}');
        },
      );

      final result = service.analyzeForOwner(
        XFile.fromData(
          Uint8List.fromList([255, 216, 255]),
          mimeType: 'image/jpeg',
        ),
        isCurrent: () => current,
      );
      final assertion = expectLater(
        result,
        throwsA(
          isA<MealImageAnalysisException>().having(
            (error) => error.failure,
            'failure',
            MealImageAnalysisFailure.authenticationRequired,
          ),
        ),
      );
      await imageWork.started.future;
      current = false;
      imageWork.resume.complete();
      await assertion;
      expect(requests, 0);
    },
  );

  test(
    'legacy review rolls back when its diary visit ends during save',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final food = await FoodRepository(database).addFood(
        name: 'Test oats',
        category: 'grains',
        calories: 120,
        protein: 4,
        carbs: 22,
        fats: 2,
        servingSize: 100,
        servingUnit: 'g',
        isCustom: true,
      );
      final repository = MealRepository(database);
      final day = DateTime(2026, 11, 25);
      final selection = [(foodId: food, quantity: 50.0, quantityInGrams: true)];
      var checks = 0;

      await expectLater(
        repository.addReviewedVisionItemsAtomically(
          date: day,
          mealType: 'breakfast',
          visionRequestId: 'local-meal-review',
          items: selection,
          isCurrent: () => ++checks < 4,
        ),
        throwsStateError,
      );
      expect(await database.select(database.meals).get(), isEmpty);
      expect(await database.select(database.mealItems).get(), isEmpty);

      await repository.addReviewedVisionItemsAtomically(
        date: day,
        mealType: 'breakfast',
        visionRequestId: 'local-meal-review',
        items: selection,
        isCurrent: () => true,
      );
      expect(
        (await database.select(database.mealItems).getSingle()).quantity,
        50,
      );
    },
  );
}

class _HeldImagePreparation implements MealVisionImagePreprocessor {
  final started = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<MealVisionPreparedImage> prepare({
    required List<int> bytes,
    required String mimeType,
  }) async {
    started.complete();
    await resume.future;
    return MealVisionPreparedImage(
      bytes: Uint8List.fromList(bytes),
      mimeType: mimeType,
      sha256: 'fixture',
      width: 1,
      height: 1,
      reencoded: false,
      orientationCorrected: false,
    );
  }
}
