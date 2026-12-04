import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_nutrition_glass.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:body_intelligence_log/features/nutrition/food_page.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _LabelSearch extends FoodRuntimeSearchAuthority {
  _LabelSearch(super.repository, this.food)
    : super(catalogResolver: () async => null);
  final Food food;
  @override
  Stream<FoodRuntimeSearchResult> searchResultsProgressively(
    String query, {
    int limit = 50,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) => Stream.value(
    FoodRuntimeSearchResult(
      foods: [food],
      source: FoodRuntimeSearchSource.localOnly,
    ),
  );
}

Future<Food> _mount(WidgetTester tester, {required String route}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final database = AppDatabase.forTesting(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
    localOwnerId: 'synthetic-label-route',
  );
  addTearDown(database.close);
  final repository = FoodRepository(database);
  final food = (await tester.runAsync(() async {
    final id = await repository.addFood(
      name: 'Printed food (cooked)',
      category: 'custom',
      servingSize: 100,
      servingUnit: 'g',
      calories: 100,
      protein: 1,
      carbs: 10,
      fats: 1,
      fiber: 3,
      printedLabelNutrition: ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        netCarbohydratesGrams: 5,
        preparationState: 'cooked',
      ),
    );
    return repository.findActiveFoodById(id);
  }))!;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        foodRepositoryProvider.overrideWithValue(repository),
        foodRuntimeSearchAuthorityProvider.overrideWithValue(
          _LabelSearch(repository, food),
        ),
        foodsProvider.overrideWith((_) => Stream.value([food])),
        favoriteFoodsProvider.overrideWith((_) => Stream.value(const [])),
        recentFoodsProvider.overrideWith((_) => Stream.value(const [])),
        premiumNutritionValueVisibilityProvider.overrideWith(
          (_) => (
            valuesVisible: true,
            checking: false,
            unavailable: false,
            verifiedFreeDenied: false,
          ),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: switch (route) {
          'details' => const FoodPage(embedded: true, userOwnedOnly: true),
          'focused' => const DailyLogPage(
            initialMealType: 'lunch',
            focusMealEntry: true,
          ),
          _ => const FoodLogPage(initialMealType: 'lunch'),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return food;
}

void main() {
  testWidgets(
    'standard food details present printed net separately without repeating named preparation',
    (tester) async {
      await _mount(tester, route: 'details');
      final tile = find.text('Printed food (cooked)').first;
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('Printed net/available carbohydrates'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('printed-label-facts-net-value')),
          matching: find.text('5 g'),
          matchRoot: true,
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('printed-label-facts-preparation')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  for (final focused in [false, true]) {
    testWidgets(
      'serving route focused=$focused updates printed net for the selected quantity',
      (tester) async {
        final food = await _mount(
          tester,
          route: focused ? 'focused' : 'standalone',
        );
        final search = find.byKey(
          Key(focused ? 'daily-meal-food-search-bar' : 'food-log-search'),
        );
        if (focused) {
          await tester.ensureVisible(search);
          await tester.tap(search);
          await tester.pumpAndSettle();
        }
        await tester.enterText(
          focused ? find.byType(SearchBar).last : search,
          food.name,
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        final result = focused
            ? find.descendant(
                of: find.byKey(const Key('daily-meal-search-results')),
                matching: find.text(food.name),
              )
            : find.byKey(Key('food-log-review-${food.id}'));
        await tester.ensureVisible(result);
        await tester.tap(result);
        await tester.pumpAndSettle();
        final field = find.byKey(
          Key(
            focused
                ? 'daily-log-serving-amount-field'
                : 'food-log-serving-quantity-field',
          ),
        );
        await tester.ensureVisible(field);
        await tester.enterText(field, '50');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('printed-label-facts-net-value')),
          findsOneWidget,
        );
        expect(find.text('2.5 g'), findsOneWidget);
        expect(
          find.text('3.5 g'),
          findsNothing,
          reason: 'Printed net is independent of total minus fiber.',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  }
}
