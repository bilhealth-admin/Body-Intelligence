import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_food_picker.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _riceQuery = 'rice red unenriched dry raw';
const _riceId = 'usda:2710838';
const _riceName = 'Rice, red, unenriched, dry, raw';
const _asset = 'assets/catalogs/bil_food_core.sqlite';
const _riceKey = ValueKey('nutrition-picker-food-$_riceId');

class _NoPickerNetwork extends TrustedFoodNetworkSearchResolver {
  const _NoPickerNetwork();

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

  Future<void> openPicker(
    WidgetTester tester,
    FoodRuntimeSearchAuthority Function() authority,
    Completer<Food?> selected,
  ) async {
    tester.view.physicalSize = const Size(720, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          foodRepositoryProvider.overrideWithValue(repository),
          foodRuntimeSearchAuthorityProvider.overrideWith((ref) => authority()),
          favoriteFoodsProvider.overrideWith((ref) => Stream.value(const [])),
          recentFoodsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => selected.complete(
                  await selectNutritionFood(context, initialQuery: _riceQuery),
                ),
                child: const Text('Pick an ingredient'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick an ingredient'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(_riceKey), findsOneWidget);
  }

  testWidgets('USDA picker hydrates only the exact tapped food', (
    tester,
  ) async {
    var catalogOpens = 0;
    final selected = Completer<Food?>();
    const savedName = 'Guide to rice red unenriched dry raw';
    await repository.addFood(
      name: savedName,
      category: 'grain',
      calories: 310,
      protein: 4,
      carbs: 75,
      fats: 1,
      servingSize: 100,
      servingUnit: 'g',
    );
    final oldFood = (await repository.getFoods()).single;
    final authority = FoodRuntimeSearchAuthority(
      repository,
      catalogResolver: () async {
        catalogOpens++;
        return UsdaCoreCatalogRepository.open(_asset);
      },
      networkSearchResolver: const _NoPickerNetwork(),
    );
    await openPicker(tester, () => authority, selected);
    final tile = find.byKey(_riceKey);
    final saved = find.byKey(ValueKey('nutrition-picker-food-${oldFood.uuid}'));
    expect(tester.getTopLeft(tile).dy, lessThan(tester.getTopLeft(saved).dy));
    expect(
      find.descendant(of: tile, matching: find.textContaining('100')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.textContaining('Verified')),
      findsOneWidget,
    );
    expect((await repository.getFoods()).single.uuid, oldFood.uuid);
    expect(catalogOpens, 1);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(selected.isCompleted, isTrue);
    final food = (await selected.future)!;
    expect((food.uuid, food.name), (_riceId, _riceName));
    expect((food.servingSize, food.servingUnit), (100.0, 'g'));
    expect(food.magnesium, 125.5);
    expect(catalogOpens, 2);
    expect(
      (await repository.getFoods()).map((row) => row.uuid),
      unorderedEquals([oldFood.uuid, _riceId]),
    );
    expect(await database.select(database.mealItems).get(), isEmpty);
  });

  testWidgets('picker retains a matching preview and retires a stale tap', (
    tester,
  ) async {
    var catalogOpens = 0;
    final delayed = Completer<UsdaCoreCatalogRepository>();
    final matchingSearch = Completer<UsdaCoreCatalogRepository>();
    final selected = Completer<Food?>();
    final authority = FoodRuntimeSearchAuthority(
      repository,
      catalogResolver: () async {
        catalogOpens++;
        if (catalogOpens == 2) return delayed.future;
        if (catalogOpens == 3) return matchingSearch.future;
        return UsdaCoreCatalogRepository.open(_asset);
      },
      networkSearchResolver: const _NoPickerNetwork(),
    );
    await openPicker(tester, () => authority, selected);
    await tester.tap(find.byKey(_riceKey));
    await tester.pump();
    expect(catalogOpens, 2);

    final search = find.byType(TextField);
    await tester.enterText(search, 'rice red unenriched dry');
    await tester.pump();
    expect(catalogOpens, 3);
    expect(matchingSearch.isCompleted, isFalse);
    expect(find.byKey(_riceKey), findsOneWidget);
    await tester.enterText(search, 'banana');
    await tester.pumpAndSettle();
    expect(find.byKey(_riceKey), findsNothing);

    delayed.complete(UsdaCoreCatalogRepository.open(_asset));
    matchingSearch.complete(UsdaCoreCatalogRepository.open(_asset));
    await tester.pumpAndSettle();
    expect(selected.isCompleted, isFalse);
    expect(await repository.getFoods(), isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await selected.future, isNull);
    expect(await database.select(database.mealItems).get(), isEmpty);
  });

  testWidgets(
    'owner change removes a covered picker and retires its selection',
    (tester) async {
      var catalogOpens = 0;
      final delayed = Completer<UsdaCoreCatalogRepository>();
      final selected = Completer<Food?>();
      var authority = FoodRuntimeSearchAuthority(
        repository,
        catalogResolver: () async {
          catalogOpens++;
          if (catalogOpens == 2) return delayed.future;
          return UsdaCoreCatalogRepository.open(_asset);
        },
        networkSearchResolver: const _NoPickerNetwork(),
      );
      await openPicker(tester, () => authority, selected);
      await tester.tap(find.byKey(_riceKey));
      await tester.pump();
      expect(catalogOpens, 2);

      final picker = tester.element(find.byType(NutritionFoodPicker));
      final scope = ProviderScope.containerOf(picker, listen: false);
      unawaited(
        showDialog<void>(
          context: picker,
          builder: (context) => AlertDialog(
            title: const Text('Account context'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Dismiss account context'),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Account context'), findsOneWidget);
      authority = FoodRuntimeSearchAuthority(repository);
      scope.invalidate(foodRuntimeSearchAuthorityProvider);
      await tester.pumpAndSettle();
      expect(find.text('Account context'), findsOneWidget);
      expect(
        find.byType(NutritionFoodPicker, skipOffstage: false),
        findsNothing,
      );

      delayed.complete(UsdaCoreCatalogRepository.open(_asset));
      await tester.pumpAndSettle();
      expect(selected.isCompleted, isTrue);
      expect(await selected.future, isNull);
      expect(await repository.getFoods(), isEmpty);
      await tester.tap(find.text('Dismiss account context'));
      await tester.pumpAndSettle();
      expect(find.text('Pick an ingredient'), findsOneWidget);
      expect(await database.select(database.mealItems).get(), isEmpty);
    },
  );
}
