import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/food_page.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _asset = 'assets/catalogs/bil_food_core.sqlite';
const _riceId = 'usda:2710838';
const _riceQuery = 'rice red unenriched dry raw';
const _riceKey = ValueKey(_riceId);
const _detailsKey = Key('food-catalog-nutrition-facts-glass');

class _OfflineSearch extends TrustedFoodNetworkSearchResolver {
  const _OfflineSearch();

  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async =>
      const [];
}

void main() {
  late AppDatabase database;
  late FoodRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    repository = FoodRepository(database);
    expect(await repository.getFoods(), isEmpty);
  });

  tearDown(() async => database.close());

  Future<void> openSearch(
    WidgetTester tester,
    FoodRuntimeSearchAuthority authority,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          foodRepositoryProvider.overrideWithValue(repository),
          foodRuntimeSearchAuthorityProvider.overrideWithValue(authority),
          foodsProvider.overrideWith((ref) => Stream.value(const [])),
          favoriteFoodsProvider.overrideWith((ref) => Stream.value(const [])),
          recentFoodsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: FoodPage(embedded: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(SearchBar), _riceQuery);
    await tester.pumpAndSettle();
    expect(find.byKey(_riceKey), findsOneWidget);
    expect(await repository.getFoods(), isEmpty);
  }

  Finder riceTileChild(Finder child) =>
      find.descendant(of: find.byKey(_riceKey), matching: child);

  testWidgets('catalog opens the exact USDA facts only when selected', (
    tester,
  ) async {
    var opens = 0;
    final authority = FoodRuntimeSearchAuthority(
      repository,
      catalogResolver: () async {
        opens++;
        return UsdaCoreCatalogRepository.open(_asset);
      },
      networkSearchResolver: const _OfflineSearch(),
    );

    await openSearch(tester, authority);
    expect(opens, 1);
    expect(find.byKey(_detailsKey), findsNothing);
    await tester.tap(riceTileChild(find.byType(ListTile)));
    await tester.pumpAndSettle();

    expect(find.byKey(_detailsKey), findsOneWidget);
    expect(opens, 2);
    final stored = (await repository.getFoods()).single;
    expect(stored.uuid, _riceId);
    expect((stored.servingSize, stored.servingUnit), (100.0, 'g'));
    expect(stored.magnesium, 125.5);
    expect(await database.select(database.mealItems).get(), isEmpty);
  });

  testWidgets('favoriting a preview hydrates and favorites only that food', (
    tester,
  ) async {
    var opens = 0;
    final authority = FoodRuntimeSearchAuthority(
      repository,
      catalogResolver: () async {
        opens++;
        return UsdaCoreCatalogRepository.open(_asset);
      },
      networkSearchResolver: const _OfflineSearch(),
    );

    await openSearch(tester, authority);
    await tester.tap(riceTileChild(find.byTooltip('Add favorite')));
    await tester.pumpAndSettle();

    expect(opens, 2);
    expect((await repository.getFoods()).single.uuid, _riceId);
    final favorite = (await database.select(database.favorites).get()).single;
    expect(favorite.foodId, (await repository.getFoods()).single.id);
    expect(find.byKey(_detailsKey), findsNothing);
  });

  testWidgets('changing the catalog query retires a pending detail selection', (
    tester,
  ) async {
    var opens = 0;
    final delayed = Completer<UsdaCoreCatalogRepository>();
    final authority = FoodRuntimeSearchAuthority(
      repository,
      catalogResolver: () async {
        opens++;
        if (opens == 2) return delayed.future;
        return UsdaCoreCatalogRepository.open(_asset);
      },
      networkSearchResolver: const _OfflineSearch(),
    );

    await openSearch(tester, authority);
    await tester.tap(riceTileChild(find.byType(ListTile)));
    await tester.pump();
    expect(opens, 2);

    await tester.enterText(find.byType(SearchBar), 'banana');
    await tester.pumpAndSettle();
    expect(find.byKey(_riceKey), findsNothing);
    delayed.complete(UsdaCoreCatalogRepository.open(_asset));
    await tester.pumpAndSettle();

    expect(find.byKey(_detailsKey), findsNothing);
    expect(await repository.getFoods(), isEmpty);
  });
}
