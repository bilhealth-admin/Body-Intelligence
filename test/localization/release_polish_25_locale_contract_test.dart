import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_release_actions.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_food_actions.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_daily_log_actions.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_fitness_watch.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_connected_health.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_release_polish.dart';
import 'package:body_intelligence_log/features/connected_health/partner_capabilities_copy.dart';
import 'package:body_intelligence_log/features/connected_health/partner_setup_copy.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/barcode_runtime_copy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dart_library_source.dart';

void main() {
  test('release-polish catalog resolves every source in all 25 locales', () {
    expect(ReleasePolishRuntimeCopy.supported, hasLength(25));
    expect(ReleasePolishRuntimeCopy.balanced, isTrue);
    expect(ReleasePolishRuntimeCopy.supported, RuntimeCopy.supported);

    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      expect(ReleasePolishRuntimeCopy.supported, contains(tag));
      for (final source in ReleasePolishRuntimeCopy.sources) {
        final value = ReleasePolishRuntimeCopy.resolve(source, tag);
        expect(value, isNotNull, reason: '$tag :: $source');
        expect(value!.trim(), isNotEmpty, reason: '$tag :: $source');
        expect(
          RuntimeCopy.resolve(source, tag),
          value,
          reason: '$tag :: $source',
        );
      }
      for (final source in const <String>[
        ReleasePolishRuntimeCopy.seePremiumPlans,
        ReleasePolishRuntimeCopy.sendMessage,
        ReleasePolishRuntimeCopy.accountChanged,
        ReleasePolishRuntimeCopy.reportMember,
        ReleasePolishRuntimeCopy.reportSentToModeration,
        ReleasePolishRuntimeCopy.presenterSuitability,
        ReleasePolishRuntimeCopy.lockedWorkoutSemantics,
      ]) {
        if (tag != 'en') {
          expect(
            ReleasePolishRuntimeCopy.resolve(source, tag),
            isNot(source),
            reason: 'English fallback leaked for $tag :: $source',
          );
        }
      }

      for (final source in const <String>[
        ReleasePolishRuntimeCopy.routineCount,
        ReleasePolishRuntimeCopy.workoutMinutes,
        ReleasePolishRuntimeCopy.workoutRepetitions,
        ReleasePolishRuntimeCopy.workoutSeconds,
        ReleasePolishRuntimeCopy.workoutRestSeconds,
      ]) {
        final rendered = ReleasePolishRuntimeCopy.format(
          source,
          locale,
          count: 7,
        );
        expect(rendered, contains('7'), reason: '$tag :: $source');
        expect(rendered, isNot(contains('{count}')), reason: '$tag :: $source');
      }
      final locked = ReleasePolishRuntimeCopy.format(
        ReleasePolishRuntimeCopy.lockedWorkoutSemantics,
        locale,
        level: 'PRO',
      );
      expect(locked, contains('PRO'), reason: tag);
      expect(locked, isNot(contains('{level}')), reason: tag);
    }
  });

  test('release-action catalog resolves every source in 25 locales', () {
    expect(ReleaseActionRuntimeCopy.supported, hasLength(25));
    expect(ReleaseActionRuntimeCopy.sources, hasLength(22));
    expect(ReleaseActionRuntimeCopy.balanced, isTrue);
    expect(ReleaseActionRuntimeCopy.supported, RuntimeCopy.supported);

    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      for (final source in ReleaseActionRuntimeCopy.sources) {
        final value = ReleaseActionRuntimeCopy.resolve(source, tag);
        expect(value, isNotNull, reason: '$tag :: $source');
        expect(value!.trim(), isNotEmpty, reason: '$tag :: $source');
        expect(RuntimeCopy.resolve(source, tag), value);
        if (tag != 'en') {
          expect(
            value,
            isNot(source),
            reason: 'English fallback: $tag :: $source',
          );
        }
      }
    }
  });

  test('food capture and catalog copy resolves in all 25 locales', () {
    expect(FoodActionRuntimeCopy.supported, hasLength(25));
    expect(FoodActionRuntimeCopy.sources, hasLength(21));
    expect(FoodActionRuntimeCopy.balanced, isTrue);
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      for (final source in FoodActionRuntimeCopy.sources) {
        final value = FoodActionRuntimeCopy.resolve(source, tag);
        expect(value, isNotNull, reason: '$tag :: $source');
        expect(RuntimeCopy.resolve(source, tag), value);
        if (tag != 'en') {
          expect(
            value,
            isNot(source),
            reason: 'English fallback: $tag :: $source',
          );
        }
      }
    }
  });

  test('active food camera and barcode recovery resolve in 25 locales', () {
    expect(FoodCameraPermissionRuntimeCopy.sources, hasLength(6));
    expect(FoodCameraPermissionRuntimeCopy.balanced, isTrue);
    final english = BarcodeRuntimeCopy.of('en');
    List<String> barcodeFields(BarcodeRuntimeCopy copy) => [
      copy.invalidTitle,
      copy.invalidBody,
      copy.notFoundTitle,
      copy.notFoundBody,
      copy.unavailableTitle,
      copy.unavailableBody,
    ];
    expect(
      english.unavailableBody,
      contains('BIL will not invent nutrition values.'),
    );
    expect(
      english.notFoundBody,
      'No trusted food record matched this barcode.',
    );
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      final barcode = barcodeFields(BarcodeRuntimeCopy.of(tag));
      for (var index = 0; index < barcode.length; index++) {
        expect(barcode[index].trim(), isNotEmpty, reason: tag);
        if (tag != 'en') {
          expect(
            barcode[index],
            isNot(barcodeFields(english)[index]),
            reason: tag,
          );
        }
      }
      for (final source in FoodCameraPermissionRuntimeCopy.sources) {
        final resolved = FoodCameraPermissionRuntimeCopy.resolve(source, tag);
        expect(resolved, isNotNull, reason: '$tag :: $source');
        expect(resolved!.trim(), isNotEmpty, reason: '$tag :: $source');
        expect(
          RuntimeCopy.resolve(source, tag),
          resolved,
          reason: '$tag :: $source',
        );
        expect(
          resolved,
          tag == 'en' ? source : isNot(source),
          reason: '$tag :: $source',
        );
      }
    }
  });

  test('daily-log date actions resolve all sources in all 25 locales', () {
    expect(DailyLogActionRuntimeCopy.supported, hasLength(25));
    expect(DailyLogActionRuntimeCopy.sources, hasLength(4));
    expect(DailyLogActionRuntimeCopy.balanced, isTrue);
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      for (final source in DailyLogActionRuntimeCopy.sources) {
        final value = DailyLogActionRuntimeCopy.resolve(source, tag);
        expect(value, isNotNull, reason: '$tag :: $source');
        expect(RuntimeCopy.resolve(source, tag), value);
        if (tag != 'en') {
          expect(
            value,
            isNot(source),
            reason: 'English fallback: $tag :: $source',
          );
        }
      }
    }
  });

  test('fitness watch labels resolve all sources in all 25 locales', () {
    expect(FitnessWatchRuntimeCopy.supported, hasLength(25));
    expect(FitnessWatchRuntimeCopy.sources, hasLength(9));
    expect(FitnessWatchRuntimeCopy.balanced, isTrue);
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      for (final source in FitnessWatchRuntimeCopy.sources) {
        final value = FitnessWatchRuntimeCopy.resolve(source, tag);
        expect(value, isNotNull, reason: '$tag :: $source');
        expect(RuntimeCopy.resolve(source, tag), value);
        if (tag != 'en') {
          expect(
            value,
            isNot(source),
            reason: 'English fallback: $tag :: $source',
          );
        }
      }
    }
  });

  test(
    'connected-health templates resolve and replace parameters in 25 locales',
    () {
      expect(ConnectedHealthRuntimeCopy.supported, hasLength(25));
      expect(ConnectedHealthRuntimeCopy.balanced, isTrue);
      for (final locale in AppLocalizations.supportedLocales) {
        final tag = BilLocalePolicy.canonicalTag(locale);
        for (final source in ConnectedHealthRuntimeCopy.sources) {
          final value = ConnectedHealthRuntimeCopy.resolve(source, tag);
          expect(value, isNotNull, reason: '$tag :: $source');
          expect(RuntimeCopy.resolve(source, tag), value);
        }
        for (final source in ConnectedHealthRuntimeCopy.sources) {
          final rendered = ConnectedHealthRuntimeCopy.formatForTag(
            tag,
            source,
            count: '7',
            code: 'CODE',
            time: '10:15',
            percent: '80',
          );
          expect(
            rendered,
            isNot(contains(RegExp(r'\{\w+\}'))),
            reason: '$tag :: $source',
          );
        }
      }
    },
  );

  test('partner capability surface is explicit across all 25 locales', () {
    expect(PartnerCapabilitiesCopy.supported, hasLength(25));
    expect(PartnerCapabilitiesCopy.balanced, isTrue);

    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      final copy = PartnerCapabilitiesCopy.forTag(tag);
      for (final source in PartnerCapabilitiesCopy.sources) {
        final value = copy.text(source);
        expect(value.trim(), isNotEmpty, reason: '$tag :: $source');
        if (tag != 'en') {
          expect(
            value,
            isNot(source),
            reason: 'English fallback: $tag :: $source',
          );
        }
      }
      expect(copy.text('health-connect'), 'Health Connect');
      expect(copy.text('healthkit'), 'Apple Health');
      expect(copy.text('garmin'), 'Garmin');
      expect(copy.text('fitbit'), 'Fitbit');
      expect(copy.text('samsung-health'), 'Samsung Health');
    }
  });

  test('official partner setup copy is explicit across all 25 locales', () {
    expect(PartnerSetupCopy.supported, hasLength(25));
    expect(PartnerSetupCopy.balanced, isTrue);
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      final copy = PartnerSetupCopy.forTag(tag);
      for (final source in PartnerSetupCopy.sources) {
        final value = copy.text(source);
        expect(value.trim(), isNotEmpty, reason: '$tag :: $source');
        if (tag != 'en') {
          expect(
            value,
            isNot(source),
            reason: 'English fallback: $tag :: $source',
          );
        }
      }
    }
  });

  test('user-visible call sites delegate to complete reviewed catalogs', () {
    final premium = File(
      'lib/features/commerce/presentation/premium_logging_intro_page.dart',
    ).readAsStringSync();
    final communityChat = readDartLibrarySource(
      'lib/features/community/presentation/community_people_page.dart',
    );
    final connections = File(
      'lib/features/community/presentation/community_connections_copy.dart',
    ).readAsStringSync();
    final profile = File(
      'lib/features/profile/premium_profile_actions.dart',
    ).readAsStringSync();
    final presenter = File(
      'lib/features/wellness/presentation/bil_workout_routine_presenters.dart',
    ).readAsStringSync();
    final state = File(
      'lib/features/wellness/presentation/bil_workout_routines_states.dart',
    ).readAsStringSync();
    final details = File(
      'lib/features/wellness/presentation/bil_workout_routine_details.dart',
    ).readAsStringSync();
    final partner = File(
      'lib/features/connected_health/partner_capabilities_page.dart',
    ).readAsStringSync();
    final dailySummary = readDartLibrarySource(
      'lib/features/daily_log/presentation/daily_log_summary_widgets.dart',
    );
    final dashboardGrid = File(
      'lib/features/dashboard/widgets/dashboard_grid.dart',
    ).readAsStringSync();
    final dashboardNutrients = File(
      'lib/features/dashboard/widgets/dashboard_nutrient_goal_cards.dart',
    ).readAsStringSync();
    expect(
      dashboardGrid,
      contains("part 'dashboard_nutrient_goal_cards.dart';"),
    );
    expect(
      dashboardGrid,
      contains("part 'dashboard_nutrient_goal_section.dart';"),
    );
    expect(dashboardGrid, contains('_dashboardNutrientGoalSection('));
    final dashboardSection = File(
      'lib/features/dashboard/widgets/dashboard_nutrient_goal_section.dart',
    ).readAsStringSync();
    expect(dashboardSection, contains("part of 'dashboard_grid.dart';"));
    expect(dashboardSection, contains('_DashboardNutrientGoalCards('));
    expect(dashboardNutrients, contains("part of 'dashboard_grid.dart';"));
    final quickMacro = File(
      'lib/features/daily_log/presentation/quick_macro_entry_dialog.dart',
    ).readAsStringSync();
    final barcode = File(
      'lib/features/nutrition/presentation/food_barcode_scanner_page.dart',
    ).readAsStringSync();
    final fitnessDevices = File(
      'lib/features/connected_health/connected_health_components.dart',
    ).readAsStringSync();
    final foodActions = File(
      'lib/features/nutrition/presentation/food_page_actions.dart',
    ).readAsStringSync();
    final dailyNavigation = File(
      'lib/features/daily_log/daily_log_navigation_actions.dart',
    ).readAsStringSync();
    final watch = File(
      'lib/features/connected_health/widgets/live_health_watch.dart',
    ).readAsStringSync();
    final healthCard = readDartLibrarySource(
      'lib/features/connected_health/widgets/connected_health_card.dart',
    );

    expect(premium, contains('ReleasePolishRuntimeCopy.resolve(key, code)'));
    expect(premium, contains('ReleaseActionRuntimeCopy.resolve(key, code)'));
    for (final source in const <String>[
      ReleaseActionRuntimeCopy.noThanks,
      ReleaseActionRuntimeCopy.logFoodInSeconds,
      ReleaseActionRuntimeCopy.fastestBilTools,
      ReleaseActionRuntimeCopy.scanBarcode,
      ReleaseActionRuntimeCopy.identifyPackagedProducts,
      ReleaseActionRuntimeCopy.logWithVoice,
      ReleaseActionRuntimeCopy.describeMeal,
      ReleaseActionRuntimeCopy.analyzeMealPhoto,
      ReleaseActionRuntimeCopy.photoStartingPoint,
    ]) {
      expect(premium, contains(source));
    }
    expect(quickMacro, contains(ReleaseActionRuntimeCopy.nonNegativeNumber));
    expect(quickMacro, contains(ReleaseActionRuntimeCopy.saveEntryFailed));
    expect(barcode, contains(ReleaseActionRuntimeCopy.lookUp));
    expect(
      fitnessDevices,
      contains(ConnectedHealthRuntimeCopy.supportedFitnessDevices),
    );
    final picker = File(
      'lib/features/nutrition/presentation/nutrition_food_picker.dart',
    ).readAsStringSync();
    final catalogTile = File(
      'lib/features/nutrition/presentation/food_catalog_tile.dart',
    ).readAsStringSync();
    final scanner = readDartLibrarySource(
      'lib/features/nutrition/presentation/food_barcode_scanner_page.dart',
    );
    final barcodeReview = readDartLibrarySource(
      'lib/features/nutrition/presentation/barcode_food_review_dialog.dart',
    );
    final coachFoodCard = File(
      'lib/features/intelligence_center/presentation/workspace/coach_food_card_copy.dart',
    ).readAsStringSync();
    final coachMessage = File(
      'lib/features/intelligence_center/presentation/coach_message_plain_copy.dart',
    ).readAsStringSync();
    final coachReferenceFlow = File(
      'lib/features/intelligence_center/presentation/intelligence_reference_workspace_flow.dart',
    ).readAsStringSync();
    final nutritionEntry = File(
      'lib/features/nutrition/presentation/nutrition_entry_fields.dart',
    ).readAsStringSync();
    final foodCopyOwners = <String, String>{
      FoodActionRuntimeCopy.verifiedCatalogUnavailable: foodActions,
      FoodActionRuntimeCopy.noVerifiedBarcodeMatch: foodActions,
      FoodActionRuntimeCopy.analyzeFoodPhotoEstimate: foodActions,
      FoodActionRuntimeCopy.cameraUnavailableManualBarcode: scanner,
      FoodActionRuntimeCopy.couldNotOpenFood: picker,
      FoodActionRuntimeCopy.foodDetailsUnavailable: catalogTile,
      FoodActionRuntimeCopy.foodSearchUnavailable: picker,
      FoodActionRuntimeCopy.enterLabelValues: barcodeReview,
      FoodActionRuntimeCopy.labelServing: barcodeReview,
      FoodActionRuntimeCopy.nutritionBasis: barcodeReview,
      FoodActionRuntimeCopy.packageVolume: barcodeReview,
      FoodActionRuntimeCopy.correctionInSubmissions: catalogTile,
      FoodActionRuntimeCopy.cup: coachFoodCard,
      FoodActionRuntimeCopy.cups: coachFoodCard,
      FoodActionRuntimeCopy.confirmedPackageLabel: coachMessage,
      FoodActionRuntimeCopy.couldNotOpenDiaryDay: coachReferenceFlow,
      FoodActionRuntimeCopy.unavailableValue: nutritionEntry,
      FoodActionRuntimeCopy.readNutritionLabel: foodActions,
      FoodActionRuntimeCopy.savedDayNetCarbsWithLabelEvidence: coachMessage,
    };
    // The earlier two permission messages stay in the localization bank.
    // The current user-selected camera action is checked against its real owner below.
    expect({
      ...foodCopyOwners.keys,
      FoodActionRuntimeCopy.enableCamera,
      FoodActionRuntimeCopy.selectedScanOnly,
    }, unorderedEquals(FoodActionRuntimeCopy.sources));
    for (final entry in foodCopyOwners.entries) {
      expect(entry.value, contains("'${entry.key}'"), reason: entry.key);
    }
    final foodCamera = File(
      'lib/features/daily_log/presentation/food_camera_permission.dart',
    ).readAsStringSync();
    for (final message in FoodCameraPermissionRuntimeCopy.sources) {
      expect(foodCamera, contains("'$message'"), reason: message);
    }
    final cameraPermission = foodActions.indexOf(
      'await requestFoodCameraPermission(',
    );
    final cameraAllowed = foodActions.indexOf(
      'permission != FoodCameraPermissionResult.camera',
    );
    final openScanner = foodActions.indexOf('const FoodBarcodeScannerPage()');
    expect(cameraPermission, greaterThanOrEqualTo(0));
    expect(cameraAllowed, greaterThan(cameraPermission));
    expect(openScanner, greaterThan(cameraAllowed));
    expect(
      foodActions,
      contains(
        RegExp(
          r'case _FoodAddMethod.scanBarcode:\s+await _cameraBarcodeLookup\(\);',
        ),
      ),
    );
    expect(
      foodActions,
      contains(
        RegExp(
          r'case _FoodAddMethod.manualBarcode:\s+await _barcodeLookup\(\);',
        ),
      ),
    );
    expect(foodCamera, contains('await policy.openSettings();'));
    expect(
      foodCamera,
      contains('return FoodCameraPermissionResult.cancelled;'),
    );
    expect(
      barcodeReview,
      contains('BarcodeRuntimeCopy.of(locale.toLanguageTag())'),
    );
    expect(barcodeReview, contains('copy.notFoundBody'));
    expect(barcodeReview, contains('copy.unavailableBody'));
    final recipeCard = readDartLibrarySource(
      'lib/features/wellness/presentation/recipe_library_card.dart',
    );
    expect(recipeCard, contains(ReleaseActionRuntimeCopy.shareOfMacroEnergy));
    expect(recipeCard, contains(ReleaseActionRuntimeCopy.percentOfMacroEnergy));
    final weightVoice = readDartLibrarySource(
      'lib/features/weight/services/weight_voice_input_service.dart',
    );
    final privacySettings = readDartLibrarySource(
      'lib/features/settings/sharing_privacy_settings_page.dart',
    );
    expect(
      weightVoice,
      contains(ReleaseActionRuntimeCopy.permissionRestrictedBySystem),
    );
    expect(
      privacySettings,
      contains(ReleaseActionRuntimeCopy.progressHistoryTransfer),
    );
    final weekStrip = File(
      'lib/features/daily_log/presentation/daily_log_today_sections.dart',
    ).readAsStringSync();
    for (final source in DailyLogActionRuntimeCopy.sources) {
      expect(
        source == DailyLogActionRuntimeCopy.foodLogged
            ? weekStrip
            : dailyNavigation,
        contains(source),
      );
    }
    for (final source in FitnessWatchRuntimeCopy.sources.where(
      (source) =>
          source != FitnessWatchRuntimeCopy.manageSources &&
          source != FitnessWatchRuntimeCopy.linkSource,
    )) {
      expect('$watch\n$healthCard', contains(source));
    }
    expect(communityChat, contains('RuntimeCopy.resolve(en, localeTag)'));
    expect(communityChat, contains("'Send message'"));
    expect(connections, contains("t('Report member')"));
    expect(connections, contains("t('Report sent to moderation.')"));
    expect(profile, contains(ReleasePolishRuntimeCopy.accountChanged));
    expect(
      presenter,
      contains('ReleasePolishRuntimeCopy.presenterSuitability'),
    );
    for (final formatter in const [
      'workoutMinutes',
      'workoutRepetitions',
      'workoutSeconds',
      'workoutRestSeconds',
    ]) {
      expect(state, contains('ReleasePolishRuntimeCopy.$formatter'));
    }
    expect(
      details,
      contains('ReleasePolishRuntimeCopy.lockedWorkoutSemantics'),
    );
    expect(partner, contains('PartnerCapabilitiesCopy.of(context).text(key)'));
    expect(partner, isNot(contains('const _copy =')));
    // The approved meal header now shows macros, not its former mineral row.
    for (final key in const ['proteinShort', 'carbs', 'fat']) {
      expect(dailySummary, contains("_summaryText(context, '$key')"));
    }
    expect(dailySummary, contains('RuntimeCopy.resolve(english,'));
    for (final nutrient in const ['Sodium', 'Potassium']) {
      expect(
        dashboardNutrients,
        contains(
          RegExp("context\\.strings\\.text\\(\\s*'$nutrient'\\s*,?\\s*\\)"),
        ),
      );
    }
    for (final nutrient in const ['Sodium', 'Potassium', 'Magnesium']) {
      expect(dailySummary, isNot(contains("'$nutrient'")));
      for (final locale in AppLocalizations.supportedLocales) {
        final tag = BilLocalePolicy.canonicalTag(locale);
        expect(
          RuntimeCopy.resolve(nutrient, tag),
          isNotNull,
          reason: '$tag :: $nutrient',
        );
      }
    }
  });
}
