import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/unified_food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _asset = 'assets/catalogs/bil_food_core.sqlite';
const _riceQuery = 'rice red unenriched dry raw';
const _tilePrefix = 'daily-search-food-';
const _searchBar = Key('daily-meal-food-search-bar');
const _results = Key('daily-meal-search-results');
const _add = Key('daily-search-add-food-action');
const _detail = Key('daily-log-focused-food-detail');

class _NoNetwork extends TrustedFoodNetworkSearchResolver {
  const _NoNetwork();

  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async =>
      const [];
}

void main() {
  Future<({AppDatabase db, FoodRepository foods})> mount(
    WidgetTester tester, {
    required Future<UnifiedFoodRepository?> Function() catalogResolver,
    bool useScheduledGoal = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = FoodRepository(database);
    expect(await repository.getFoods(), isEmpty);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        foodRepositoryProvider.overrideWithValue(repository),
        seedCatalogProvider.overrideWith((ref) async {}),
        foodsProvider.overrideWithValue(const AsyncData([])),
        favoriteFoodsProvider.overrideWithValue(const AsyncData([])),
        recentFoodsProvider.overrideWithValue(const AsyncData([])),
        selectedLogDateProvider.overrideWith((ref) => DateTime(2026, 11, 20)),
        if (useScheduledGoal) ...[
          verifiedSubscriptionAccessProvider.overrideWithValue(
            AsyncData(
              SubscriptionState(
                plan: CommercePlan.premium,
                entitlements: const {CommerceEntitlement.advancedIntelligence},
                authority: EntitlementAuthority.verifiedServer,
                isPurchasable: false,
                canRestorePurchases: false,
              ),
            ),
          ),
          defaultNutritionGoalTargetProvider.overrideWithValue(
            const NutritionGoalTarget(
              calories: 2000,
              carbsPercent: 50,
              proteinPercent: 25,
              fatPercent: 25,
            ),
          ),
          nutritionGoalScheduleProvider.overrideWith(
            (_) => Stream.value(
              const NutritionGoalSchedule(
                dayTargets: {
                  DateTime.friday: NutritionGoalTarget(
                    calories: 1000,
                    carbsPercent: 50,
                    proteinPercent: 25,
                    fatPercent: 25,
                  ),
                },
              ),
            ),
          ),
        ],
        foodRuntimeSearchAuthorityProvider.overrideWithValue(
          FoodRuntimeSearchAuthority(
            repository,
            catalogResolver: catalogResolver,
            networkSearchResolver: const _NoNetwork(),
          ),
        ),
      ],
    );
    tester.view.physicalSize = const Size(430, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      await tester.runAsync(database.close);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: DailyLogPage(
            initialMealType: 'breakfast',
            focusMealEntry: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (db: database, foods: repository);
  }

  Future<void> openSearch(WidgetTester tester, String query) async {
    final anchor = find.byKey(_searchBar);
    await tester.ensureVisible(anchor);
    await tester.tap(anchor);
    await tester.pumpAndSettle();
    final field = find.byType(SearchBar).last;
    await tester.enterText(field, query);
    await tester.pumpAndSettle();
    expect(find.byKey(_results), findsOneWidget);
  }

  Finder addAction(Finder tile) =>
      find.descendant(of: tile, matching: find.byKey(_add));

  double resultOffset(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(_results),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position
      .pixels;

  testWidgets('actual diary preview restores exact query and result offset', (
    tester,
  ) async {
    final fixture = await mount(
      tester,
      catalogResolver: () async => UsdaCoreCatalogRepository.open(_asset),
    );
    await openSearch(tester, 'rice');
    expect(await fixture.foods.getFoods(), isEmpty);
    await tester.dragFrom(const Offset(210, 620), const Offset(0, -360));
    await tester.pumpAndSettle();
    final before = resultOffset(tester);
    expect(before, greaterThan(200));
    final visibleAdd = find.byKey(_add).hitTestable().last;
    final tile = find.ancestor(
      of: visibleAdd,
      matching: find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && key.value.startsWith(_tilePrefix);
      }),
    );
    final selectedKey = tester.widget(tile).key! as ValueKey<String>;
    final expectedId = selectedKey.value.substring(_tilePrefix.length);
    expect(expectedId, startsWith('usda:'));
    await tester.tap(visibleAdd);
    await tester.pumpAndSettle();
    expect(find.byKey(_detail), findsOneWidget);
    expect((await fixture.foods.getFoods()).single.uuid, expectedId);
    expect(await fixture.db.select(fixture.db.mealItems).get(), isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester.widget<SearchBar>(find.byType(SearchBar).last).controller?.text,
      'rice',
    );
    expect(resultOffset(tester), closeTo(before, 1));
    expect(addAction(find.byKey(selectedKey)).hitTestable(), findsOneWidget);
  });

  testWidgets('closing and reopening the same diary search retires its tap', (
    tester,
  ) async {
    final delayed = Completer<UsdaCoreCatalogRepository>();
    var opens = 0;
    final fixture = await mount(
      tester,
      catalogResolver: () async {
        opens++;
        if (opens == 2) return delayed.future;
        return UsdaCoreCatalogRepository.open(_asset);
      },
    );
    await openSearch(tester, _riceQuery);
    final tile = find.byKey(const ValueKey('${_tilePrefix}usda:2710838'));
    expect(tile, findsOneWidget);
    expect(await fixture.foods.getFoods(), isEmpty);
    await tester.ensureVisible(addAction(tile));
    await tester.tap(addAction(tile));
    await tester.pump();
    expect(opens, 2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await openSearch(tester, _riceQuery);
    expect(addAction(tile).hitTestable(), findsOneWidget);

    delayed.complete(UsdaCoreCatalogRepository.open(_asset));
    await tester.pumpAndSettle();
    expect(find.byKey(_detail), findsNothing);
    expect(tile, findsOneWidget);
    expect(await fixture.foods.getFoods(), isEmpty);
    expect(await fixture.db.select(fixture.db.meals).get(), isEmpty);
    expect(await fixture.db.select(fixture.db.mealItems).get(), isEmpty);
  });

  testWidgets('selected portion uses its diary date goal without saving', (
    tester,
  ) async {
    final fixture = await mount(
      tester,
      catalogResolver: () async => UsdaCoreCatalogRepository.open(_asset),
      useScheduledGoal: true,
    );
    await openSearch(tester, _riceQuery);
    final tile = find.byKey(const ValueKey('${_tilePrefix}usda:2710838'));
    await tester.ensureVisible(addAction(tile));
    await tester.tap(addAction(tile));
    await tester.pumpAndSettle();

    final goals = find.byKey(const Key('daily-log-food-daily-goal-share'));
    await tester.ensureVisible(goals);
    expect(
      find.descendant(of: goals, matching: find.text('37%')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: goals, matching: find.text('18%')),
      findsNothing,
    );

    final amount = find.byKey(const Key('daily-log-serving-amount-field'));
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '200');
    await tester.pumpAndSettle();
    await tester.ensureVisible(goals);
    expect(
      find.descendant(of: goals, matching: find.text('74%')),
      findsOneWidget,
    );
    expect(await fixture.db.select(fixture.db.mealItems).get(), isEmpty);
  });
}
