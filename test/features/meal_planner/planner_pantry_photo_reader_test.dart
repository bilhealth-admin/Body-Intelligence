import 'dart:async';

import 'package:body_intelligence_log/app/services/recoverable_image_picker.dart';
import 'package:body_intelligence_log/features/meal_planner/services/planner_pantry_photo_reader.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

const known = '4006381333931';
const ambiguous = '012345678905';
const unknown = '9780201379624';

UnifiedFood _food(String name, String barcode, {String? arabicName}) =>
    UnifiedFood(
      id: name,
      name: name,
      barcode: barcode,
      arabicName: arabicName,
      serving: const FoodServing(amount: 100, unit: 'g', grams: 100),
      nutrients: const {},
      source: FoodDataSource.custom,
      sourceLabel: 'local',
      verified: false,
      isCustom: true,
    );

XFile _photo() => XFile.fromData(Uint8List.fromList([0, 1, 2, 3]));

void main() {
  test(
    'only a unique exact local barcode yields a name, with image deduplication',
    () async {
      var scans = 0;
      var queries = 0;
      final reader = PlannerPantryPhotoReader(
        pick: (_) async => _photo(),
        readBarcodes: (_) async {
          scans++;
          return [known, known, ambiguous, unknown, '4006381333932'];
        },
        loadLocalFoods: () async {
          queries++;
          return [
            _food('Onion', known, arabicName: 'بصل'),
            _food('Salt', ambiguous),
            _food('Sugar', ambiguous),
          ];
        },
      );
      final review = (await reader.select(
        ImageSource.gallery,
        seenDigests: const {},
        arabic: true,
        isCurrent: () => true,
      ))!;
      expect(review.status, PantryPhotoStatus.ready);
      expect(review.candidateNames, ['بصل']);
      expect(review.previewBytes, [0, 1, 2, 3]);
      final repeated = await reader.select(
        ImageSource.camera,
        seenDigests: {review.digest!},
        arabic: true,
        isCurrent: () => true,
      );
      expect(repeated?.status, PantryPhotoStatus.duplicate);
      expect(repeated?.candidateNames, isEmpty);
      expect(repeated?.previewBytes, isNull);
      expect((scans, queries), (1, 1));
      expect(
        BilImagePickerResumePolicy.locationFor(
          BilImagePickerPurpose.pantryPhoto,
          hasMealPhotoEntitlement: true,
        ),
        isNull,
      );
    },
  );

  test(
    'picker error and scanner failure retain distinct manual fallbacks',
    () async {
      final permissionDenied = PlannerPantryPhotoReader(
        pick: (_) async => throw PlatformException(code: 'photo_access_denied'),
        readBarcodes: (_) async => throw StateError('Should not scan'),
        loadLocalFoods: () async => throw StateError('Should not query'),
      );
      final denied = await permissionDenied.select(
        ImageSource.gallery,
        seenDigests: const {},
        arabic: false,
        isCurrent: () => true,
      );
      expect(denied?.status, PantryPhotoStatus.unreadable);
      expect(denied?.previewBytes, isNull);

      final unavailable = PlannerPantryPhotoReader(
        pick: (_) async => _photo(),
        readBarcodes: (_) async =>
            throw StateError('Synthetic scanner unavailable'),
        loadLocalFoods: () async => throw StateError('Should not query'),
      );
      final review = await unavailable.select(
        ImageSource.camera,
        seenDigests: const {},
        arabic: false,
        isCurrent: () => true,
      );
      expect(review?.status, PantryPhotoStatus.scannerUnavailable);
      expect(review?.previewBytes, [0, 1, 2, 3]);
      expect(review?.candidateNames, isEmpty);
    },
  );

  test(
    'retired visit discards completed scanner output and never reads local foods',
    () async {
      var current = true;
      var queries = 0;
      final began = Completer<void>();
      final completed = Completer<List<String>>();
      final reader = PlannerPantryPhotoReader(
        pick: (_) async => _photo(),
        readBarcodes: (_) {
          began.complete();
          return completed.future;
        },
        loadLocalFoods: () async {
          queries++;
          return [_food('Onion', known)];
        },
      );
      final result = reader.select(
        ImageSource.gallery,
        seenDigests: const {},
        arabic: false,
        isCurrent: () => current,
      );
      await began.future;
      current = false;
      completed.complete([known]);
      expect(await result, isNull);
      expect(queries, 0);
    },
  );
}
