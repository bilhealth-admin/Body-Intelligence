import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Quick Add photo selects source on current tab, then mounts Food Log',
    () {
      final shell = File(
        'lib/app/router/responsive_app_shell.dart',
      ).readAsStringSync();
      final presenter = File(
        'lib/app/router/bil_quick_add_presenter.dart',
      ).readAsStringSync();
      final photo = File(
        'lib/app/router/bil_quick_add_photo_flow.dart',
      ).readAsStringSync();
      final foodPage = File(
        'lib/features/daily_log/food_log_page.dart',
      ).readAsStringSync();
      final foodActions = File(
        'lib/features/daily_log/food_log_photo_actions.dart',
      ).readAsStringSync();
      final mealCapture = File(
        'lib/features/nutrition/presentation/meal_photo_capture.dart',
      ).readAsStringSync();
      expect(foodPage, contains("part 'food_log_photo_actions.dart';"));
      expect(foodActions, contains("part of 'food_log_page.dart';"));

      expect(shell, contains('await showBilQuickAdd('));
      expect(presenter, contains('await openBilQuickAddMealPhoto('));
      expect(
        presenter,
        isNot(contains("context.push('/quick-add/meal-camera")),
      );
      expect(photo, contains('showBilModalBottomSheet<ImageSource>'));
      expect(
        mealCapture,
        contains('key: const Key(\'quick-add-meal-photo-source-sheet\')'),
      );
      expect(photo, contains('ImageSource.camera'));
      expect(photo, contains('ImageSource.gallery'));
      expect(mealCapture, contains('initialPhoto: initialPhoto'));
      expect(mealCapture, contains('analyzeLabel:'));
      expect(photo, contains('ensureMealVisionConsent(context)'));
      expect(photo, contains('aiBoostVisionAccessProvider.future'));
      expect(photo, contains("context.push("));
      expect(photo, contains('extra: DiaryMealPhotoRoute('));
      expect(photo, contains('image: image'));
      expect(photo, contains('returnByPop: true'));
      final consent = photo.indexOf('await ensureMealVisionConsent(context)');
      final cameraGate = photo.indexOf('await requestFoodCameraPermission(');
      final galleryFallback = photo.indexOf('source = ImageSource.gallery;');
      final day = photo.indexOf('await resolveDiaryCaptureDay(');
      final galleryReview = photo.indexOf('await openMealPhotoDraft(');
      final navigation = photo.indexOf('context.push(');
      expect(consent, greaterThanOrEqualTo(0));
      expect(cameraGate, greaterThan(consent));
      expect(galleryFallback, greaterThan(cameraGate));
      expect(day, greaterThan(galleryFallback));
      expect(galleryReview, greaterThan(day));
      expect(navigation, greaterThan(galleryReview));
      expect(foodPage, contains('bool mealPhotoRequestInFlight = false'));
      expect(foodActions, contains('if (mealPhotoRequestInFlight) return;'));
      const selectedImageGuard =
          'if (image == null || !mounted || !currentPhoto()) {';
      expect(
        foodActions,
        contains(RegExp('${RegExp.escape(selectedImageGuard)}\\s*return;')),
      );
      expect(
        foodActions,
        contains('_updateState(() => mealImageBusy = true);'),
      );
      expect(
        foodActions,
        contains('final analysis = await service.analyzeForOwner('),
      );
      expect(foodActions, contains('isCurrent: currentPhoto'));
      expect(foodActions, contains('await openMealPhotoDraft('));
      expect(foodActions, contains('occurredAt: occurredAt'));
      expect(foodPage, contains("Key('food-log-meal-analysis-progress')"));

      final selection = foodActions.indexOf(selectedImageGuard);
      final progress = foodActions.indexOf(
        '_updateState(() => mealImageBusy = true);',
      );
      final analysis = foodActions.indexOf(
        'final analysis = await service.analyzeForOwner(',
      );
      expect(selection, greaterThanOrEqualTo(0));
      expect(progress, greaterThan(selection));
      expect(analysis, greaterThan(progress));
      final analysisStatement = foodActions.substring(
        analysis,
        foodActions.indexOf(';', analysis) + 1,
      );
      expect(analysisStatement, contains('await service.analyzeForOwner('));
      expect(analysisStatement, contains('isCurrent: currentPhoto'));
    },
  );
}
