import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_library_source.dart';

void main() {
  test(
    'quick add keeps the approved seven actions without diary duplicates',
    () {
      final shell = [
        'lib/app/router/responsive_app_shell.dart',
        'lib/app/router/bil_quick_add_presenter.dart',
      ].map((path) => File(path).readAsStringSync()).join('\n');
      final sheet = File(
        'lib/app/router/bil_quick_add_sheet.dart',
      ).readAsStringSync();
      final diary = readDartLibrarySource(
        'lib/features/daily_log/daily_log_page.dart',
      );

      expect(
        shell,
        contains('final action = await showBilModalBottomSheet<String>('),
      );
      expect(
        shell,
        contains('if (!context.mounted || action == null) return;'),
      );
      expect(shell, contains('switch (action)'));

      for (final action in const ['barcode', 'voice']) {
        expect(shell, contains('foodLog=1&action=$action'));
      }
      expect(
        shell,
        contains(
          "final cancelledTaskReturn = Uri.encodeComponent('/dashboard')",
        ),
      );
      expect(RegExp(r'from=\$cancelledTaskReturn').allMatches(shell).length, 2);
      final foodLog = readDartLibrarySource(
        'lib/features/daily_log/food_log_page.dart',
      );
      expect(foodLog, contains("'barcode' => await _scanBarcode()"));
      expect(foodLog, contains("'voice' => await _captureMealPhrase()"));
      expect(
        foodLog,
        contains('await MealVoiceInputService(SpeechToText()).capture('),
      );
      expect(
        foodLog,
        contains('review(MealVoiceCandidate result) => showVoiceMealReview('),
      );
      expect(foodLog, contains('if (mounted && !completed) _close(context);'));
      // Photo Quick Add opens the meal-vision camera directly. It must never
      // route through the AI Coach conversation.
      expect(
        shell,
        contains(
          'await openBilQuickAddMealPhoto(context, encodedReturnPath: origin)',
        ),
      );
      expect(shell, isNot(contains('vision=capture&from=\$origin')));
      expect(diary, contains("case 'photo':"));

      // Log food is pushed after dismissing Quick Add so the shell does not
      // briefly rebuild with a blank child while the standalone page mounts.
      expect(
        shell,
        contains(
          "context.push('/daily-log?foodLog=1&from=\$origin', extra: day)",
        ),
      );
      // Quick Add's Log food action is a standalone surface. It exposes the
      // meal selector there while leaving the legacy Daily Log pages intact.
      expect(shell, isNot(contains("focus=meal&meal=dinner")));
      final router = readDartLibrarySource('lib/app/router/app_router.dart');
      expect(
        router,
        contains(
          "final foodLogMode = state.uri.queryParameters['foodLog'] == '1';",
        ),
      );
      expect(
        router,
        matches(
          RegExp(
            r'if \(foodLogMode\) \{\s*'
            r'final photo = state\.extra is DiaryMealPhotoRoute\s*'
            r'\? state\.extra! as DiaryMealPhotoRoute\s*: null;\s*'
            r'return DiaryRouteDay\.wrap\(\s*state\.extra,\s*FoodLogPage\(',
          ),
        ),
      );
      expect(
        router,
        matches(
          RegExp(
            r'initialImage:\s*state\.extra is XFile\s*'
            r'\? state\.extra! as XFile\s*: null,\s*'
            r'initialCapturedPhoto:\s*photo,',
          ),
        ),
      );
      final nutritionAnalytics = File(
        'lib/features/analytics/nutrition_analytics_page.dart',
      ).readAsStringSync();
      expect(
        nutritionAnalytics,
        contains('FoodLogPage(preferNavigatorPop: true)'),
      );
      expect(nutritionAnalytics, contains('Navigator.of(context).push<void>('));
      expect(nutritionAnalytics, contains('DiaryRouteDay.inheritForOverlay('));
      expect(
        router,
        contains('initialAction: state.uri.queryParameters[\'action\']'),
      );
      expect(
        router,
        contains("state.uri.queryParameters['source'] == 'camera'"),
      );
      expect(
        File('lib/features/daily_log/daily_log_page.dart').readAsStringSync(),
        contains("String mealType = 'breakfast';"),
      );
      expect(shell, contains('/daily-log/body-context?from='));
      expect(diary, contains("case 'notes':"));
      expect(shell, contains("context.push('/wellness/workouts')"));
      expect(
        shell,
        contains("if (currentPath != '/nutrition') context.push('/nutrition')"),
      );

      for (final entry in const [
        ('onFood', 'food'),
        ('onBarcode', 'barcode'),
        ('onVoice', 'voice'),
        ('onPhoto', 'photo'),
        ('onExercise', 'exercise'),
        ('onNotes', 'notes'),
        ('onSearch', 'search'),
      ]) {
        final (callback, action) = entry;
        expect(sheet, contains('required this.$callback'));
        expect(shell, contains('$callback: ()'));
        expect(shell, contains("Navigator.of(sheetContext).pop('$action')"));
        expect(shell, contains("case '$action':"));
      }

      // Water, weight and check-in stay on their diary surfaces. Repeating them
      // in this global sheet recreates the reported clutter.
      for (final duplicate in const [
        'onWater',
        'onWeight',
        'onCheckIn',
        'onQuickMacros',
      ]) {
        expect(sheet, isNot(contains(duplicate)));
      }
      expect(shell, isNot(contains("context.go('/daily-log/water?from=")));
      expect(shell, isNot(contains("context.push('/daily-check-in')")));
      expect(sheet, isNot(contains('Ã')));
    },
  );
}
