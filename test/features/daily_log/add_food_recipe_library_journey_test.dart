import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meals_recipes_foods_page.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/recipe_diary_confirmation_page.dart';
import 'package:body_intelligence_log/features/recipe_import/services/catalog_recipe_draft.dart';
import 'package:body_intelligence_log/features/wellness/presentation/recipe_library_page.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:body_intelligence_log/features/wellness/services/recipe_search_suggestions.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

const _browse = Key('diary-browse-saved-recipes');
const _discover = Key('diary-discover-recipe-library');
const _recipeCard = ValueKey('recipe-premium-gate-egyptian-koshari');
const _suggestion = ValueKey('diary-recipe-suggestion-egyptian-koshari');
const _sheet = ValueKey('recipe-detail-access-gate');
const _review = ValueKey('recipe-review-and-log-portion');
const _confirm = Key('confirm-recipe-diary-serving');
const _home = Key('food49-diary-origin');
final _date = DateTime(2026, 11, 18);
final _clock = DateTime.utc(2026, 11, 20);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeReleaseRepository repository;
  late List<RecipeCatalogSummary> index;
  late RecipeCatalogSummary koshari;
  late RecipeCatalogCardFacts facts;
  late RecipeSearchSuggestions suggestions;

  setUpAll(() async {
    repository = RecipeReleaseRepository(bundle: _LocalRecipeBundle());
    index = await repository.loadIndex();
    koshari = index.singleWhere((entry) => entry.id == 'egyptian-koshari');
    facts = await repository.loadCardFacts(koshari.id);
    suggestions = await RecipeSearchSuggestions.load(repository);
  });

  test(
    'the bundled Egyptian recipe has a serving basis and no cooked yield',
    () async {
      final detail = await repository.loadDetail(koshari);
      final draft = CatalogRecipeDraft.fromDetail(detail, 'ar');
      expect(draft.name, 'كشري مصري');
      expect(draft.servings, 6);
      expect(draft.cookedWeightGrams, isNull);
      expect(draft.servingsForGrams(100), isNull);
      expect(draft.nutrition?.caloriesKcal, closeTo(455.633333, 0.000001));
      expect(
        draft.nutrition?.provenance.recordId,
        'egyptian-koshari@bil-source-reconciled-20260910-v1',
      );
    },
  );

  testWidgets(
    'half serving of the four-serving Egyptian fava recipe reaches the chosen diary and survives SQLite reopen',
    (tester) async {
      const id = 'ful-medames-tahini';
      const name = 'فول مدمس بالطحينة';
      const owner = 'row82-recipe-library-owner';
      const diaryMeal = 'breakfast';
      final date = DateTime(2026, 11, 24);
      const cardKey = ValueKey('recipe-premium-gate-ful-medames-tahini');
      final summary = index.singleWhere((record) => record.id == id);
      final detail = (await tester.runAsync(
        () => repository.loadDetail(summary),
      ))!;
      final facts = RecipeCatalogCardFacts.fromDetail(detail);
      final draft = CatalogRecipeDraft.fromDetail(detail, 'ar');
      expect(draft.name, name);
      expect(draft.servings, 4);
      expect(draft.nutrition!.caloriesKcal, 591.025);
      expect(draft.cookedWeightGrams, isNull);
      expect(detail.dietaryEvidence.allergens, contains('sesame'));

      tester.view.physicalSize = const Size(540, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('bil-real-recipe-portion-'),
      ))!;
      final diaryFile = File(
        [directory.path, 'diary.sqlite'].join(Platform.pathSeparator),
      );
      addTearDown(() async {
        for (final suffix in ['', '-journal', '-wal', '-shm']) {
          final file = File(diaryFile.path + suffix);
          if (await file.exists()) await file.delete();
        }
        await directory.delete();
      });
      AppDatabase openDiary() => AppDatabase.forTesting(
        NativeDatabase(diaryFile),
        localOwnerId: owner,
      );
      final database = openDiary();
      final preferenceChanges =
          StreamController<DietaryPreferences>.broadcast();
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          seedCatalogProvider.overrideWith((_) async {}),
          dietaryPreferencesProvider.overrideWith((_) async* {
            yield const DietaryPreferences(allergens: {DietaryAllergen.sesame});
            yield* preferenceChanges.stream;
          }),
          verifiedEntitlementOwnerIdProvider.overrideWithValue(owner),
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
        ],
      );

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('ar'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: RecipeLibraryPage(
                repository: repository,
                initialCatalog: [summary],
                initialCardFacts: {id: facts},
                initialDiaryDate: date,
                initialDiaryMealType: diaryMeal,
                remoteImageDeliveryEnabled: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(dietaryPreferencesProvider).requireValue.allergens,
          {DietaryAllergen.sesame},
        );
        expect(find.byKey(cardKey), findsNothing);

        preferenceChanges.add(const DietaryPreferences());
        await tester.pumpAndSettle();
        final card = find.byKey(cardKey);
        expect(card, findsOneWidget);
        final title = find.descendant(of: card, matching: find.text(name));
        await tester.ensureVisible(title);
        await tester.tap(title);
        await tester.pumpAndSettle();
        await _waitVisible(tester, _review);
        final review = find.byKey(_review);
        await tester.ensureVisible(review);
        await tester.tap(review);
        await tester.pumpAndSettle();

        final page = tester.widget<RecipeDiaryConfirmationPage>(
          find.byType(RecipeDiaryConfirmationPage),
        );
        expect(page.recipe.servings, 4);
        expect(page.initialDate, date);
        expect(page.initialMealType, diaryMeal);
        expect(find.byKey(const Key('recipe-use-grams')), findsNothing);
        final field = find.byKey(const Key('recipe-portion-servings'));
        await tester.ensureVisible(field);
        await tester.enterText(field, '٠٫٥');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(await database.select(database.meals).get(), isEmpty);
        expect(await database.select(database.mealItems).get(), isEmpty);
        final confirm = find.byKey(_confirm);
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.byType(RecipeDiaryConfirmationPage), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 1));
        await tester.runAsync(() async {
          await preferenceChanges.close();
          await database.close();
        });
      }

      await tester.runAsync(() async {
        final reopened = openDiary();
        try {
          final meal = await reopened.select(reopened.meals).getSingle();
          final item = await reopened.select(reopened.mealItems).getSingle();
          final food = await reopened.select(reopened.foods).getSingle();
          expect(meal.dayKey, '2026-11-24');
          expect(meal.type, diaryMeal);
          expect(item.mealId, meal.id);
          expect(item.foodId, food.id);
          expect(food.name, name);
          expect(item.quantity, .5);
          expect(item.servingSizeSnapshot, 1);
          expect(item.servingUnitSnapshot, 'serving');
          expect(item.calories, closeTo(295.5125, .000001));
          expect(item.calories / (591.025 * 4), closeTo(1 / 8, .000001));
          expect(item.protein, closeTo(17.7846875, .000001));
          expect(item.carbs, closeTo(39.138, .000001));
          expect(item.fats, closeTo(8.78925, .000001));
          final evidence = MealFoodEvidence.read(
            item,
            ownerKey: LocalDatabaseScope.keyForOwner(owner),
          );
          final serving = evidence.recipe!;
          expect(evidence.isValid, isTrue);
          expect(serving.servings, .5);
          expect(
            serving.source,
            contains('ful-medames-tahini@bil-source-reconciled-20260910-v1'),
          );
          const expectedNutrients = {
            FoodNutrient.calories: 295.5125,
            FoodNutrient.protein: 17.7846875,
            FoodNutrient.carbohydrates: 39.138,
            FoodNutrient.fat: 8.78925,
            FoodNutrient.fiber: 16.564375,
            FoodNutrient.sugar: 4.234125,
            FoodNutrient.sodium: 17.81875,
            FoodNutrient.potassium: 745.06875,
          };
          for (final entry in expectedNutrients.entries) {
            expect(
              serving.value(entry.key),
              closeTo(entry.value, .000001),
              reason: entry.key.name,
            );
          }
          expect(serving.value(FoodNutrient.calcium), isNull);
        } finally {
          await reopened.close();
        }
      });
    },
  );

  for (final (showSuggestion, plan, largeText) in [
    (false, CommercePlan.free, false),
    (false, CommercePlan.premium, false),
    (true, CommercePlan.free, false),
    (true, CommercePlan.premium, false),
    (true, CommercePlan.premium, true),
  ]) {
    final origin = showSuggestion ? 'suggestion' : 'Discover';
    final layout = largeText ? ' in Arabic at 200% text size' : '';
    final query = showSuggestion && plan == CommercePlan.premium
        ? 'koshary'
        : 'كشري.';
    testWidgets(
      'Add Food $origin waits on $plan entitlement and preserves the diary destination$layout',
      (tester) async {
        final capture =
            largeText &&
            Platform.environment.containsKey('BIL_CLOSURE_CAPTURE_STAGE');
        const captureKey = Key('recipe-diary-evidence-frame');
        if (capture) await tester.runAsync(loadVisualEvidenceFont);
        final useLargeText = ValueNotifier(false);
        addTearDown(useLargeText.dispose);
        tester.view.physicalSize = const Size(640, 1280);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        final entitlement = Completer<SubscriptionState>();
        var entitlementReads = 0;
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            seedCatalogProvider.overrideWith((_) async {}),
            selectedLogDateProvider.overrideWith((_) => _date),
            verifiedEntitlementClockProvider.overrideWithValue(() => _clock),
            verifiedSubscriptionStateProvider.overrideWith((_) {
              entitlementReads++;
              return entitlement.future;
            }),
            recipeSearchSuggestionsProvider.overrideWith(
              (_) async => suggestions,
            ),
            storefrontTargetPlanProvider.overrideWith(
              (_) async => CommercePlan.premium,
            ),
          ],
        );
        var libraryOpens = 0;
        var successfulReturns = 0;
        DiaryRecipeLibraryEntry? entry;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                key: _home,
                body: showSuggestion
                    ? DiaryRecipeSearchSuggestion(
                        mealType: 'dinner',
                        query: query,
                        onSaved: () => successfulReturns++,
                      )
                    : DiarySavedRecipesButton(
                        mealType: 'dinner',
                        searchQuery: query,
                        onSaved: () => successfulReturns++,
                      ),
              ),
            ),
            GoRoute(
              path: '/daily-log',
              builder: (_, _) => const DailyLogPage(),
            ),
            GoRoute(
              path: '/wellness/recipes',
              builder: (_, state) {
                libraryOpens++;
                expect(
                  state.uri.queryParameters,
                  showSuggestion ? {'recipe': koshari.id} : isEmpty,
                );
                entry = state.extra as DiaryRecipeLibraryEntry;
                return RecipeLibraryPage(
                  diaryEntry: entry,
                  repository: repository,
                  initialCatalog: index,
                  initialRecipeId: state.uri.queryParameters['recipe'],
                  initialCardFacts: {koshari.id: facts},
                  remoteImageDeliveryEnabled: false,
                );
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        try {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                routerConfig: router,
                debugShowCheckedModeBanner: false,
                locale: const Locale('ar'),
                theme: capture
                    ? visualEvidenceTheme(
                        BilFlagshipTheme.light(isArabic: true),
                        fontFamily: 'NotoArabicEvidence',
                      )
                    : null,
                builder: (context, child) {
                  if (!largeText) return child!;
                  return ValueListenableBuilder(
                    valueListenable: useLargeText,
                    child: child,
                    builder: (context, active, child) => RepaintBoundary(
                      key: captureKey,
                      child: MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          textScaler: TextScaler.linear(active ? 2 : 1),
                        ),
                        child: child!,
                      ),
                    ),
                  );
                },
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(entitlementReads, 0);
          if (showSuggestion) {
            await _waitVisible(tester, _suggestion);
            expect(find.text('كشري مصري'), findsOneWidget);
            expect(find.byKey(_browse), findsNothing);
            expect(entitlementReads, 0);
            final tile = tester.widget<ListTile>(find.byKey(_suggestion));
            tile.onTap!();
            tile.onTap!();
            await tester.pump();
          } else {
            // The first picker can be dismissed without mounting a library route.
            await tester.tap(find.byKey(_browse));
            await tester.pumpAndSettle();
            expect(find.byKey(_discover), findsOneWidget);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(libraryOpens, 0);
            expect(await database.select(database.mealItems).get(), isEmpty);

            // Pressing the launch action twice in the same frame must not open
            // two pickers or leave an invisible picker above the library.
            final browse = tester.widget<TextButton>(find.byKey(_browse));
            browse.onPressed!();
            browse.onPressed!();
            await tester.pumpAndSettle();
            expect(find.byKey(_discover), findsOneWidget);
            await tester.tap(find.byKey(_discover));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 450));
            await _waitVisible(tester, _recipeCard);
            expect(find.text('كشري مصري'), findsOneWidget);
            await tester.tap(find.text('كشري مصري'));
            await tester.pump();
          }
          await tester.pump(const Duration(milliseconds: 450));
          await _waitVisible(tester, _sheet);
          expect(find.byKey(_discover, skipOffstage: false), findsNothing);
          expect(libraryOpens, 1);
          expect(entry?.date, _date);
          expect(entry?.mealType, 'dinner');
          expect(entry?.search, query);
          expect(find.byKey(_sheet), findsOneWidget);
          expect(find.text('مكتبة الوصفات'), findsWidgets);
          expect(find.text('Recipe library'), findsNothing);
          expect(find.byKey(_review), findsNothing);
          expect(
            find.byKey(const ValueKey('premium-route-upgrade-cta')),
            findsNothing,
          );
          expect(await database.select(database.mealItems).get(), isEmpty);

          entitlement.complete(
            SubscriptionState(
              plan: plan,
              authority: EntitlementAuthority.verifiedServer,
              entitlements: const {},
              isPurchasable: false,
              canRestorePurchases: false,
              currentPeriodEndsAt: _clock.add(const Duration(days: 10)),
            ),
          );
          await tester.pump();
          if (plan == CommercePlan.free) {
            await _waitVisible(
              tester,
              const ValueKey('premium-route-upgrade-cta'),
            );
            expect(find.byKey(_review), findsNothing);
            expect(await database.select(database.mealItems).get(), isEmpty);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.byKey(_home), findsOneWidget);
            expect(successfulReturns, 0);
            return;
          }

          await _waitVisible(tester, _review);
          await tester.pumpAndSettle();
          for (final shouldSave in [false, true]) {
            final reviewButton = find.byKey(_review);
            await tester.ensureVisible(reviewButton);
            await tester.pumpAndSettle();
            expect(reviewButton.hitTestable(), findsOneWidget);
            await tester.tap(reviewButton.hitTestable());
            await tester.pumpAndSettle();
            final page = tester.widget<RecipeDiaryConfirmationPage>(
              find.byType(RecipeDiaryConfirmationPage),
            );
            expect(page.initialDate, _date);
            expect(page.initialMealType, 'dinner');
            expect(find.byKey(const Key('recipe-use-grams')), findsNothing);
            final servings = find.byKey(const Key('recipe-portion-servings'));
            expect(tester.widget<TextField>(servings).controller?.text, '1');
            expect(await database.select(database.mealItems).get(), isEmpty);

            final reviewPage = find.byType(RecipeDiaryConfirmationPage);
            final reviewList = find.descendant(
              of: reviewPage,
              matching: find.byType(ListView),
            );
            final reviewScroll = find
                .descendant(of: reviewList, matching: find.byType(Scrollable))
                .first;
            if (largeText && shouldSave) {
              tester.view.physicalSize = const Size(360, 720);
              useLargeText.value = true;
              await tester.pumpAndSettle();
              final context = tester.element(reviewPage);
              expect(Directionality.of(context), TextDirection.rtl);
              expect(MediaQuery.textScalerOf(context).scale(16), 32);
              final position = tester
                  .state<ScrollableState>(reviewScroll)
                  .position;
              position.jumpTo(position.minScrollExtent);
              await tester.pumpAndSettle();
              expect(position.pixels, position.minScrollExtent);
              final instructions = find.text(
                'القيم التالية للحصص المختارة، وليست لكل الوصفة. راجع وجهة التسجيل قبل التأكيد.',
              );
              final instructionsBounds = tester.getRect(instructions);
              expect(
                instructionsBounds.intersect(tester.getRect(reviewList)).size,
                instructionsBounds.size,
              );
              expect(
                tester
                    .renderObject<RenderParagraph>(instructions)
                    .didExceedMaxLines,
                isFalse,
              );
              await captureClosureSurface(
                tester,
                find.byKey(captureKey),
                'arabic-200-portion-start',
              );
              await tester.scrollUntilVisible(
                servings,
                120,
                scrollable: reviewScroll,
              );
              expect(servings.hitTestable(), findsOneWidget);
              await tester.enterText(servings, '١٫٥');
              FocusManager.instance.primaryFocus?.unfocus();
              await tester.pumpAndSettle();
              final detail = await tester.runAsync(
                () => repository.loadDetail(koshari),
              );
              final portionCalories =
                  CatalogRecipeDraft.fromDetail(
                    detail!,
                    'ar',
                  ).nutrition!.caloriesKcal *
                  1.5;
              expect(portionCalories, closeTo(683.45, 0.000001));
              final preview = find.text(
                '${portionCalories.toStringAsFixed(1)} سعرة',
              );
              await tester.scrollUntilVisible(
                preview,
                120,
                scrollable: reviewScroll,
              );
              expect(preview.hitTestable(), findsOneWidget);
              await Scrollable.ensureVisible(
                tester.element(servings),
                alignment: .15,
              );
              await tester.pumpAndSettle();
              final label = tester.getRect(find.text('عدد الحصص'));
              final viewport = tester.getRect(reviewList);
              expect(label.top, greaterThanOrEqualTo(viewport.top));
              expect(label.bottom, lessThanOrEqualTo(viewport.bottom));
              expect(preview.hitTestable(), findsOneWidget);
              await captureClosureSurface(
                tester,
                find.byKey(captureKey),
                'arabic-200-portion',
              );

              final mealField = find.byKey(const ValueKey('dinner'));
              await tester.scrollUntilVisible(
                mealField,
                120,
                scrollable: reviewScroll,
              );
              await Scrollable.ensureVisible(
                tester.element(mealField),
                alignment: .45,
              );
              await tester.pumpAndSettle();
              final selectedMeal = find
                  .descendant(of: mealField, matching: find.text('العشاء'))
                  .hitTestable();
              expect(selectedMeal, findsOneWidget);
              await tester.tap(selectedMeal);
              await tester.pumpAndSettle();
              await tester.tap(find.text('الغداء').hitTestable().last);
              await tester.pumpAndSettle();
              expect(find.byKey(const ValueKey('lunch')), findsOneWidget);
              expect(await database.select(database.mealItems).get(), isEmpty);
            }

            if (!shouldSave) {
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
              expect(find.byKey(_sheet), findsOneWidget);
              expect(successfulReturns, 0);
              continue;
            }

            if (largeText) {
              await tester.scrollUntilVisible(
                find.byKey(_confirm),
                120,
                scrollable: reviewScroll,
              );
              expect(find.byKey(_confirm).hitTestable(), findsOneWidget);
              await captureClosureSurface(
                tester,
                find.byKey(captureKey),
                'arabic-200-confirm',
              );
            } else {
              await tester.ensureVisible(find.byKey(_confirm));
            }
            await tester.tap(find.byKey(_confirm));
            await tester.pumpAndSettle();
          }

          final meal = await database.select(database.meals).getSingle();
          final item = await database.select(database.mealItems).getSingle();
          final food = await database.select(database.foods).getSingle();
          expect(meal.dayKey, '2026-11-18');
          expect(meal.type, largeText ? 'lunch' : 'dinner');
          final quantity = largeText ? 1.5 : 1.0;
          expect(item.quantity, quantity);
          expect(item.calories, closeTo(455.633333 * quantity, 0.000001));
          expect(food.servingSize, 1);
          expect(food.servingUnit, 'serving');
          expect(food.uuid, startsWith('calculated-recipe-'));
          expect(food.source, contains('egyptian-koshari@'));
          expect(find.byKey(_home), findsOneWidget);
          expect(find.byType(RecipeLibraryPage), findsNothing);
          expect(find.byKey(_sheet, skipOffstage: false), findsNothing);
          expect(successfulReturns, 1);

          // The Add Food origin above is a harness. Reopen the production diary
          // on the same selected date and database to verify the painted entry.
          if (largeText) {
            // ScaffoldMessenger keeps success feedback across route pops. Let
            // it finish before checking the row in the reopened diary.
            final savedMessage = find.textContaining('أُضيفت الوصفة إلى');
            expect(savedMessage, findsOneWidget);
            final snackbar = find.ancestor(
              of: savedMessage,
              matching: find.byType(SnackBar),
            );
            expect(snackbar, findsOneWidget);
            await tester.pump(tester.widget<SnackBar>(snackbar).duration);
            await tester.pumpAndSettle();
            expect(savedMessage, findsNothing);

            router.push<void>('/daily-log');
            await tester.pumpAndSettle();
            final diary = find.byType(DailyLogPage);
            expect(diary, findsOneWidget);
            expect(find.byType(RecipeDiaryConfirmationPage), findsNothing);
            expect(container.read(selectedLogDateProvider), _date);
            final lunch = find.byKey(const Key('daily-meal-log-lunch'));
            await tester.scrollUntilVisible(
              lunch,
              120,
              scrollable: find
                  .descendant(of: diary, matching: find.byType(Scrollable))
                  .first,
            );
            await tester.ensureVisible(lunch);
            await tester.pumpAndSettle();
            await tester.tap(lunch.hitTestable());
            await tester.pumpAndSettle();
            final focusedMeal = find.byKey(
              const Key('daily-log-focused-meal-page'),
            );
            expect(focusedMeal, findsOneWidget);
            final title = find.byKey(const Key('daily-meal-detail-title'));
            expect(tester.widget<Text>(title).data, 'الغداء');
            expect(title.hitTestable(), findsOneWidget);
            final mealScroll = find
                .descendant(of: focusedMeal, matching: find.byType(Scrollable))
                .first;
            final macroTotals = find.byKey(
              const Key('daily-meal-detail-macro-totals'),
            );
            const carbsLabel = 'كربوهيدرات';
            final carbsCaption = find.descendant(
              of: macroTotals,
              matching: find.text(carbsLabel),
            );
            await tester.scrollUntilVisible(
              carbsCaption,
              120,
              scrollable: mealScroll,
            );
            await tester.pumpAndSettle();
            final carbsParagraph = tester.renderObject<RenderParagraph>(
              carbsCaption,
            );
            expect(
              carbsParagraph
                  .getBoxesForSelection(
                    TextSelection(
                      baseOffset: 0,
                      extentOffset: carbsLabel.length,
                    ),
                  )
                  .map((box) => box.top)
                  .toSet(),
              hasLength(1),
            );
            await captureClosureSurface(
              tester,
              find.byKey(captureKey),
              'arabic-200-saved-meal-macros',
            );
            await tester.scrollUntilVisible(
              find.byKey(const Key('daily-meal-detail-items')),
              120,
              scrollable: mealScroll,
            );
            final row = find.byKey(Key('daily-food-row-${item.id}'));
            for (
              var attempt = 0;
              attempt < 20 && row.evaluate().isEmpty;
              attempt++
            ) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 20)),
              );
              await tester.pump(const Duration(milliseconds: 60));
            }
            await tester.scrollUntilVisible(row, 120, scrollable: mealScroll);
            expect(food.name, 'كشري مصري');
            final recipeName = find.descendant(
              of: row,
              matching: find.text('كشري مصري'),
            );
            expect(recipeName, findsOneWidget);
            await Scrollable.ensureVisible(
              tester.element(recipeName),
              alignment: .5,
            );
            await tester.pumpAndSettle();
            final nameBounds = tester.getRect(recipeName);
            expect(
              nameBounds.intersect(tester.getRect(mealScroll)),
              nameBounds,
            );
            expect(recipeName.hitTestable(), findsOneWidget);
            expect(row.hitTestable(), findsOneWidget);
            expect(
              tester
                  .renderObject<RenderParagraph>(recipeName)
                  .didExceedMaxLines,
              isFalse,
            );
            await captureClosureSurface(
              tester,
              find.byKey(captureKey),
              'arabic-200-diary-after-save',
            );
          }
          expect(tester.takeException(), isNull);
        } finally {
          try {
            await tester.pumpWidget(const SizedBox.shrink());
          } finally {
            // The scope does not own this container. Dispose it before the
            // widget harness checks for pending entitlement timers.
            container.dispose();
          }
          // Drift defers cleanup of canceled query subscriptions to Timer.run.
          // Advance the widget clock before awaiting the database close.
          await tester.pump(const Duration(milliseconds: 1));
          await database.close();
        }
      },
    );
  }
}

Future<void> _waitVisible(WidgetTester tester, Key key) async {
  for (var i = 0; i < 20 && find.byKey(key).evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(find.byKey(key), findsOneWidget);
}

class _LocalRecipeBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final root =
        Platform.environment['BIL_FOOD49_ASSET_ROOT'] ?? Directory.current.path;
    return ByteData.sublistView(await File('$root/$key').readAsBytes());
  }
}
