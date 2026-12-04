import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String source(String path) => File(path).readAsStringSync();

String between(String value, String start, String end) {
  final startIndex = value.indexOf(start);
  final endIndex = value.indexOf(end, startIndex + start.length);
  expect(startIndex, greaterThanOrEqualTo(0), reason: 'Missing $start');
  expect(
    endIndex,
    greaterThan(startIndex),
    reason: 'Missing $end after $start',
  );
  return value.substring(startIndex, endIndex);
}

void main() {
  group('IMG_6450-6459 reference acceptance', () {
    test(
      'Today keeps calories first and one compact carbs-fat-protein deck',
      () {
        final phone = source(
          'lib/features/dashboard/widgets/dashboard_reference_phone.dart',
        );
        final calories = phone.indexOf('_ReferenceCaloriesCard(');
        final macros = phone.indexOf('_ReferenceMacrosCard(');

        expect(calories, greaterThanOrEqualTo(0));
        expect(macros, greaterThan(calories));
        final macroDeck = between(
          phone.substring(macros),
          '_ReferenceMacrosCard(',
          'overviewCards.add(',
        );
        expect(macroDeck.indexOf("label: tr('Carbs'"), greaterThanOrEqualTo(0));
        expect(
          macroDeck.indexOf("label: tr('Fat'"),
          greaterThan(macroDeck.indexOf("label: tr('Carbs'")),
        );
        expect(
          macroDeck.indexOf("label: tr('Protein'"),
          greaterThan(macroDeck.indexOf("label: tr('Fat'")),
        );
        expect(phone, contains('_OverviewCardsCarousel('));
        expect(phone, contains('cards: overviewCards'));
      },
    );

    test('Diary summary and food rows stay intentionally compact', () {
      final page = source('lib/features/daily_log/daily_log_page_layout.dart');
      final meals = [
        'lib/features/daily_log/presentation/daily_log_meals_list.dart',
        'lib/features/daily_log/presentation/daily_log_meal_detail_items.dart',
      ].map(source).join('\n');
      final row = between(
        meals,
        'class _DiaryFoodRow',
        'String _diaryFoodName(',
      );

      expect(page, contains("Key('daily-log-today-summary')"));
      expect(page, contains("'daily-log-action-copy'"));
      expect(page, contains("'daily-log-action-edit'"));
      expect(row, contains('_diaryServingText('));
      expect(row, contains('item.servingUnitSnapshot'));
      expect(row, contains('count == null ? mass'));
      expect(row, contains('MediaQuery.textScalerOf(context).scale(16) >= 24'));
      expect(row, contains('maxLines: largeText ? null : 1'));
      expect(row, contains('TextOverflow.ellipsis'));
      expect(row, contains('if (showFoodInsights)'));
      expect(row, contains('MealFoodEvidence.read(item, ownerKey: ownerKey)'));
      expect(row, contains('.value(TrackedNutrient.calories)'));
      expect(row, contains("'—'"));
      expect(row, isNot(contains('food.source')));
      expect(row, isNot(contains('Nutrition Facts')));
      expect(row, contains('MealItemEvidencePresenter.documentedCountLabel('));
      expect(row, isNot(contains('MealItemEvidencePresenter(')));
    });

    test(
      'Food Search stays focused while global Quick Add owns capture tools',
      () {
        final search = source(
          'lib/features/daily_log/daily_log_meal_search.dart',
        );
        final diary = [
          'lib/features/daily_log/daily_log_page.dart',
          'lib/features/daily_log/daily_log_navigation_actions.dart',
        ].map(source).join('\n');
        final shell = source('lib/app/router/responsive_app_shell.dart');
        final quickAdd = source('lib/app/router/bil_quick_add_presenter.dart');
        final tile = between(
          search,
          'Widget _mealSearchFoodTile',
          'String _displayFoodName',
        );

        for (final removedTab in const [
          'all',
          'myMeals',
          'myRecipes',
          'myFoods',
        ]) {
          expect(
            search,
            isNot(contains("_mealCopy('$removedTab')")),
            reason: 'removed tab $removedTab',
          );
        }
        for (final tool in const [
          'barcodeScan',
          'voiceLog',
          'mealScan',
          'quickAdd',
        ]) {
          expect(
            search,
            isNot(contains("_mealCopy('$tool')")),
            reason: 'Focused meal search must not duplicate global tool $tool',
          );
        }
        expect(
          quickAdd,
          contains(
            "'/daily-log?foodLog=1&action=barcode&from=\$cancelledTaskReturn'",
          ),
        );
        expect(
          quickAdd,
          contains(
            "'/daily-log?foodLog=1&action=voice&from=\$cancelledTaskReturn'",
          ),
        );
        expect(shell, contains('await showBilQuickAdd('));
        expect(shell, contains('originPath: paths[index]'));
        expect(
          quickAdd,
          contains(
            'await openBilQuickAddMealPhoto(context, encodedReturnPath: origin)',
          ),
        );
        expect(shell, isNot(contains('vision=capture&from=\$origin')));
        expect(quickAdd, isNot(contains('vision=capture&from=\$origin')));
        expect(diary, contains("case 'barcode':"));
        expect(diary, contains('await _scanBarcode();'));
        expect(
          between(diary, "case 'voice':", "case 'photo':"),
          contains('await _captureMealPhrase();'),
        );
        final capture = source(
          'lib/features/daily_log/daily_log_capture_actions.dart',
        );
        expect(
          between(
            capture,
            'Future<void> _captureMealPhrase',
            'Future<void> _analyzeMealImage',
          ),
          contains('MealVoiceInputService(SpeechToText()).capture('),
        );
        expect(diary, contains("case 'photo':"));
        expect(
          diary,
          contains(
            'await _analyzeMealImage(directCamera: widget.directPhotoCapture);',
          ),
        );
        expect(tile, contains('NutrientEvidenceMask.contains('));
        expect(tile, contains('food.knownValue(FoodNutrient.calories)'));
        expect(tile, contains('calories.round()'));
        expect(tile, contains('servingSize'));
        expect(tile, isNot(contains('food.protein')));
        expect(tile, isNot(contains('food.carbs')));
        expect(tile, isNot(contains('food.fats')));
        // Source provenance is input to the required translation badge,
        // never an extra visible nutrition field in the compact result.
        expect(tile, contains('GoogleFoodNameText('));
        expect(tile, contains('source: food.sourceLabel'));
        expect(tile, contains("Key('daily-search-verified-food-badge')"));
        expect(tile, isNot(contains('Text(food.source')));
        expect(tile, isNot(contains('verifiedSource')));
      },
    );

    test('Add Food owns controls, calorie macros, then Nutrition Facts', () {
      final entry = [
        'lib/features/daily_log/daily_log_meal_entry.dart',
        'lib/features/daily_log/daily_log_nutrition_fact_controls.dart',
      ].map(source).join('\n');
      final details = between(
        entry,
        'Widget _selectedFoodNutritionPreview',
        'class _NutritionFactRow',
      );

      final serving = details.indexOf("_mealCopy('servingSize')");
      final unit = details.indexOf("Key('daily-log-serving-unit-field')");
      expect(details, contains("const ['g', 'oz', 'kg', 'lb']"));
      expect(details, contains('documentedCountServingLabel('));
      final ring = details.indexOf('DailyLogCalorieMacroRing(');
      final facts = details.indexOf('_NutritionFactsToggle(');
      expect(serving, greaterThanOrEqualTo(0));
      expect(unit, greaterThan(serving));
      expect(ring, greaterThan(unit));
      expect(facts, greaterThan(ring));
      final toggle = entry.substring(
        entry.indexOf('class _NutritionFactsToggle'),
      );
      expect(toggle, contains("Key('daily-log-nutrition-facts')"));
      expect(toggle, contains('key: toggleKey'));
    });

    test('Water is a focused route instead of a full inline diary editor', () {
      final router =
          (source('lib/app/router/app_router.dart') +
          source('lib/app/router/app_community_routes.dart'));
      final shell = source('lib/app/router/responsive_app_shell.dart');
      final diary = [
        'lib/features/daily_log/daily_log_page.dart',
        'lib/features/daily_log/daily_log_page_layout.dart',
        'lib/features/daily_log/daily_log_navigation_actions.dart',
      ].map(source).join('\n');
      final water = source('lib/features/daily_log/daily_water_page.dart');

      expect(router, contains("path: '/daily-log/water'"));
      expect(
        shell,
        isNot(contains("context.go('/daily-log/water?from=\$origin')")),
      );
      expect(
        diary,
        matches(
          RegExp(
            r"context\.go\(\s*'/daily-log/water\?from=\$origin',"
            r"\s*extra: DiaryRouteDay\.fromSelection\(context, ref\),",
          ),
        ),
      );
      expect(diary, contains('DailyWaterShortcut('));
      expect(diary, isNot(contains('DailyWaterSection(')));
      expect(water, contains("Key('daily-water-page')"));
      expect(water, contains('DailyWaterSection('));
      expect(water, contains('PopScope('));
    });

    test('Progress navigation exposes reference nutrition tabs and content', () {
      final shell = source('lib/app/router/responsive_app_shell.dart');
      final router =
          (source('lib/app/router/app_router.dart') +
          source('lib/app/router/app_community_routes.dart'));
      final analytics = source(
        'lib/features/analytics/nutrition_analytics_page.dart',
      );

      expect(
        shell,
        contains("'/history'"),
        reason:
            'The Progress destination must open the dedicated Progress surface.',
      );
      expect(router, contains("path: '/analytics/nutrition'"));
      expect(analytics, contains('DefaultTabController('));
      expect(analytics, contains("Tab(text: _t(context, 'Calories'))"));
      expect(analytics, contains("Tab(text: _t(context, 'Nutrients'))"));
      expect(analytics, contains("Tab(text: _t(context, 'Macros'))"));
      expect(analytics, contains('_CaloriesTab('));
      expect(analytics, contains('_NutrientsTab('));
      expect(analytics, contains('_MacrosTab('));
    });
  });

  group('plans and premium route acceptance', () {
    test('Plans keeps a crown and metadata-backed store truth', () {
      final plans = source(
        'lib/features/commerce/presentation/bil_store_plans_render.dart',
      );
      final components = source(
        'lib/features/commerce/presentation/bil_dynamic_store_components.dart',
      );
      final offers = source(
        'lib/features/commerce/presentation/bil_dynamic_store_offers.dart',
      );
      final copy = source(
        'lib/features/commerce/presentation/bil_store_copy.dart',
      );

      expect(plans, contains('BilDynamicStoreOffers('));
      expect(components, contains('PremiumCrownEmblem('));
      expect(copy, contains("'premium': 'Premium'"));
      expect(copy, contains("'premium_ai_coach': 'Premium AI Coach'"));
      expect(copy, isNot(contains("'premium_ai_coach': 'Premium + AI Coach'")));
      expect(copy, contains("'trial_7_days': '7 days free'"));
      expect(copy, contains("'premium_benefit_trial'"));
      expect(offers, contains('offer.trialEligible == true'));
      expect(
        offers,
        contains("const {'P1W', 'P7D'}.contains(offer.trialPeriodIso8601)"),
      );
      expect(
        offers,
        contains("const {'P1M', 'P1Y'}.contains(offer.billingPeriodIso8601)"),
      );
    });

    test('locked route uses Plans film and keeps protected content private', () {
      final root = source(
        'lib/features/commerce/presentation/premium_route_glass_gate.dart',
      );
      expect(root, contains("part 'premium_route_glass_gate_card.dart';"));
      final card = source(
        'lib/features/commerce/presentation/premium_route_glass_gate_card.dart',
      );
      expect(card, contains("part of 'premium_route_glass_gate.dart';"));
      expect(root, contains("part 'premium_route_ai_credit_surface.dart';"));
      final retainedCoach = source(
        'lib/features/commerce/presentation/premium_route_ai_credit_surface.dart',
      );
      expect(
        retainedCoach,
        contains("part of 'premium_route_glass_gate.dart';"),
      );
      final components = source(
        'lib/features/commerce/presentation/premium_route_glass_gate_components.dart',
      );
      final plans = source(
        'lib/features/commerce/presentation/bil_dynamic_store_offers.dart',
      );
      expect(plans, contains('StoreHeroBackdrop('));
      expect(card, contains("ValueKey('premium-feature-blue-glass')"));
      expect(card, contains('for (final benefit in benefits)'));
      expect(card, contains('_PremiumFeatureAction('));
      expect(components, contains("ValueKey('premium-route-upgrade-cta')"));
      expect(retainedCoach, contains('class _RetainedAiCoachSurfaceState'));
      final gateStart = root.indexOf('class _PremiumRouteGateContents');
      expect(gateStart, greaterThanOrEqualTo(0));
      final route = root.substring(gateStart);
      final lockedRoute = between(
        route,
        'if (hasAccess) return child;',
        '_PremiumGateContent _contentFor(',
      );
      expect(lockedRoute, contains('TweenAnimationBuilder<double>('));
      expect(lockedRoute, contains('StoreHeroBackdrop('));
      expect(lockedRoute, contains("ValueKey('premium-feature-plans-film')"));
      expect(
        lockedRoute.indexOf('sheet,'),
        greaterThan(lockedRoute.indexOf('StoreHeroBackdrop(')),
      );
      final lockedFrame = lockedRoute.substring(
        lockedRoute.indexOf('return _PremiumRoutePageFrame('),
      );
      expect(lockedFrame, isNot(contains('child: child')));
      expect(lockedFrame, isNot(contains('BackdropFilter(')));
      expect(retainedCoach, contains('AbsorbPointer('));
      expect(retainedCoach, contains('absorbing: !allowed'));
      expect(retainedCoach, contains('Opacity('));
      expect(retainedCoach, contains('opacity: allowed || readOnly ? 1 : 0'));
      expect(retainedCoach, contains('excluding: !allowed'));
      expect(retainedCoach, contains('blockUserActions: !allowed'));
      expect(retainedCoach, contains('visible: allowed'));
      expect(retainedCoach, contains('if (allowed) _contentMounted = true;'));
      expect(
        retainedCoach,
        contains(
          RegExp(
            r'final readOnly\s*=\s*_contentMounted\s*&&\s*'
            r'\(renewalAmbiguous\s*\|\|\s*credits\.isLoading\s*\|\|\s*credits\.hasError\);',
          ),
        ),
      );
      expect(lockedRoute, isNot(contains('Opacity(')));
      expect(lockedRoute, isNot(contains('ImageFiltered(')));
    });
  });
}
