import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/food_page.dart';
import 'package:body_intelligence_log/features/nutrition/providers/nutrition_label_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final ready in [false, true]) {
    testWidgets(
      'label option follows originating capability $ready across root sheet route',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final database = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: 'synthetic-label-scope',
        );
        addTearDown(database.close);
        await tester.runAsync(() => database.select(database.foods).get());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              foodRepositoryProvider.overrideWithValue(
                FoodRepository(database),
              ),
              foodsProvider.overrideWith((_) => Stream.value(const [])),
              favoriteFoodsProvider.overrideWith((_) => Stream.value(const [])),
              recentFoodsProvider.overrideWith((_) => Stream.value(const [])),
              nutritionLabelCapabilityProvider.overrideWith(
                (_) async => !ready,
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
              home: ProviderScope(
                overrides: [
                  nutritionLabelCapabilityProvider.overrideWith(
                    (_) async => ready,
                  ),
                ],
                child: const FoodPage(embedded: true, userOwnedOnly: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('food-primary-add-action')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('food-add-nutrition-label')),
          ready ? findsOneWidget : findsNothing,
        );
        final oldKeys = [
          'food-add-scan-barcode',
          'food-add-manual-barcode',
          'food-add-meal-photo',
          'food-add-custom-food',
        ];
        final positions = [
          for (final key in oldKeys) tester.getTopLeft(find.byKey(Key(key))).dy,
        ];
        expect(positions, orderedEquals([...positions]..sort()));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
