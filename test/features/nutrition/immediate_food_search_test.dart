import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/food_page.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/food_translation_attribution.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_presentation_localizer.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ControlledFoodSearch extends FoodRuntimeSearchAuthority {
  // ignore: use_super_parameters
  _ControlledFoodSearch(FoodRepository repository)
    : super(repository, catalogResolver: () async => null);

  final requests = <String, StreamController<FoodRuntimeSearchResult>>{};
  final retired = <String>[];

  @override
  Stream<FoodRuntimeSearchResult> searchResultsProgressively(
    String query, {
    int limit = 50,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) {
    final response = StreamController<FoodRuntimeSearchResult>.broadcast(
      onCancel: () => retired.add(query),
      sync: true,
    );
    requests[query] = response;
    return response.stream;
  }

  void emit(String query, List<Food> rows) {
    requests[query]!.add(
      FoodRuntimeSearchResult(
        foods: rows,
        source: FoodRuntimeSearchSource.localOnly,
      ),
    );
  }

  Future<void> close() async {
    for (final stream in requests.values) {
      if (!stream.isClosed) await stream.close();
    }
  }
}

void main() {
  test(
    'short Arabic input preserves its script and reviewed Japanese stays Japanese',
    () {
      String locale(String query, String app) =>
          FoodPresentationLocalizer.resultLocaleForQuery(
            query: query,
            interfaceLocaleTag: app,
          );
      expect(locale('تف', 'ar'), 'ar');
      expect(locale('تف', 'fa'), 'fa');
      expect(locale('鶏肉', 'ja'), 'ja');
    },
  );

  for (final standalone in [true, false]) {
    for (final arabic in [false, true]) {
      testWidgets(
        '${standalone ? 'Food Log' : 'Food catalog'} ${arabic ? 'AR' : 'EN'} shows owner shortcuts before browse and searches from one letter',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.physicalSize = const Size(800, 1400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final database = AppDatabase.forTesting(
            DatabaseConnection(
              NativeDatabase.memory(),
              closeStreamsSynchronously: true,
            ),
          );
          final foods = FoodRepository(database);
          addTearDown(database.close);
          await foods.addFood(
            name: 'Apple',
            arabicName: 'تفاح',
            category: 'fruit',
            isCustom: false,
            servingSize: 100,
            servingUnit: 'g',
            calories: 52,
            protein: 0.3,
            carbs: 14,
            fats: 0.2,
          );
          await foods.addFood(
            name: 'Banana',
            arabicName: 'موز',
            category: 'fruit',
            isCustom: false,
            servingSize: 100,
            servingUnit: 'g',
            calories: 89,
            protein: 1,
            carbs: 23,
            fats: 0.3,
          );
          await foods.addFood(
            name: 'Apple Fuji',
            arabicName: 'تفاح فوجي',
            category: 'fruit',
            isCustom: false,
            servingSize: 100,
            servingUnit: 'g',
            calories: 57,
            protein: 0.2,
            carbs: 15,
            fats: 0.1,
          );
          final all = await foods.getFoods();
          final apple = all.singleWhere((food) => food.name == 'Apple');
          final banana = all.singleWhere((food) => food.name == 'Banana');
          final fuji = all.singleWhere((food) => food.name == 'Apple Fuji');
          final fujiTile = standalone
              ? find.byKey(Key('food-log-food-${fuji.id}'))
              : find.byWidgetPredicate(
                  (widget) =>
                      widget is GoogleFoodNameText && widget.name == fuji.name,
                );
          final authority = _ControlledFoodSearch(foods);
          final heldBrowse = StreamController<List<Food>>.broadcast();
          addTearDown(heldBrowse.close);
          addTearDown(authority.close);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(database),
                preferencesRepositoryProvider.overrideWithValue(
                  PreferencesRepository(database),
                ),
                foodRepositoryProvider.overrideWithValue(foods),
                foodRuntimeSearchAuthorityProvider.overrideWithValue(authority),
                foodsProvider.overrideWith((ref) => heldBrowse.stream),
                favoriteFoodsProvider.overrideWith(
                  (ref) => Stream.value([apple]),
                ),
                recentFoodsProvider.overrideWith(
                  (ref) => Stream.value([banana]),
                ),
                foodLogPopularFoodsProvider.overrideWithValue(
                  const AsyncData([]),
                ),
              ],
              child: MaterialApp(
                locale: Locale(arabic ? 'ar' : 'en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                home: standalone
                    ? const FoodLogPage()
                    : const FoodPage(embedded: true),
              ),
            ),
          );
          await tester.pump();
          await tester.pump();
          final appleLabel = find.text(arabic ? 'تفاح' : 'Apple');
          final bananaLabel = find.text(arabic ? 'موز' : 'Banana');
          expect(appleLabel, findsOneWidget);
          expect(bananaLabel, findsOneWidget);

          final field = standalone
              ? find.byKey(const Key('food-log-search'))
              : find.byType(SearchBar);
          final first = arabic ? 'ت' : 'a';
          final second = arabic ? 'تف' : 'ap';
          final next = arabic ? 'م' : 'b';
          await tester.enterText(field, first);
          expect(authority.requests[first], isNotNull);
          authority.emit(first, [apple, fuji]);
          await tester.pump();
          expect(appleLabel, findsOneWidget);
          expect(bananaLabel, findsNothing);

          await tester.enterText(field, second);
          await tester.pump();
          expect(appleLabel, findsOneWidget);
          expect(authority.retired, contains(first));
          authority.emit(second, []);
          await tester.pump();
          expect(appleLabel, findsOneWidget);
          expect(fujiTile, findsOneWidget);
          authority.emit(second, [apple]);
          await tester.pump();
          expect(appleLabel, findsOneWidget);
          expect(fujiTile, findsOneWidget);

          await tester.enterText(field, next);
          await tester.pump();
          expect(appleLabel, findsNothing);
          expect(fujiTile, findsNothing);
          expect(authority.retired, contains(second));
          authority.emit(second, [apple]);
          authority.emit(next, [banana]);
          await tester.pump();
          expect(appleLabel, findsNothing);
          expect(bananaLabel, findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
