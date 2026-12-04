import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/recipe_diary_confirmation_page.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meals_recipes_foods_page.dart';
import 'package:body_intelligence_log/features/recipe_import/domain/trusted_recipe.dart';
import 'package:body_intelligence_log/features/recipe_import/repositories/trusted_recipe_repository.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';

TrustedRecipeDraft _recipe(String name, {TrustedRecipeNutrition? nutrition}) =>
    TrustedRecipeDraft(
      name: name,
      sourceUrl: null,
      servings: 4,
      prepMinutes: 1,
      cookMinutes: 20,
      ingredients: const [
        TrustedRecipeIngredient(name: 'Lentils', quantity: 400, unit: 'g'),
      ],
      steps: const ['Simmer until tender.'],
      nutrition: nutrition,
    );

void main() {
  testWidgets('An open recipe list retires when the diary owner changes', (
    tester,
  ) async {
    final first = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'first',
    );
    final second = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'second',
    );
    addTearDown(first.close);
    addTearDown(second.close);
    await TrustedRecipeRepository(
      PreferencesRepository(first),
    ).saveReviewed(_recipe('First private recipe'));
    await TrustedRecipeRepository(
      PreferencesRepository(second),
    ).saveReviewed(_recipe('Second private recipe'));
    final scope = StateProvider<AppDatabase>((_) => first);
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWith((ref) => ref.watch(scope))],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: DiarySavedRecipesButton(mealType: 'lunch')),
        ),
      ),
    );
    try {
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('diary-browse-saved-recipes')));
      await tester.pumpAndSettle();
      expect(find.text('First private recipe'), findsOneWidget);
      container.read(scope.notifier).state = second;
      await tester.pumpAndSettle();
      expect(find.text('First private recipe'), findsNothing);
      expect(find.text('Second private recipe'), findsNothing);
      expect(find.text('Account changed. Reopen the recipe.'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('diary-browse-saved-recipes')));
      await tester.pumpAndSettle();
      expect(find.text('Second private recipe'), findsOneWidget);
      expect(find.text('First private recipe'), findsNothing);
      expect(await first.select(first.mealItems).get(), isEmpty);
      expect(await second.select(second.mealItems).get(), isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(milliseconds: 50));
    }
  });
  for (final focused in [false, true]) {
    testWidgets(
      'Add Food saved recipe review from ${focused ? "focused diary" : "standalone Food Log"}',
      (tester) async {
        tester.view.physicalSize = focused
            ? const Size(640, 1280)
            : const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final database = AppDatabase.forTesting(
          // Detach SQLite stream listeners before the widget test clock stops.
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
          localOwnerId: 'saved-recipe-qa',
        );
        final selected = DateTime(2026, 8, 14);
        final recipes = TrustedRecipeRepository(
          PreferencesRepository(database),
        );
        try {
          await recipes.saveReviewed(_recipe('Uncalculated recipe'));
          await recipes.saveReviewed(
            _recipe(
              'Family lentil pot',
              nutrition: TrustedRecipeNutrition(
                caloriesKcal: 320,
                proteinG: 18,
                carbohydrateG: 45,
                fatG: 8,
                provenance: RecipeNutritionProvenance(
                  source: 'Fixture',
                  recordId: 'lentils',
                  verifiedAt: DateTime.utc(2026, 1, 1),
                ),
              ),
            ),
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(database),
                seedCatalogProvider.overrideWith((_) async {}),
                selectedLogDateProvider.overrideWith((ref) => selected),
              ],
              child: MaterialApp(
                locale: Locale(focused ? 'ar' : 'en'),
                theme: ThemeData(
                  platform: focused
                      ? TargetPlatform.iOS
                      : TargetPlatform.android,
                ),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: focused
                    ? const DailyLogPage(
                        initialMealType: 'dinner',
                        focusMealEntry: true,
                      )
                    : const FoodLogPage(initialMealType: 'dinner'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final recipesTab = find.byKey(const Key('food-log-tab-recipes'));
          if (focused) {
            final search = find.byKey(const Key('daily-meal-food-search-bar'));
            await tester.ensureVisible(search);
            await tester.tap(search);
            await tester.pumpAndSettle();
          } else {
            expect(recipesTab.hitTestable(), findsOneWidget);
            await tester.tap(recipesTab);
            await tester.pumpAndSettle();
            expect(tester.widget<ChoiceChip>(recipesTab).selected, isTrue);
          }
          for (final confirm in [false, true]) {
            if (focused) {
              final browse = find.byKey(
                const Key('diary-browse-saved-recipes'),
              );
              await tester.ensureVisible(browse);
              await tester.tap(browse);
              await tester.pumpAndSettle();
            }
            final invalid = find.widgetWithText(
              ListTile,
              'Uncalculated recipe',
            );
            expect(tester.widget<ListTile>(invalid).enabled, isFalse);
            expect(tester.widget<ListTile>(invalid).onTap, isNull);
            await tester.tap(find.text('Family lentil pot'));
            await tester.pumpAndSettle();
            final review = tester.widget<RecipeDiaryConfirmationPage>(
              find.byType(RecipeDiaryConfirmationPage),
            );
            expect(review.initialDate, selected);
            expect(review.initialMealType, 'dinner');
            await tester.enterText(
              find.byKey(const Key('recipe-portion-servings')),
              focused ? '٠٫٥' : '0.5',
            );
            await tester.pump();
            expect(await database.select(database.mealItems).get(), isEmpty);
            if (confirm) {
              final save = find.byKey(
                const Key('confirm-recipe-diary-serving'),
              );
              await tester.ensureVisible(save);
              await tester.tap(save);
            } else {
              await tester.binding.handlePopRoute();
            }
            await tester.pumpAndSettle();
            expect(find.byType(RecipeDiaryConfirmationPage), findsNothing);
            if (!confirm) {
              expect(await database.select(database.mealItems).get(), isEmpty);
            }
          }
          final meal = await database.select(database.meals).getSingle();
          final item = await database.select(database.mealItems).getSingle();
          expect(meal.dayKey, '2026-08-14');
          expect(meal.type, 'dinner');
          expect(item.mealId, meal.id);
          expect(item.calories, closeTo(160, .000001));
          if (focused) {
            expect(
              find.byKey(const Key('daily-log-focused-meal-page')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('daily-meal-search-landing')),
              findsNothing,
            );
          } else {
            expect(find.byType(FoodLogPage), findsOneWidget);
            expect(tester.widget<ChoiceChip>(recipesTab).selected, isTrue);
            expect(find.text('Family lentil pot'), findsOneWidget);
            final all = find.byKey(const Key('food-log-tab-all'));
            await tester.tap(all);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const Key('food-log-reference-page')),
              findsOneWidget,
            );
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          await database.close();
        }
      },
    );
  }
}
