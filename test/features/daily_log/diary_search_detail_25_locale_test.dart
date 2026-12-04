import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_food_log.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/core/units/measurement_units.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_label_badge.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_presentation_localizer.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _diaryVisualOwner = 'diary-verified-free-member';

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    final tag = BilLocalePolicy.canonicalTag(locale);
    testWidgets('$tag diary search and food detail render at 160% text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
        await tester.runAsync(database.close);
      });
      final foods = FoodRepository(database);
      final foodId = await foods.addFood(
        name: 'Chicken breast',
        arabicName: 'صدر دجاج',
        category: 'Poultry',
        calories: 165,
        protein: 31,
        carbs: 0,
        fats: 3.6,
        servingSize: 100,
        servingUnit: 'g',
        fiber: 0,
        sodium: 74,
        isCustom: false,
        verified: true,
        source: 'USDA FoodData Central',
      );
      await foods.recordRecent(foodId);
      final food = (await database.select(database.foods).get()).single;
      if (tag == 'ar' || tag == 'en') {
        final favoriteId = await foods.addFood(
          name: 'Apple',
          arabicName: 'تفاح',
          category: 'Fruit',
          calories: 52,
          protein: 0.3,
          carbs: 14,
          fats: 0.2,
          servingSize: 100,
          servingUnit: 'g',
          isCustom: false,
          verified: true,
          source: 'USDA FoodData Central',
        );
        await foods.setFavorite(favoriteId, true);
      }
      final selectedDate = DateTime(2026, 8, 22);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            verifiedEntitlementOwnerSeedProvider.overrideWithValue(
              _diaryVisualOwner,
            ),
            verifiedEntitlementOwnerProvider.overrideWith(
              (_) => Stream.value(_diaryVisualOwner),
            ),
            seedCatalogProvider.overrideWith((ref) async {}),
            foodsProvider.overrideWithValue(AsyncData([food])),
            dailyWaterProvider.overrideWithValue(
              const AsyncData(<WaterEntry>[]),
            ),
            usualMealsProvider(
              'breakfast',
            ).overrideWith((ref) async => <UsualMealCandidate>[]),
            selectedLogDateProvider.overrideWith((ref) => selectedDate),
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
            foodRepositoryProvider.overrideWithValue(foods),
            foodRuntimeSearchAuthorityProvider.overrideWithValue(
              FoodRuntimeSearchAuthority(
                foods,
                catalogResolver: () async => null,
                networkSearchResolver: const _TeffGateway(),
              ),
            ),
            mealRepositoryProvider.overrideWithValue(MealRepository(database)),
            waterRepositoryProvider.overrideWithValue(
              WaterRepository(database),
            ),
            measurementSystemProvider.overrideWithValue(
              const AsyncData(MeasurementSystem.metric),
            ),
            verifiedSubscriptionStateProvider.overrideWithValue(
              AsyncData(
                SubscriptionState(
                  plan: CommercePlan.free,
                  entitlements: FreePlan.entitlements,
                  authority: EntitlementAuthority.verifiedServer,
                  isPurchasable: true,
                  canRestorePurchases: true,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: BilFlagshipTheme.light(
              isArabic: BilLocalePolicy.isRtlTag(tag),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child ?? const SizedBox.shrink(),
            ),
            home: const DailyLogPage(initialMealType: 'breakfast'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$tag diary');

      final logFood = find.byKey(const Key('daily-meal-log-breakfast'));
      if (logFood.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          logFood,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await Scrollable.ensureVisible(tester.element(logFood), alignment: .5);
      await tester.pumpAndSettle();
      expect(
        (Offset.zero & const Size(390, 844)).contains(
          tester.getCenter(logFood),
        ),
        isTrue,
        reason: '$tag the meal row must be on-screen before its real tap',
      );
      await tester.tap(logFood);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(TabBar), findsNothing, reason: '$tag tabs');
      expect(
        find.byKey(const Key('daily-search-meal-selector')),
        findsNothing,
        reason: '$tag keeps the meal fixed on its dedicated page',
      );
      expect(tester.takeException(), isNull, reason: '$tag search');

      final searchEntry = find.byKey(const Key('daily-meal-food-search-bar'));
      final searchController =
          tester.widget<SearchBar>(searchEntry).controller! as SearchController;
      expect(
        searchController.isOpen,
        isFalse,
        reason: '$tag user opens search',
      );
      await tester.tap(searchEntry);
      await tester.pumpAndSettle();
      expect(searchController.isOpen, isTrue);

      final landing = find.byKey(const Key('daily-meal-search-landing'));
      expect(landing, findsOneWidget);
      final typedMeal = find.byKey(const Key('daily-meal-type-phrase'));
      expect(
        find.descendant(
          of: typedMeal,
          matching: find.text(
            FoodLogRuntimeCopy.resolve(FoodLogRuntimeCopy.typeAMeal, tag)!,
          ),
        ),
        findsOneWidget,
        reason: '$tag type a meal label',
      );
      expect(tester.widget<ListTile>(typedMeal).onTap, isNotNull);
      final recentHeading = find.descendant(
        of: landing,
        matching: find.text(
          FoodLogRuntimeCopy.resolve(FoodLogRuntimeCopy.recentFoods, tag)!,
        ),
      );
      await _settleSearch(tester, recentHeading);
      expect(
        recentHeading,
        findsOneWidget,
        reason: '$tag recent foods heading',
      );
      final recentName = FoodPresentationLocalizer.foodName(
        name: food.name,
        arabicName: food.arabicName,
        localeTag: tag,
        source: food.source,
      );
      final recent = find.descendant(
        of: landing,
        matching: find.text(recentName),
      );
      final favoriteName = tag == 'ar' ? 'تفاح' : 'Apple';
      if (tag == 'ar' || tag == 'en') {
        await _settleSearch(tester, recent);
        expect(
          recent,
          findsOneWidget,
          reason: '$tag shows recent food on open',
        );
        final favorite = find.descendant(
          of: landing,
          matching: find.text(favoriteName),
        );
        await _settleSearch(tester, favorite);
        expect(
          favorite,
          findsOneWidget,
          reason: '$tag shows favorites on open',
        );
      }

      const query = 'chicken';
      final resultLocale = FoodPresentationLocalizer.resultLocaleForQuery(
        query: query,
        interfaceLocaleTag: tag,
      );
      expect(
        resultLocale,
        'en',
        reason: '$tag English query owns the result language',
      );
      final expectedName = FoodPresentationLocalizer.foodName(
        name: food.name,
        arabicName: food.arabicName,
        localeTag: resultLocale,
        source: food.source,
      );
      if (tag == 'ar') {
        await tester.enterText(find.byType(SearchBar).last, 'تيف مطبوخ');
        final trustedTeffName = FoodPresentationLocalizer.foodName(
          name: 'Teff, cooked',
          localeTag: 'ar',
          source: 'USDA FoodData Central',
        );
        await _settleSearch(tester, find.text(trustedTeffName));
        expect(
          find.text(trustedTeffName),
          findsOneWidget,
          reason:
              'Explicit Arabic search must not hide a trusted USDA cloud hit',
        );
      }
      await tester.enterText(find.byType(SearchBar).last, query);
      final results = find.byKey(const Key('daily-meal-search-results'));
      final matchingChicken = find.descendant(
        of: results,
        matching: find.text(expectedName),
      );
      await _settleSearch(tester, matchingChicken);
      expect(matchingChicken, findsOneWidget, reason: '$tag food name');
      expect(landing, findsNothing, reason: '$tag query replaces the landing');
      expect(
        find.descendant(of: results, matching: find.text(favoriteName)),
        findsNothing,
        reason: '$tag an unrelated favorite cannot survive the query',
      );
      final verifiedBadge = find.byKey(
        const Key('daily-search-verified-food-badge'),
      );
      expect(verifiedBadge, findsOneWidget, reason: '$tag verified badge');
      final verifiedIcon = find.descendant(
        of: verifiedBadge,
        matching: find.byIcon(Icons.verified_rounded),
      );
      expect(verifiedIcon, findsOneWidget, reason: '$tag verified icon');
      expect(
        tester.widget<Icon>(verifiedIcon).color,
        const Color(0xFF56C878),
        reason: '$tag verified badge keeps the Food Search reference green',
      );
      final addFood = find.byKey(const Key('daily-search-add-food-action'));
      expect(addFood, findsOneWidget, reason: '$tag styled add action');
      expect(
        tester.widget(addFood),
        isA<Semantics>(),
        reason: '$tag icon-only add action has an accessible button label',
      );
      expect(
        find.descendant(of: addFood, matching: find.byIcon(Icons.add_rounded)),
        findsOneWidget,
        reason: '$tag icon-only action contains a single plus',
      );
      expect(
        find.descendant(of: addFood, matching: find.byType(InkWell)),
        findsOneWidget,
        reason: '$tag plus retains an independently tappable ripple',
      );
      expect(
        find.descendant(of: addFood, matching: find.byType(Text)),
        findsNothing,
        reason: '$tag must not regress to the + Add text button',
      );
      expect(
        tester.takeException(),
        isNull,
        reason: '$tag localized search result',
      );
      await tester.tap(find.text(expectedName));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.byKey(const Key('daily-log-focused-food-detail')),
        findsOneWidget,
        reason: '$tag focused detail',
      );
      for (final repeatedControl in const <String>[
        'daily-search-barcode',
        'daily-search-voice',
        'daily-search-meal-scan',
        'daily-search-quick-add',
      ]) {
        expect(
          find.byKey(Key(repeatedControl)),
          findsNothing,
          reason: '$tag no repeated $repeatedControl in detail',
        );
      }
      expect(
        find.descendant(
          of: find.byKey(const Key('daily-log-focused-food-detail')),
          matching: find.byType(SearchBar),
        ),
        findsNothing,
        reason: '$tag no repeated food search in detail',
      );
      expect(
        find.byKey(const Key('daily-log-meal-type-field')),
        findsOneWidget,
        reason: '$tag has one clear meal-type choice',
      );
      expect(
        find.byKey(const Key('daily-log-water-shortcut')),
        findsNothing,
        reason: '$tag has no repeated diary water section',
      );
      expect(
        find.byKey(const Key('daily-log-exercise-section')),
        findsNothing,
        reason: '$tag keeps exercise outside the focused food editor',
      );
      expect(
        find.byKey(const Key('daily-log-body-context-link')),
        findsNothing,
        reason: '$tag keeps body context outside the focused food editor',
      );
      expect(
        find.byKey(const Key('daily-log-save-meal-action')),
        findsOneWidget,
        reason: '$tag preserves the focused save action',
      );
      expect(
        find.byKey(const Key('daily-log-food-premium-group')),
        findsOneWidget,
        reason: '$tag keeps paid macro and nutrient values under one gate',
      );
      expect(
        find.byKey(const Key('premium-nutrition-glass')),
        findsNWidgets(3),
        reason: '$tag masks each paid macro value without masking its name',
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('daily-log-food-premium-group'))),
      );
      expect(
        container.read(verifiedEntitlementOwnerProvider).requireValue,
        _diaryVisualOwner,
        reason: '$tag uses its verified member fixture',
      );
      expect(
        container.read(verifiedEntitlementOwnerIdProvider),
        _diaryVisualOwner,
      );
      final presentation = container.read(
        verifiedSubscriptionPresentationProvider,
      );
      expect(presentation.isLoading, isFalse);
      expect(presentation.hasError, isFalse);
      expect(
        presentation.requireValue.authority,
        EntitlementAuthority.verifiedServer,
      );
      expect(presentation.requireValue.plan, CommercePlan.free);
      expect(
        find.descendant(
          of: find.byKey(const Key('daily-log-food-premium-group')),
          matching: find.byType(PremiumLabelBadge),
        ),
        findsOneWidget,
        reason: '$tag has one group badge, not one badge per value',
      );
      final nutritionFacts = find.byKey(const Key('daily-log-nutrition-facts'));
      await tester.ensureVisible(nutritionFacts);
      await tester.pump();
      expect(nutritionFacts, findsOneWidget, reason: '$tag Nutrition Facts');
      final detailException = tester.takeException();
      if (detailException is FlutterError) {
        // Kept intentionally: a failing locale prints the exact overflowing
        // widget instead of only the short RenderFlex summary.
        debugPrint(detailException.toStringDeep());
      }
      expect(detailException, isNull, reason: '$tag detail');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.idle();
    });
  }
}

// The database search and debounce schedule successive asynchronous stages.
// Retain the exact result assertions after advancing them in bounded steps.
Future<void> _settleSearch(WidgetTester tester, Finder result) async {
  for (var tick = 0; tick < 60 && result.evaluate().isEmpty; tick++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _TeffGateway extends TrustedFoodNetworkSearchResolver {
  const _TeffGateway();

  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async {
    if (query.trim() != 'تيف مطبوخ') return const <UnifiedFood>[];
    return const <UnifiedFood>[
      UnifiedFood(
        id: 'usda:172672',
        name: 'Teff, cooked',
        category: 'Foundation',
        serving: FoodServing(amount: 100, unit: 'g', grams: 100),
        nutrients: <FoodNutrient, NutrientAmount>{
          FoodNutrient.calories: NutrientAmount.known(101),
          FoodNutrient.protein: NutrientAmount.known(3.87),
          FoodNutrient.carbohydrates: NutrientAmount.known(19.86),
          FoodNutrient.fat: NutrientAmount.known(0.65),
        },
        source: FoodDataSource.foundation,
        sourceLabel: 'USDA FoodData Central — verified',
        verified: true,
        isCustom: false,
      ),
    ];
  }
}
