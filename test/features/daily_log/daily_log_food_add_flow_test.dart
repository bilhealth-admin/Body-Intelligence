import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_presentation_localizer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_lifecycle.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/core/units/measurement_units.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

void main() {
  test('daily log amount conversion preserves non-mass serving semantics', () {
    expect(dailyLogAmountInGrams(amount: 125, unit: 'serving'), 125);
    expect(dailyLogAmountInGrams(amount: 2, unit: 'piece'), 2);
    expect(dailyLogAmountInGrams(amount: 1, unit: 'kg'), 1000);
    expect(
      dailyLogAmountInGrams(amount: 1, unit: 'oz'),
      closeTo(28.349523125, 1e-9),
    );
    expect(
      dailyLogAmountInGrams(amount: 1, unit: 'lbs'),
      closeTo(453.59237, 1e-9),
    );
    expect(dailyLogAmountInGrams(amount: 500, unit: 'milligrams'), 0.5);
    expect(dailyLogAmountInGrams(amount: double.nan, unit: 'g'), isNull);
  });

  for (final fixture in [
    (unit: 'g', serving: 100.0, entry: null, quantity: 100.0),
    (unit: 'cup', serving: 1.0, entry: '١/٢', quantity: 0.5),
    (unit: 'ml', serving: 100.0, entry: '١٢٫٥', quantity: 12.5),
  ]) {
    testWidgets(
      'food review stores the correct ${fixture.unit} amount and reloads it',
      (tester) async {
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        var databaseClosed = false;
        addTearDown(() async {
          // Always retire widget subscriptions before closing the SQLite
          // executor, including when a preceding assertion has failed.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          if (!databaseClosed) await database.close();
        });
        final foods = FoodRepository(database);
        final foodId = await foods.addFood(
          name: 'Plain Greek yogurt',
          arabicName: 'زبادي يوناني سادة',
          category: 'Dairy',
          calories: 59,
          protein: 10.3,
          carbs: 3.6,
          fats: 0.4,
          servingSize: fixture.serving,
          servingUnit: fixture.unit,
          fiber: 2.4,
          sodium: 36,
          isCustom: false,
          verified: true,
          source: 'USDA FoodData Central',
        );
        await foods.recordRecent(foodId);
        if (fixture.unit == 'cup') await foods.setFavorite(foodId, true);
        final food = (await database.select(database.foods).get()).singleWhere(
          (candidate) => candidate.id == foodId,
        );
        final today = DateUtils.dateOnly(DateTime.now());
        final historicalLunch = fixture.entry == null;
        final mealType = historicalLunch ? 'lunch' : 'breakfast';
        final selectedDate = historicalLunch
            ? DateUtils.addDaysToDate(today, -1)
            : DateTime(2026, 8, 14);
        final entitlementNow = DateTime.utc(2026, 8, 14, 12);
        final premium = SubscriptionState(
          plan: CommercePlan.premium,
          entitlements: const {CommerceEntitlement.advancedIntelligence},
          authority: EntitlementAuthority.verifiedServer,
          lifecycle: SubscriptionLifecycle.active,
          startedAt: entitlementNow.subtract(const Duration(days: 1)),
          currentPeriodEndsAt: entitlementNow.add(const Duration(days: 1)),
          isPurchasable: true,
          canRestorePurchases: true,
        );

        final accessibility = ValueNotifier((language: 'en', scale: 1.0));
        final checksLargeText = fixture.unit == 'g';
        const evidenceFrame = Key('today-nutrient-evidence-frame');
        addTearDown(accessibility.dispose);
        addTearDown(tester.view.reset);
        if (checksLargeText) await tester.runAsync(loadVisualEvidenceFont);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              verifiedSubscriptionStateProvider.overrideWithValue(
                AsyncData(premium),
              ),
              verifiedEntitlementClockProvider.overrideWithValue(
                () => entitlementNow,
              ),
              seedCatalogProvider.overrideWith((ref) async {}),
              foodsProvider.overrideWithValue(AsyncData([food])),
              foodRuntimeSearchAuthorityProvider.overrideWithValue(
                FoodRuntimeSearchAuthority(
                  foods,
                  catalogResolver: () async => null,
                ),
              ),
              dailyWaterProvider.overrideWithValue(
                const AsyncData(<WaterEntry>[]),
              ),
              usualMealsProvider(
                mealType,
              ).overrideWith((ref) => Future.value(<UsualMealCandidate>[])),
              selectedLogDateProvider.overrideWith(
                (ref) => historicalLunch ? today : selectedDate,
              ),
              selectedDailyLogProvider.overrideWithValue(const AsyncData(null)),
              diaryMealNamesProvider.overrideWithValue(
                const AsyncData(<String?>[null, null, null, null]),
              ),
              for (final key in const <String>[
                'diary.foodInsights',
                'diary.showAllMeals',
                'diary.showFoodTimestamps',
                'diary.useNetCarbs',
                'diary.alwaysShowWater',
              ])
                dailyLogPreferenceProvider(key).overrideWithValue(
                  AsyncData(
                    const {
                      'diary.foodInsights',
                      'diary.showAllMeals',
                      'diary.alwaysShowWater',
                    }.contains(key),
                  ),
                ),
              nutritionGoalScheduleProvider.overrideWithValue(
                const AsyncData(NutritionGoalSchedule()),
              ),
              userProfileProvider.overrideWithValue(const AsyncData(null)),
              waterRepositoryProvider.overrideWithValue(
                WaterRepository(database),
              ),
              measurementSystemProvider.overrideWithValue(
                const AsyncData(MeasurementSystem.metric),
              ),
            ],
            child: ValueListenableBuilder(
              valueListenable: accessibility,
              builder: (context, settings, _) => MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: Locale(settings.language),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                theme: checksLargeText
                    ? visualEvidenceTheme(
                        BilFlagshipTheme.light(
                          isArabic: settings.language == 'ar',
                        ),
                        fontFamily: settings.language == 'ar'
                            ? 'NotoArabicEvidence'
                            : 'RobotoEvidence',
                      )
                    : null,
                builder: (context, child) => RepaintBoundary(
                  key: evidenceFrame,
                  child: MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(settings.scale)),
                    child: child!,
                  ),
                ),
                home: DailyLogPage(initialMealType: mealType),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        if (historicalLunch) {
          final previousDay = find.byKey(
            ValueKey('daily-log-week-${selectedDate.toIso8601String()}'),
          );
          expect(previousDay.hitTestable(), findsOneWidget);
          await tester.tap(previousDay);
          await tester.pumpAndSettle();
          expect(
            ProviderScope.containerOf(
              tester.element(find.byType(DailyLogPage)),
            ).read(selectedLogDateProvider),
            selectedDate,
          );
        }
        final breakfastLog = find.byKey(
          Key(
            fixture.entry == null
                ? 'daily-meal-log-$mealType'
                : 'daily-meal-quick-add-$mealType',
          ),
        );
        expect(find.byKey(Key('daily-meal-card-$mealType')), findsOneWidget);
        await tester.ensureVisible(breakfastLog);
        await tester.pump();
        double todayOffset() => tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byKey(const ValueKey('daily-log-today-scroll')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position
            .pixels;
        final returnOffset = todayOffset();
        await tester.tap(breakfastLog);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        if (fixture.entry == null &&
            find.byType(SearchBar).evaluate().isNotEmpty) {
          final searchBar = find.byType(SearchBar).last;
          await tester.ensureVisible(searchBar);
          await tester.tap(searchBar);
          await tester.pumpAndSettle();
        }
        expect(find.text('All'), findsNothing);
        expect(find.text('My meals'), findsNothing);
        expect(find.widgetWithText(Tab, 'My recipes'), findsNothing);
        expect(find.text('My foods'), findsNothing);
        expect(
          find.byKey(const Key('daily-search-meal-selector')),
          findsNothing,
        );
        expect(find.byKey(const Key('daily-search-barcode')), findsNothing);
        expect(find.byKey(const Key('daily-search-voice')), findsNothing);
        expect(find.byKey(const Key('daily-search-meal-scan')), findsNothing);
        expect(find.byKey(const Key('daily-search-quick-add')), findsNothing);
        if (find.byType(SearchBar).evaluate().isNotEmpty &&
            find.text('Plain Greek yogurt').evaluate().isEmpty) {
          await tester.tap(find.byType(SearchBar).last);
          await tester.pumpAndSettle();
        }
        await _waitForFoodResult(tester, 'Plain Greek yogurt');
        expect(find.widgetWithText(TextButton, 'My recipes'), findsOneWidget);
        expect(
          find.text(fixture.unit == 'cup' ? 'Favorites' : 'Recent foods'),
          findsOneWidget,
        );
        expect(find.text('Plain Greek yogurt'), findsOneWidget);
        await tester.enterText(find.byType(SearchBar).last, 'Plain Greek');
        final searchResults = find.byKey(
          const Key('daily-meal-search-results'),
        );
        await _waitForFoodResult(
          tester,
          'Plain Greek yogurt',
          inside: searchResults,
        );
        final match = find.descendant(
          of: find.byKey(const Key('daily-meal-search-results')),
          matching: find.text('Plain Greek yogurt'),
        );
        expect(match, findsOneWidget);
        await tester.tap(match);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Nutrition Facts'), findsOneWidget);
        expect(
          find.byKey(const Key('daily-log-nutrition-facts')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily-log-nutrition-facts-expanded')),
          findsNothing,
          reason: 'Detailed nutrients stay collapsed until requested.',
        );
        expect(
          find.byKey(const Key('premium-nutrition-glass')),
          findsNothing,
          reason: 'A currently verified Premium fixture must stay unlocked.',
        );
        await tester.ensureVisible(
          find.byKey(const Key('daily-log-nutrition-facts')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('daily-log-nutrition-facts')));
        await tester.pump();
        expect(
          find.byKey(const Key('daily-log-nutrition-facts-expanded')),
          findsOneWidget,
        );
        expect(find.textContaining('USDA FoodData Central'), findsNothing);
        expect(
          find.byKey(const Key('daily-log-meal-type-field')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily-log-serving-amount-field')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily-log-serving-unit-field')),
          findsOneWidget,
        );
        final unit = tester.widget<DropdownButtonFormField<String>>(
          find.byKey(const Key('daily-log-serving-unit-field')),
        );
        expect(unit.initialValue, fixture.unit);
        if (fixture.unit == 'g') {
          final detail = find.byKey(
            const Key('daily-log-selected-food-details'),
          );
          final macroGroup = find.byKey(
            const Key('daily-log-food-premium-group'),
          );
          Finder displayedAmount(String value) =>
              find.descendant(of: macroGroup, matching: find.text(value));
          expect(displayedAmount('10.3'), findsOneWidget);
          expect(displayedAmount('0.4'), findsOneWidget);

          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1;
          final largeFactsToggle = find.byKey(
            const Key('daily-log-nutrition-facts'),
          );
          final expandedFacts = find.byKey(
            const Key('daily-log-nutrition-facts-expanded'),
          );
          for (final lang in ['en', 'ar']) {
            accessibility.value = (language: lang, scale: 2.0);
            await tester.pumpAndSettle();
            final macroLabels = [
              for (final id in ['carbs', 'fat', 'protein'])
                find.byKey(ValueKey('daily-log-food-macro-label-$id')),
            ];
            await Scrollable.ensureVisible(
              tester.element(macroLabels.first),
              alignment: .2,
            );
            await tester.pumpAndSettle();
            for (final label in macroLabels) {
              final paragraph = tester.renderObject<RenderParagraph>(label);
              expect(paragraph.didExceedMaxLines, isFalse);
              expect(tester.getRect(label).width, greaterThan(100));
            }
            expect(
              tester.getRect(macroLabels.first).bottom,
              lessThan(tester.getRect(macroLabels.last).top),
            );
            expect(
              Directionality.of(tester.element(macroLabels.first)),
              lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            );
            await captureClosureSurface(
              tester,
              find.byKey(evidenceFrame),
              'macro-labels-$lang-200',
            );
            await Scrollable.ensureVisible(
              tester.element(largeFactsToggle),
              alignment: .18,
            );
            await tester.pumpAndSettle();
            final factsTitle = find.descendant(
              of: largeFactsToggle,
              matching: find.text(
                FoodPresentationLocalizer.label('nutritionFacts', lang),
              ),
            );
            final titleParagraph = tester.renderObject<RenderParagraph>(
              factsTitle,
            );
            expect(titleParagraph.didExceedMaxLines, isFalse);
            final firstTitleWord = FoodPresentationLocalizer.label(
              'nutritionFacts',
              lang,
            ).split(' ').first;
            expect(
              titleParagraph
                  .getBoxesForSelection(
                    TextSelection(
                      baseOffset: 0,
                      extentOffset: firstTitleWord.length,
                    ),
                  )
                  .map((box) => box.top)
                  .toSet(),
              hasLength(1),
            );
            expect(expandedFacts, findsOneWidget);
            expect(
              find.byKey(const Key('premium-nutrition-glass')),
              findsNothing,
            );
            expect(largeFactsToggle.hitTestable(), findsOneWidget);
            await tester.tap(largeFactsToggle);
            await tester.pumpAndSettle();
            expect(expandedFacts, findsNothing);
            await tester.tap(largeFactsToggle);
            await tester.pumpAndSettle();
            final sodium = find.descendant(
              of: expandedFacts,
              matching: find.text(
                AppLocalizations(Locale(lang)).text('Sodium'),
              ),
            );
            await Scrollable.ensureVisible(
              tester.element(sodium),
              alignment: .5,
            );
            await tester.pumpAndSettle();
            final viewport = find
                .ancestor(of: sodium, matching: find.byType(Scrollable))
                .first;
            final labelBounds = tester.getRect(sodium);
            expect(
              tester.getRect(viewport).intersect(labelBounds).size,
              labelBounds.size,
            );
            final sodiumParagraph = tester.renderObject<RenderParagraph>(
              sodium,
            );
            expect(sodiumParagraph.didExceedMaxLines, isFalse);
            final sodiumLabel = AppLocalizations(Locale(lang)).text('Sodium');
            expect(
              sodiumParagraph
                  .getBoxesForSelection(
                    TextSelection(
                      baseOffset: 0,
                      extentOffset: sodiumLabel.length,
                    ),
                  )
                  .map((box) => box.top)
                  .toSet(),
              hasLength(1),
            );
            final sodiumAmount = find.byKey(
              ValueKey('daily-log-fact-amount-$sodiumLabel'),
            );
            expect(
              tester.getRect(sodiumAmount).top,
              greaterThanOrEqualTo(labelBounds.bottom),
            );
            expect(
              tester.widget<Directionality>(sodiumAmount).textDirection,
              TextDirection.ltr,
            );
            await captureClosureSurface(
              tester,
              find.byKey(evidenceFrame),
              'nutrition-facts-$lang-200',
            );
          }
          accessibility.value = (language: 'en', scale: 1.0);
          tester.view.reset();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final unitField = find.byKey(
            const Key('daily-log-serving-unit-field'),
          );
          await tester.ensureVisible(unitField);
          await tester.tap(unitField);
          await tester.pumpAndSettle();
          await tester.tap(find.text('oz').last);
          await tester.pumpAndSettle();
          final amountField = find.byKey(
            const Key('daily-log-serving-amount-field'),
          );
          await tester.ensureVisible(amountField);
          // Changing the display unit preserves the original mass.
          expect(displayedAmount('10.3'), findsOneWidget);
          await tester.enterText(amountField, '1');
          await tester.pump();
          expect(displayedAmount('2.9'), findsOneWidget);
          expect(displayedAmount('0.1'), findsOneWidget);
          expect(
            find.descendant(of: detail, matching: find.text('17')),
            findsOneWidget,
          );
          final facts = find.byKey(
            const Key('daily-log-nutrition-facts-expanded'),
          );
          expect(
            find.descendant(of: facts, matching: find.text('10.2')),
            findsOneWidget,
          );
          await tester.enterText(amountField, '0.5');
          await tester.pump();
          expect(displayedAmount('<0.1'), findsOneWidget);
          final factsToggle = find.byKey(
            const Key('daily-log-nutrition-facts'),
          );
          await tester.ensureVisible(factsToggle);
          await tester.tap(factsToggle);
          await tester.pump();
          expect(facts, findsNothing);
        }
        expect(
          find.byKey(const Key('daily-log-label-serving-basis')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('daily-log-focused-food-detail')),
            matching: find.byType(SearchBar),
          ),
          findsNothing,
        );
        expect(find.byKey(const Key('daily-log-water-shortcut')), findsNothing);

        // The platform back gesture must behave like the visible Back button:
        // reopen the same separate search with the exact query and results.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final reopenedSearchBars = tester.widgetList<SearchBar>(
          find.byType(SearchBar),
        );
        expect(reopenedSearchBars, isNotEmpty);
        expect(reopenedSearchBars.last.controller?.text, 'Plain Greek');
        await _waitForFoodResult(tester, 'Plain Greek yogurt');
        expect(find.text('Plain Greek yogurt'), findsOneWidget);
        await tester.tap(find.text('Plain Greek yogurt'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.byKey(const Key('daily-log-focused-food-detail')),
          findsOneWidget,
        );
        final entered = fixture.entry;
        if (entered != null) {
          final amount = find.byKey(
            const Key('daily-log-serving-amount-field'),
          );
          await tester.ensureVisible(amount);
          await tester.enterText(amount, entered);
          await tester.pump();
        }

        final save = find.widgetWithText(FilledButton, 'Save meal');
        expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
        await tester.ensureVisible(save);
        await tester.pump();
        await tester.tap(save);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        final loggedMeals = await database.select(database.meals).get();
        final loggedItems = await database.select(database.mealItems).get();
        await tester.pumpAndSettle();
        final foodRow = find.byKey(
          Key('daily-food-row-${loggedItems.single.id}'),
        );
        // Drift's table-watched stream re-reads joined meal/food rows on real
        // SQLite IO, not the fake widget clock. Do not mistake the DB commit
        // for an immediately painted row. Assert that the actual row appears.
        final focusedMeal = find.byKey(
          const Key('daily-log-focused-meal-page'),
        );
        expect(
          focusedMeal,
          findsOneWidget,
          reason: 'Saving returns to the same meal instead of another route.',
        );
        // The meal summary is tall. The saved-food card may be lazily built
        // below the viewport, on smaller viewports.
        // Scroll to the real card, then wait for its authoritative row.
        await tester.scrollUntilVisible(
          find.byKey(const Key('daily-meal-detail-items')),
          230,
          scrollable: find
              .descendant(of: focusedMeal, matching: find.byType(Scrollable))
              .first,
        );
        await tester.pump();
        await _waitForSavedMealRow(tester, foodRow);
        expect(
          find.descendant(
            of: find.byKey(const Key('daily-log-focused-meal-page')),
            matching: foodRow,
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: foodRow,
            matching: find.text('Plain Greek yogurt'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily-meal-detail-summary')),
          findsOneWidget,
        );
        expect(loggedMeals, hasLength(1));
        expect(loggedMeals.single.type, mealType);
        expect(
          DateUtils.isSameDay(loggedMeals.single.date, selectedDate),
          isTrue,
        );
        if (historicalLunch) {
          expect(
            await MealRepository(database).watchMealsForDate(today).first,
            isEmpty,
          );
        }
        expect(loggedItems, hasLength(1));
        expect(loggedItems.single.foodId, foodId);
        final factor = fixture.quantity / fixture.serving;
        expect(loggedItems.single.quantity, fixture.quantity);
        expect(loggedItems.single.calories, closeTo(59 * factor, 0.000001));
        expect(loggedItems.single.protein, closeTo(10.3 * factor, 0.000001));
        expect(loggedItems.single.servingSizeSnapshot, fixture.serving);
        expect(loggedItems.single.servingUnitSnapshot, fixture.unit);
        expect(loggedItems.single.nutrientEvidenceMask, greaterThan(0));
        if (fixture.unit == 'g') {
          expect(loggedItems.single.foodVerifiedSnapshot, isTrue);
        }
        expect(loggedItems.single.foodSourceSnapshot, 'USDA FoodData Central');
        final detailScroll = tester.state<ScrollableState>(
          find
              .descendant(of: focusedMeal, matching: find.byType(Scrollable))
              .first,
        );
        detailScroll.position.jumpTo(detailScroll.position.minScrollExtent);
        await tester.pumpAndSettle();
        final detailBack = find.byKey(const Key('daily-meal-detail-back'));
        expect(tester.widget<BackButton>(detailBack).onPressed, isNotNull);
        await tester.tap(detailBack);
        await tester.pumpAndSettle();
        expect(todayOffset(), closeTo(returnOffset, 1));
        if (historicalLunch) {
          final lunch = find.byKey(const Key('daily-meal-log-lunch'));
          await tester.ensureVisible(lunch);
          await tester.pumpAndSettle();
          await tester.tap(lunch);
          await tester.pumpAndSettle();
          expect(
            ProviderScope.containerOf(
              tester.element(focusedMeal),
            ).read(selectedLogDateProvider),
            selectedDate,
          );
          final list = find
              .descendant(of: focusedMeal, matching: find.byType(Scrollable))
              .first;
          await tester.scrollUntilVisible(foodRow, 230, scrollable: list);
          expect(
            find.descendant(
              of: foodRow,
              matching: find.text('Plain Greek yogurt'),
            ),
            findsOneWidget,
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        final reopenedItems = await database.select(database.mealItems).get();
        expect(reopenedItems.single.foodId, foodId);
        await database.close();
        databaseClosed = true;
      },
    );
  }

  test(
    'atomic reviewed add rolls back a meal when its food is invalid',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);

      await expectLater(
        MealRepository(database).addReviewedMealItemsAtomically(
          date: DateTime(2026, 8, 14),
          mealType: 'breakfast',
          items: const [(foodId: 999999, quantity: 100)],
        ),
        throwsStateError,
      );

      expect(await database.select(database.meals).get(), isEmpty);
      expect(await database.select(database.mealItems).get(), isEmpty);
    },
  );
}

/// The progressive authority reads SQLite on an actual executor. In widget
/// tests, a single fake-async one-second pump does not guarantee real IO ran.
/// Wait for the REAL result (never fake the food), with a strict bounded retry.
Future<void> _waitForFoodResult(
  WidgetTester tester,
  String displayName, {
  Finder? inside,
}) async {
  final text = find.text(displayName);
  final match = inside == null
      ? text
      : find.descendant(of: inside, matching: text);
  for (var attempt = 0; attempt < 100 && match.evaluate().isEmpty; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (attempt % 5 == 0) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
  }
}

Future<void> _waitForSavedMealRow(WidgetTester tester, Finder row) async {
  for (var attempt = 0; attempt < 100 && row.evaluate().isEmpty; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (attempt % 5 == 0) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
  }
}
