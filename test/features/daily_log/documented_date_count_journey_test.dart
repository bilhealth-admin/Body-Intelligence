import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/first_meal_milestone.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/dashboard/widgets/first_use_glass_surface.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/meal_item_evidence_presenter.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_entry_fields.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_serving_search_intent.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

const _asset = 'assets/catalogs/bil_food_core.sqlite';

const _cases = [
  (
    standalone: true,
    fdc: '168191',
    query: 'medjool',
    grams: 24,
    portion: '82634',
  ),
  (
    standalone: false,
    fdc: '171726',
    query: 'deglet noor',
    grams: 7.1,
    portion: '89265',
  ),
];

void main() {
  test(
    'bundled portions bind to exact identities and omit unknown piece weights',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final authority = FoodRuntimeSearchAuthority(
        FoodRepository(database),
        catalogResolver: () async => UsdaCoreCatalogRepository.open(_asset),
      );
      final rows = (await authority.searchDetailed(
        'تمر',
        includeNetwork: false,
        includeCommunity: false,
      )).foods;
      expect(rows, hasLength(3));
      for (final item in _cases) {
        final food = rows.singleWhere((row) => row.uuid == 'usda:${item.fdc}');
        final serving = await authority.documentedCountServingFor(food);
        expect(serving?.measure.grams, item.grams);
        expect(serving?.measure.id, 'usda:${item.fdc}:portion:${item.portion}');
        expect(food.servingSize, 100);
        expect(food.servingUnit, 'g');
        expect(
          await authority.documentedCountServingFor(
            food.copyWith(isCustom: true),
          ),
          isNull,
        );
        expect(
          await authority.documentedCountServingFor(
            food.copyWith(uuid: 'usda:174625'),
          ),
          isNull,
        );
      }
      expect(
        await authority.documentedCountServingFor(
          rows.singleWhere((food) => food.uuid == 'usda:174625'),
        ),
        isNull,
      );
    },
  );

  final deglet = _cases.last;
  for (final (item, language, query, requestedUnit) in [
    for (final item in _cases) (item, 'en', item.query, null),
    (deglet, 'ar', deglet.query, null),
    (deglet, 'ar', 'تمر دقلة نور', null),
    (_cases.first, 'en', '2 pieces medjool', FoodSearchServingUnit.piece),
    (deglet, 'ar', '٢ حبة تمر دقلة نور', FoodSearchServingUnit.piece),
    (deglet, 'ar', 'تمر دقلة نور بالجرام', FoodSearchServingUnit.grams),
  ]) {
    testWidgets('actual Add Food reviews and saves $query ($language)', (
      tester,
    ) async {
      final capture =
          requestedUnit == null &&
          Platform.environment.containsKey('BIL_CLOSURE_CAPTURE_STAGE');
      const captureKey = Key('food-count-journey-frame');
      final arabic = language == 'ar';
      final routeName = item.standalone ? 'food-log' : 'today';
      final captureLocale = arabic && query == item.query
          ? 'ar-latin'
          : language;
      final textSize = ValueNotifier(1.0);
      addTearDown(textSize.dispose);
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      if (capture) await tester.runAsync(loadVisualEvidenceFont);
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final preferences = PreferencesRepository(database);
      final selectedDate = DateTime(2026, 11, 26);
      final router = GoRouter(
        initialLocation: '/daily-log',
        routes: [
          GoRoute(
            path: '/daily-log',
            builder: (_, _) => item.standalone
                ? const FoodLogPage(initialMealType: 'lunch')
                : const DailyLogPage(
                    initialMealType: 'lunch',
                    initialAction: 'food',
                  ),
          ),
        ],
      );
      Finder keyed(String key) => find.byKey(Key(key));
      final field = item.standalone
          ? keyed('food-log-search')
          : find.byType(SearchBar).last;

      Future<void> record(String step) async {
        if (!capture) return;
        await captureClosureSurface(
          tester,
          find.byKey(captureKey),
          '$routeName-$step-$captureLocale',
        );
      }

      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              if (capture)
                verifiedSubscriptionAccessProvider.overrideWithValue(
                  AsyncData(
                    SubscriptionState(
                      plan: CommercePlan.premium,
                      entitlements: const {
                        CommerceEntitlement.advancedIntelligence,
                      },
                      authority: EntitlementAuthority.verifiedServer,
                      isPurchasable: false,
                      canRestorePurchases: false,
                    ),
                  ),
                ),
              seedCatalogProvider.overrideWith((ref) async {}),
              selectedLogDateProvider.overrideWith((ref) => selectedDate),
              foodRuntimeSearchAuthorityProvider.overrideWith(
                (ref) => FoodRuntimeSearchAuthority(
                  ref.watch(foodRepositoryProvider),
                  catalogResolver: () async =>
                      UsdaCoreCatalogRepository.open(_asset),
                ),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              locale: Locale(language),
              debugShowCheckedModeBanner: false,
              theme: capture
                  ? visualEvidenceTheme(
                      BilFlagshipTheme.light(isArabic: arabic),
                      fontFamily: arabic
                          ? 'NotoArabicEvidence'
                          : 'RobotoEvidence',
                    )
                  : null,
              builder: (context, child) => ValueListenableBuilder(
                valueListenable: textSize,
                child: capture
                    ? RepaintBoundary(key: captureKey, child: child!)
                    : child,
                builder: (context, scale, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
              ),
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
        await tester.enterText(field, query);
        await tester.pumpAndSettle();
        final catalogId = 'usda:${item.fdc}';
        if (item.standalone) {
          expect(await database.select(database.foods).get(), isEmpty);
        }
        final add = item.standalone
            ? keyed(
                requestedUnit == null
                    ? 'food-log-review-$catalogId'
                    : 'food-log-add-$catalogId',
              )
            : find
                  .descendant(
                    of: keyed('daily-meal-search-results'),
                    matching: keyed('daily-search-add-food-action'),
                  )
                  .first;
        if (arabic) {
          expect(
            find.descendant(
              of: keyed('daily-meal-search-results'),
              matching: find.text('تمر دقلة نور'),
            ),
            findsOneWidget,
          );
        }
        await tester.ensureVisible(add);
        await tester.tap(add);
        await tester.pumpAndSettle();
        final food = await (database.select(
          database.foods,
        )..where((row) => row.uuid.equals(catalogId))).getSingle();
        if (arabic) {
          expect(food.name, 'Dates, deglet noor');
          expect(food.arabicName, 'تمر دقلة نور');
        }
        if (item.standalone) {
          expect(await database.select(database.foods).get(), [food]);
        }
        final unit = keyed(
          item.standalone
              ? 'food-log-serving-unit-field'
              : 'daily-log-serving-unit-field',
        );
        final authority = FoodRuntimeSearchAuthority(
          FoodRepository(database),
          catalogResolver: () async => UsdaCoreCatalogRepository.open(_asset),
        );
        final documented = (await authority.documentedCountServingFor(food))!;
        expect(documented.measure.grams, item.grams);
        final servingLabel = documentedCountServingLabel(
          tester.element(unit),
          documented,
        );
        if (requestedUnit == null) {
          await tester.ensureVisible(unit);
          await tester.tap(unit);
          await tester.pumpAndSettle();
          final serving = find.text(servingLabel).hitTestable();
          expect(serving, findsOneWidget);
          await record('unit-menu');
          await tester.tap(serving);
        }
        await tester.pumpAndSettle();
        final amount = keyed(
          item.standalone
              ? 'food-log-serving-quantity-field'
              : 'daily-log-serving-amount-field',
        );
        await tester.ensureVisible(amount);
        final entered = find.descendant(
          of: amount,
          matching: find.byType(EditableText),
        );
        if (requestedUnit == FoodSearchServingUnit.piece) {
          expect(
            double.tryParse(
              tester.widget<EditableText>(entered).controller.text,
            ),
            2,
          );
          expect(
            find.descendant(of: unit, matching: find.text(servingLabel)),
            findsOneWidget,
          );
        } else {
          if (requestedUnit == FoodSearchServingUnit.grams) {
            expect(
              tester.widget<EditableText>(entered).controller.text,
              isEmpty,
            );
          }
          await tester.enterText(amount, requestedUnit == null ? '2' : '50');
        }
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        expect(await database.select(database.mealItems).get(), isEmpty);
        expect(
          await preferences.get(firstMealCelebrationPreferenceKey),
          isNull,
        );
        final receipt = keyed('saved-meal-confirmation');
        final celebration = keyed('dashboard-first-food-celebration');
        expect(receipt, findsNothing);
        expect(celebration, findsNothing);
        if (!item.standalone && requestedUnit != FoodSearchServingUnit.grams) {
          void expectFullSelectedUnit() {
            final label = find.descendant(
              of: unit,
              matching: find.text(servingLabel),
            );
            expect(label, findsOneWidget);
            expect(
              tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
              isFalse,
            );
            final unitRect = tester.getRect(unit);
            final textRect = tester.getRect(label);
            expect(
              unitRect.top,
              greaterThanOrEqualTo(tester.getRect(amount).bottom),
            );
            expect(unitRect.intersect(textRect).size, textRect.size);
            final arrow = find.descendant(
              of: unit,
              matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
            );
            expect(tester.getRect(arrow).overlaps(textRect), isFalse);
          }

          expectFullSelectedUnit();
          if (capture) {
            tester.view.physicalSize = const Size(320, 568);
            textSize.value = 2.0;
            await tester.pumpAndSettle();
            await tester.ensureVisible(unit);
            await tester.pumpAndSettle();
            expectFullSelectedUnit();
            await record('portion-review-200');
            tester.view.physicalSize = const Size(430, 932);
            textSize.value = 1.0;
            await tester.pumpAndSettle();
          }
        }
        await record('portion-review');
        final save = keyed(
          item.standalone
              ? 'food-log-serving-confirm'
              : 'daily-log-save-meal-action',
        );
        await tester.ensureVisible(save);
        await tester.tap(save);
        // Settling here would skip the 2.45-second celebration.
        for (
          var frame = 0;
          frame < 30 &&
              (receipt.evaluate().isEmpty || celebration.evaluate().isEmpty);
          frame++
        ) {
          await tester.runAsync(
            () async => Future<void>.delayed(Duration.zero),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(receipt, findsOneWidget);
        expect(celebration, findsOneWidget);
        final isWeight = requestedUnit == FoodSearchServingUnit.grams;
        final recordedPortion = isWeight
            ? '50 g'
            : arabic
            ? '2 قطعة · 14.2 غم'
            : '2 pieces · ${item.standalone ? '48' : '14.2'} g';
        expect(
          find.descendant(of: receipt, matching: find.text(recordedPortion)),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 760));
        final burstCard = find.descendant(
          of: celebration,
          matching: find.byType(FirstUseGlassSurface),
        );
        expect(burstCard, findsOneWidget);
        if (capture) {
          final card = tester.getRect(receipt);
          final burst = tester.getRect(burstCard);
          debugPrint(
            'FIRST_SAVE_LAYOUT route=$routeName language=$language '
            'receipt=$card celebration=$burst overlap=${card.overlaps(burst)}',
          );
          await record('first-save');
        }
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(celebration, findsNothing);
        expect(receipt, findsOneWidget);
        expect(
          await preferences.get(firstMealCelebrationPreferenceKey),
          'done',
        );
        await record('after-celebration');

        final logged = await database.select(database.mealItems).getSingle();
        final meal = await database.select(database.meals).getSingle();
        final evidence = MealFoodEvidence.read(logged);
        expect(evidence.isValid, isTrue);
        expect(meal.dayKey, '2026-11-26');
        expect(meal.type, 'lunch');
        expect(logged.foodId, food.id);
        expect(logged.servingSizeSnapshot, 100);
        expect(logged.quantity, closeTo(isWeight ? 50 : 2 * item.grams, 1e-9));
        expect(
          logged.calories,
          closeTo(food.calories * logged.quantity / 100, 1e-9),
        );
        final conversion = evidence.portion?.quantity.evidence.conversion;
        if (isWeight) {
          expect(conversion?.source.ref, isNot(contains(':portion:')));
        } else {
          expect(conversion?.inputAmount, 2);
          expect(conversion?.gramsPerUnit, item.grams);
          expect(
            conversion?.source.ref,
            'usda:${item.fdc}:portion:${item.portion}',
          );
        }
        expect(
          MealItemEvidencePresenter.quantityLabel(
            item: logged,
            languageCode: language,
          ),
          isWeight ? '50 غم' : recordedPortion,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        router.dispose();
        await database.close();
      }
    });
  }
}
