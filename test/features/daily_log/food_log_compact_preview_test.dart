import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/active_mobile_catalog_resolver.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _asset = 'assets/catalogs/bil_food_core.sqlite';
const _riceQuery = 'rice red unenriched dry raw';

class _TestCatalogWarmer extends ActiveMobileCatalogResolver {
  @override
  Future<void> prepareBundledCore() async {}
}

class _UnavailableGateway extends TrustedFoodNetworkSearchResolver {
  final calls = <String>[];

  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async {
    calls.add(query);
    return decodeSearchResponseForTesting(503, {
      'error': 'food_provider_unavailable',
    });
  }
}

void main() {
  testWidgets('Food Log retires a pending preview selection on A → B → A', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = FoodRepository(database);
    expect(await repository.getFoods(), isEmpty);
    var catalogOpens = 0;
    final heldSelection = Completer<UsdaCoreCatalogRepository>();
    final gateway = _UnavailableGateway();
    final authority = FoodRuntimeSearchAuthority(
      repository,
      catalogResolver: () async {
        catalogOpens++;
        if (catalogOpens == 2) return heldSelection.future;
        return UsdaCoreCatalogRepository.open(_asset);
      },
      networkSearchResolver: gateway,
    );
    final dayA = DateTime(2026, 11, 20);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        foodRepositoryProvider.overrideWithValue(repository),
        activeMobileCatalogResolverProvider.overrideWithValue(
          _TestCatalogWarmer(),
        ),
        foodRuntimeSearchAuthorityProvider.overrideWithValue(authority),
        seedCatalogProvider.overrideWith((ref) async {}),
        foodsProvider.overrideWith((ref) => Stream.value(const [])),
        favoriteFoodsProvider.overrideWith((ref) => Stream.value(const [])),
        recentFoodsProvider.overrideWith((ref) => Stream.value(const [])),
        foodLogPopularFoodsProvider.overrideWithValue(const AsyncData([])),
        selectedLogDateProvider.overrideWith((ref) => dayA),
      ],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
          home: FoodLogPage(initialMealType: 'lunch'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final search = find.byKey(const Key('food-log-search'));
    await tester.enterText(search, _riceQuery);
    await tester.pumpAndSettle();

    final add = find.byKey(const Key('food-log-add-usda:2710838'));
    expect(add, findsOneWidget);
    expect(await repository.getFoods(), isEmpty);
    expect(catalogOpens, 1);
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    expect(catalogOpens, 2);

    container.read(selectedLogDateProvider.notifier).state = DateTime(
      2026,
      11,
      21,
    );
    await tester.pump();
    container.read(selectedLogDateProvider.notifier).state = dayA;
    await tester.pump();
    heldSelection.complete(UsdaCoreCatalogRepository.open(_asset));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('food-log-serving-quantity-field')),
      findsNothing,
    );
    expect(add, findsOneWidget);
    expect(await repository.getFoods(), isEmpty);
    expect(await database.select(database.meals).get(), isEmpty);

    const missing = 'zzqq missing specimen';
    await tester.enterText(search, missing);
    await tester.pumpAndSettle();
    expect(gateway.calls, [missing]);
    expect(find.byKey(const Key('diary-search-incomplete')), findsOneWidget);
    expect(find.text('No foods found'), findsNothing);
    expect(await database.select(database.mealItems).get(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
