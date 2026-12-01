import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_food_picker.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/recipe_import/domain/trusted_recipe.dart';
import 'package:body_intelligence_log/features/recipe_import/services/trusted_recipe_parser.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/recipe_import/presentation/trusted_recipe_import_page.dart';
import 'package:body_intelligence_log/features/recipe_import/presentation/recipe_editor_copy.dart';
import 'package:body_intelligence_log/features/recipe_import/repositories/trusted_recipe_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'pasted rows stay editable and need an explicit source without changing the measure',
    (tester) async {
      tester.view.physicalSize = const Size(650, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final foods = FoodRepository(database);
      final recipes = TrustedRecipeRepository(PreferencesRepository(database));
      const riceName = 'Kitchen QA brown rice';
      const recordedLine = '1/2 cup $riceName';
      await foods.addFood(
        name: riceName,
        category: 'grain',
        calories: 100,
        protein: 2,
        carbs: 22,
        fats: 1,
        servingSize: 100,
        servingUnit: 'g',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            foodRuntimeSearchAuthorityProvider.overrideWithValue(
              FoodRuntimeSearchAuthority(
                foods,
                catalogResolver: () async => null,
              ),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: TrustedRecipeImportPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder keyed(String key) => find.byKey(Key(key));
      String fieldValue(String key) =>
          tester.widget<TextField>(keyed(key)).controller!.text;
      Future<void> enter(String key, String value) async {
        await tester.ensureVisible(keyed(key));
        await tester.enterText(keyed(key), value);
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await enter('recipe-name', 'Rice pot');
      await enter('recipe-ingredient-name-0', 'Parsley');
      await enter('recipe-ingredient-quantity-0', '5');
      await tap(keyed('recipe-paste-ingredients'));
      await enter(
        'recipe-pasted-ingredients-text',
        '$recordedLine\nsalt to taste',
      );
      await tap(keyed('recipe-apply-pasted-ingredients'));
      expect(fieldValue('recipe-ingredient-name-0'), 'Parsley');
      expect(fieldValue('recipe-ingredient-quantity-0'), '5');
      expect(fieldValue('recipe-ingredient-name-1'), riceName);
      expect(fieldValue('recipe-ingredient-quantity-1'), '0.5');
      expect(fieldValue('recipe-ingredient-quantity-2'), isEmpty);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byType(DropdownButtonFormField<String>).at(2),
            )
            .initialValue,
        isNull,
      );
      await enter('recipe-method', 'Cook gently.');
      await tap(keyed('review-imported-recipe'));
      expect(keyed('recipe-pasted-ingredient-measure-error'), findsOneWidget);
      await tap(find.byTooltip('Remove').last);
      await tap(find.byTooltip('Remove').first);
      expect(fieldValue('recipe-ingredient-name-0'), riceName);
      expect(find.text(recordedLine), findsOneWidget);

      await tap(keyed('review-imported-recipe'));
      expect(keyed('trusted-recipe-review'), findsOneWidget);
      expect(find.text('Tap to choose the matching food'), findsOneWidget);
      expect(find.text('Linked food record'), findsNothing);
      expect(await recipes.load(), isEmpty);

      await tap(find.widgetWithText(TextButton, 'Edit'));
      expect(find.text(recordedLine), findsOneWidget);
      await tap(keyed('recipe-link-ingredient-0'));
      final pickerRice = find.descendant(
        of: find.byType(NutritionFoodPicker),
        matching: find.widgetWithText(ListTile, riceName),
      );
      await tap(pickerRice);
      expect(find.text(recordedLine), findsOneWidget);
      expect(fieldValue('recipe-ingredient-quantity-0'), '0.5');
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byType(DropdownButtonFormField<String>).first,
            )
            .initialValue,
        'cup',
      );
      await tap(keyed('review-imported-recipe'));
      expect(find.text(recipeMissingWeightText), findsOneWidget);
      expect(find.text('Nutrition not included'), findsOneWidget);
      await tap(keyed('save-reviewed-recipe'));
      final saved = (await recipes.load()).single.recipe;
      expect(saved.ingredients.single.quantity, .5);
      expect(saved.ingredients.single.unit, 'cup');
      expect(saved.ingredients.single.sourceRecordId, startsWith('local:'));
      expect(saved.nutrition, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      // The picker's Drift subscriptions close on the real async queue.
      await tester.runAsync(database.close);
    },
  );

  testWidgets(
    'reviewed USDA cup requires action and survives recipe SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(650, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('bil-reviewed-cup-'),
      ))!;
      final dbFile = File(
        [directory.path, 'recipe.sqlite'].join(Platform.pathSeparator),
      );
      addTearDown(() async {
        for (final suffix in ['', '-journal', '-shm', '-wal']) {
          final file = File(dbFile.path + suffix);
          if (await file.exists()) await file.delete();
        }
        await directory.delete();
      });
      const owner = 'reviewed-cup-test';
      final catalogPath = 'assets/catalogs/bil_food_core.sqlite';
      AppDatabase open() =>
          AppDatabase.forTesting(NativeDatabase(dbFile), localOwnerId: owner);
      final draft = TrustedRecipeDraft(
        name: 'Cooked lentils with measured serving',
        servings: 2,
        prepMinutes: 2,
        cookMinutes: 15,
        ingredients: const [
          TrustedRecipeIngredient(
            name: 'Lentils, mature seeds, cooked, boiled, without salt',
            quantity: .5,
            unit: 'cup',
            sourceRecordId: 'usda:172421',
          ),
        ],
        steps: const ['Serve cooked lentils.'],
        sourceUrl: null,
      );
      const missingCup = TrustedRecipeDraft(
        name: 'Dry rice portion',
        servings: 1,
        prepMinutes: 1,
        cookMinutes: 10,
        ingredients: [
          TrustedRecipeIngredient(
            name: 'Rice, red, unenriched, dry, raw',
            quantity: .5,
            unit: 'cup',
            sourceRecordId: 'usda:2710838',
          ),
        ],
        steps: ['Weigh before cooking.'],
        sourceUrl: null,
      );
      final acceptCup = find.byKey(
        const ValueKey('recipe-use-documented-cup-0'),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> mount(
        AppDatabase database,
        TrustedRecipeImportPage page,
      ) async {
        await tester.pumpWidget(
          ProviderScope(
            key: ObjectKey(database),
            overrides: [
              databaseProvider.overrideWithValue(database),
              foodRuntimeSearchAuthorityProvider.overrideWithValue(
                FoodRuntimeSearchAuthority(
                  FoodRepository(database),
                  catalogResolver: () async =>
                      UsdaCoreCatalogRepository.open(catalogPath),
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
              home: Builder(
                builder: (context) {
                  return Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(
                        context,
                      ).push<void>(MaterialPageRoute(builder: (_) => page)),
                      child: const Text('Open recipe'),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(find.text('Open recipe'));
      }

      Future<void> unmount(AppDatabase database) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(database.close);
      }

      final original = open();
      late SavedTrustedRecipe saved;
      try {
        await mount(
          original,
          const TrustedRecipeImportPage(initialDraft: missingCup),
        );
        expect(find.text(recipeMissingWeightText), findsOneWidget);
        expect(acceptCup, findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await mount(original, TrustedRecipeImportPage(initialDraft: draft));
        expect(find.text('0.50 cup'), findsOneWidget);
        expect(find.textContaining('198 g'), findsOneWidget);
        expect(find.text('Nutrition not included'), findsOneWidget);
        final repository = TrustedRecipeRepository(
          PreferencesRepository(original),
        );
        expect(await repository.load(), isEmpty);

        await tap(acceptCup);
        expect(acceptCup, findsNothing);
        expect(find.text('99 g'), findsOneWidget);
        expect(find.text('Nutrition with provenance'), findsOneWidget);
        expect(await repository.load(), isEmpty);

        await tap(find.byKey(const Key('confirm-reviewed-recipe-evidence')));
        await tap(find.byKey(const Key('save-reviewed-recipe')));
        saved = (await repository.load()).single;
        expect(tester.takeException(), isNull);
      } finally {
        await unmount(original);
      }

      final reopened = open();
      try {
        final persisted = (await TrustedRecipeRepository(
          PreferencesRepository(reopened),
        ).load()).single;
        expect(persisted.id, saved.id);
        final ingredient = persisted.recipe.ingredients.single;
        expect(ingredient.quantity, 99);
        expect(ingredient.unit, 'g');
        expect(ingredient.sourceRecordId, 'usda:172421');
        expect(ingredient.reviewedCup, (
          portionId: 'usda:172421:cup:90596',
          catalogVersion: 'usda-core-2026-04-v3-fndds',
          definition: 'cup',
          cups: .5,
          gramsPerCup: 198.0,
        ));
        expect(
          persisted.recipe.nutrition!.caloriesKcal,
          closeTo(57.42, .000001),
        );
        expect(
          persisted.recipe.nutrition!.provenance.recordId,
          persisted.recipe.fingerprint,
        );

        final conflicting = persisted.recipe.toJson();
        final fields = (conflicting['ingredients']! as List).single as Map;
        fields['sourceRecordId'] = 'usda:2710838';
        expect(
          () => TrustedRecipeParser.parse(jsonEncode(conflicting)),
          throwsA(isA<TrustedRecipeParseException>()),
        );

        await mount(reopened, TrustedRecipeImportPage(recipeId: persisted.id));
        expect(find.text('99 g'), findsOneWidget);
        expect(find.textContaining('198 g'), findsOneWidget);
        expect(acceptCup, findsNothing);
        await tap(find.widgetWithText(TextButton, 'Edit'));
        await tap(find.byKey(const Key('review-imported-recipe')));
        expect(find.textContaining('198 g'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await unmount(reopened);
      }
    },
  );
}
