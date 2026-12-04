import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import '../../support/bil_waiting_indicators.dart';
import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';
import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_formatter.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_presentation_localizer.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/features/wellness/presentation/recipe_library_page.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_favorites_repository.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  testWidgets(
    'recipe uses the diary date goal and reflects a changed schedule',
    (tester) async {
      const owner = 'recipe-goal-owner';
      final diaryDate = DateTime(2026, 11, 28);
      final otherDate = DateTime(2026, 11, 29);
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      final repository = RecipeReleaseRepository();
      final changes = StreamController<NutritionGoalSchedule>.broadcast();
      const saturdayGoal = NutritionGoalTarget(
        calories: 500,
        carbsPercent: 40,
        proteinPercent: 40,
        fatPercent: 20,
      );
      const sundayGoal = NutritionGoalTarget(
        calories: 1000,
        carbsPercent: 40,
        proteinPercent: 30,
        fatPercent: 30,
      );
      const fallback = NutritionGoalTarget(
        calories: 2000,
        carbsPercent: 40,
        proteinPercent: 30,
        fatPercent: 30,
      );
      final recipe = (await tester.runAsync(() async {
        final recipes = await repository.loadIndex();
        final recipe = recipes.singleWhere(
          (record) => record.id == 'shakshuka',
        );
        await repository.loadDetail(recipe);
        return recipe;
      }))!;

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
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
          selectedLogDateProvider.overrideWith((_) => otherDate),
          defaultNutritionGoalTargetProvider.overrideWithValue(fallback),
          nutritionGoalScheduleProvider.overrideWith((_) async* {
            yield const NutritionGoalSchedule(
              dayTargets: {
                DateTime.saturday: saturdayGoal,
                DateTime.sunday: sundayGoal,
              },
            );
            yield* changes.stream;
          }),
        ],
      );
      const frame = Key('recipe-goal-evidence-frame');
      final capture = Platform.environment.containsKey(
        'BIL_CLOSURE_CAPTURE_STAGE',
      );
      if (capture) {
        await tester.runAsync(loadVisualEvidenceFont);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      Future<void> settleGoalUpdate(Finder target) async {
        for (
          var attempt = 0;
          attempt < 25 && target.evaluate().isEmpty;
          attempt++
        ) {
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 12));
          });
          await tester.pump(const Duration(milliseconds: 60));
        }
        await tester.pumpAndSettle();
        expect(target, findsOneWidget);
      }

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('en'),
              theme: capture
                  ? visualEvidenceTheme(
                      BilFlagshipTheme.light(),
                      fontFamily: 'RobotoEvidence',
                    )
                  : null,
              builder: (context, child) =>
                  RepaintBoundary(key: frame, child: child!),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: RecipeLibraryPage(
                initialCatalog: [recipe],
                initialRecipeId: recipe.id,
                initialDiaryDate: diaryDate,
                initialDiaryMealType: 'breakfast',
                repository: repository,
                remoteImageDeliveryEnabled: false,
              ),
            ),
          ),
        );
        final expand = find.byKey(const Key('recipe-detail-expand-nutrition'));
        await settleGoalUpdate(expand);
        await tester.ensureVisible(expand);
        await tester.pumpAndSettle();
        await tester.tap(expand);
        final section = find.byKey(const Key('recipe-daily-goal-percentages'));
        await settleGoalUpdate(section);
        Finder ratio(String key, String value) => find.descendant(
          of: find.byKey(ValueKey('recipe-daily-goal-$key')),
          matching: find.text(value),
        );
        expect(
          find.descendant(
            of: section,
            matching: find.text(
              const BilLocaleFormatter('en').shortDate(diaryDate),
            ),
          ),
          findsOneWidget,
        );
        expect(ratio('energy', '45%'), findsOneWidget);
        expect(ratio('carbs', '32%'), findsOneWidget);
        expect(ratio('fat', '103%'), findsOneWidget);
        expect(ratio('protein', '31%'), findsOneWidget);
        if (capture) {
          await tester.ensureVisible(section);
          await settleVisualAssetImages(tester);
          await tester.pumpAndSettle();
          await captureClosureSurface(
            tester,
            find.byKey(frame),
            'recipe-goal-date',
          );
        }

        changes.add(
          const NutritionGoalSchedule(
            dayTargets: {
              DateTime.saturday: NutritionGoalTarget(
                calories: 500,
                carbsPercent: 60,
                proteinPercent: 40,
                fatPercent: 0,
              ),
              DateTime.sunday: sundayGoal,
            },
          ),
        );
        await settleGoalUpdate(ratio('carbs', '21%'));
        expect(ratio('energy', '45%'), findsOneWidget);
        expect(find.byKey(const Key('recipe-daily-goal-fat')), findsNothing);

        changes.add(
          const NutritionGoalSchedule(
            dayTargets: {DateTime.sunday: sundayGoal},
          ),
        );
        await settleGoalUpdate(ratio('energy', '11%'));
        expect(ratio('energy', '11%'), findsOneWidget);
        expect(ratio('fat', '17%'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await changes.close();
        await tester.runAsync(db.close);
      }
    },
  );

  testWidgets(
    'detail future survives resize/theme rebuild without loading flash or lost scroll',
    (tester) async {
      final output = Platform.environment['BIL_RECIPE_DETAIL_CAPTURE_DIR'];
      if (output != null) await tester.runAsync(loadVisualEvidenceFont);
      final capture = GlobalKey();
      Future<void> saveCapture(String name) async {
        if (output == null) return;
        final render =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await Directory(output).create(recursive: true);
            await File(
              '$output/shakshuka-details-$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      final repo = RecipeReleaseRepository();
      final index = (await tester.runAsync(repo.loadIndex))!;
      final recipe = index.singleWhere((entry) => entry.id == 'shakshuka');
      final detail = (await tester.runAsync(() => repo.loadDetail(recipe)))!;
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          verifiedEntitlementOwnerIdProvider.overrideWithValue(
            'synthetic-owner',
          ),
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
      final appearance = ValueNotifier((
        brightness: Brightness.light,
        locale: const Locale('en'),
        scale: 1.0,
      ));
      try {
        tester.view.physicalSize = const Size(420, 870);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          RepaintBoundary(
            key: capture,
            child: UncontrolledProviderScope(
              container: container,
              child: ValueListenableBuilder(
                valueListenable: appearance,
                builder: (_, settings, _) => MaterialApp(
                  debugShowCheckedModeBanner: false,
                  locale: settings.locale,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(settings.scale)),
                    child: child!,
                  ),
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates: const [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  theme: output == null
                      ? ThemeData(brightness: settings.brightness)
                      : visualEvidenceTheme(
                          settings.brightness == Brightness.dark
                              ? BilFlagshipTheme.dark(
                                  isArabic:
                                      settings.locale.languageCode == 'ar',
                                )
                              : BilFlagshipTheme.light(
                                  isArabic:
                                      settings.locale.languageCode == 'ar',
                                ),
                          fontFamily: settings.locale.languageCode == 'ar'
                              ? 'NotoArabicEvidence'
                              : 'RobotoEvidence',
                        ),
                  home: RecipeLibraryPage(
                    initialCatalog: [recipe],
                    repository: repo,
                    initialRecipeId: recipe.id,
                    remoteImageDeliveryEnabled: false,
                  ),
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final builder = find.byWidgetPredicate(
          (w) => w is FutureBuilder<RecipeCatalogDetail>,
        );
        expect(builder, findsOneWidget);
        final future = tester
            .widget<FutureBuilder<RecipeCatalogDetail>>(builder)
            .future;
        await tester.runAsync(() => future!);
        await tester.pump();
        final list = find.byKey(const Key('recipe-detail-content'));
        expect(list, findsOneWidget);
        final scroll = tester.state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        );
        final facts = find.byKey(const Key('recipe-detail-per-serving'));
        await tester.scrollUntilVisible(
          facts,
          160,
          scrollable: find
              .descendant(of: list, matching: find.byType(Scrollable))
              .first,
        );
        final strings = AppLocalizations.of(tester.element(facts));
        final raw = (detail.record['nutrition'] as Map)['perServing'] as Map;
        for (final (id, sourceKey, label, unit) in [
          ('calories', 'kcal', strings.get('calories'), 'kcal'),
          ('protein', 'proteinG', strings.get('protein'), 'g'),
          ('carbs', 'carbohydrateG', strings.text('Carbs'), 'g'),
          ('fat', 'fatG', strings.text('Fat'), 'g'),
        ]) {
          final nutrient = find.byKey(Key('recipe-detail-serving-$id'));
          final sourceValue = raw[sourceKey] as num;
          final amount = strings.number(
            sourceValue,
            decimalDigits: sourceValue == sourceValue.roundToDouble() ? 0 : 1,
          );
          final suffix = FoodPresentationLocalizer.servingUnit(unit, 'en');
          if (id == 'calories') {
            for (final line in [amount, suffix]) {
              expect(
                find.descendant(of: nutrient, matching: find.text(line)),
                findsOneWidget,
              );
            }
            expect(tester.getSize(nutrient), const Size.square(76));
          } else {
            for (final line in [label, '$amount $suffix']) {
              expect(
                find.descendant(of: nutrient, matching: find.text(line)),
                findsOneWidget,
              );
            }
          }
        }
        // Portions retain their gram totals. The macro breakdown separately
        // represents each contributor's share of the three macros' energy.
        for (final (macro, percent) in [
          ('carbs', '28%'),
          ('fat', '45%'),
          ('protein', '27%'),
        ]) {
          final value = find.byKey(Key('recipe-detail-macro-energy-$macro'));
          expect(value, findsOneWidget);
          expect(
            find.descendant(
              of: value,
              matching: find.text(percent, findRichText: true),
              matchRoot: true,
            ),
            findsOneWidget,
          );
        }
        final servings = find.byKey(const Key('recipe-detail-servings-count'));
        final servingCount = (detail.record['serving'] as Map)['count'] as int;
        expect(
          tester.widget<Text>(servings).textSpan!.toPlainText(),
          contains('Servings ${strings.number(servingCount)}'),
        );
        expect(
          find.descendant(of: builder, matching: find.text('Per serving')),
          findsOneWidget,
        );
        scroll.position.jumpTo(100);
        await tester.pump();
        appearance.value = (
          brightness: Brightness.dark,
          locale: const Locale('en'),
          scale: 1.0,
        );
        await tester.pump();
        expect(
          tester.widget<FutureBuilder<RecipeCatalogDetail>>(builder).future,
          same(future),
        );
        expect(
          find.descendant(of: builder, matching: bilWaitingIndicators()),
          findsNothing,
        );
        expect(scroll.position.pixels, 100);
        tester.view.physicalSize = const Size(430, 900);
        tester.view.devicePixelRatio = 1;
        await tester.pump();
        expect(
          tester.widget<FutureBuilder<RecipeCatalogDetail>>(builder).future,
          same(future),
        );
        expect(
          find.descendant(of: builder, matching: bilWaitingIndicators()),
          findsNothing,
        );
        if (output != null) {
          for (final language in ['en', 'ar']) {
            appearance.value = (
              brightness: Brightness.light,
              locale: Locale(language),
              scale: 1.0,
            );
            await tester.pumpAndSettle();
            scroll.position.jumpTo(0);
            await settleVisualAssetImages(tester);
            await tester.pumpAndSettle();
            final factContext = tester.element(facts);
            expect(Localizations.localeOf(factContext).languageCode, language);
            expect(
              Directionality.of(factContext),
              language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            );
            final viewport = tester.getRect(list);
            for (final id in ['calories', 'protein', 'carbs', 'fat']) {
              final fact = find.byKey(Key('recipe-detail-serving-$id'));
              expect(fact, findsOneWidget);
              final bounds = tester.getRect(fact);
              expect(viewport.intersect(bounds).size, bounds.size);
            }
            if (language == 'en') {
              for (final macro in ['carbs', 'fat', 'protein']) {
                final share = find.byKey(
                  Key('recipe-detail-macro-energy-$macro'),
                );
                final bounds = tester.getRect(share);
                expect(viewport.intersect(bounds).size, bounds.size);
              }
              expect(
                find.byKey(const Key('recipe-detail-title')).hitTestable(),
                findsOneWidget,
              );
              expect(
                find
                    .byKey(const Key('recipe-review-and-log-portion'))
                    .hitTestable(),
                findsOneWidget,
              );
              await saveCapture('en-100-macro-color');
            }
            await saveCapture(language);
          }
          final cta = find.byKey(const Key('recipe-review-and-log-portion'));
          final ctaRect = tester.getRect(cta);
          scroll.position.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(scroll.position.pixels, greaterThan(0));
          expect(find.text('الطريقة').hitTestable(), findsOneWidget);
          expect(
            find.text('راجع الوصفة واحفظها').hitTestable(),
            findsOneWidget,
          );
          expect(tester.getRect(cta), ctaRect);
          await saveCapture('ar-scrolled');
          scroll.position.jumpTo(0);
          tester.view.physicalSize = const Size(320, 568);
          const systemInsets = FakeViewPadding(top: 44, bottom: 34);
          tester.view.padding = systemInsets;
          tester.view.viewPadding = systemInsets;
          appearance.value = (
            brightness: Brightness.light,
            locale: const Locale('ar'),
            scale: 2.0,
          );
          await tester.pumpAndSettle();
          expect(scroll.position.pixels, scroll.position.minScrollExtent);
          final hero = find
              .descendant(of: list, matching: find.byType(AspectRatio))
              .first;
          final heroBounds = tester.getRect(hero);
          final back = tester.getRect(
            find.byKey(const Key('recipe-detail-back')),
          );
          final favorite = tester.getRect(
            find.byKey(const Key('recipe-detail-favorite')),
          );
          expect(heroBounds.top, 44);
          expect(heroBounds.size, const Size(320, 200));
          expect(heroBounds.intersect(back).size, back.size);
          expect(heroBounds.intersect(favorite).size, favorite.size);
          expect(back.center.dx, greaterThan(favorite.center.dx));
          expect(tester.getRect(cta).bottom, lessThanOrEqualTo(568 - 34));
          expect(cta.hitTestable(), findsOneWidget);
          expect(MediaQuery.textScalerOf(tester.element(cta)).scale(14), 28);
          await settleVisualAssetImages(tester);
          await tester.pumpAndSettle();
          await saveCapture('ar-200-initial-insets');
          tester.view.resetPadding();
          tester.view.resetViewPadding();
          await tester.pumpAndSettle();
          final headerTitle = find.byKey(const Key('recipe-detail-title'));
          await tester.scrollUntilVisible(
            headerTitle,
            100,
            scrollable: find
                .descendant(of: list, matching: find.byType(Scrollable))
                .first,
          );
          await tester.pumpAndSettle();
          final titleBounds = tester.getRect(headerTitle);
          expect(
            tester.getRect(list).intersect(titleBounds).size,
            titleBounds.size,
          );
          expect(
            tester.renderObject<RenderParagraph>(headerTitle).didExceedMaxLines,
            isFalse,
          );
          await saveCapture('ar-200-title');
          const caloriesKey = Key('recipe-detail-serving-calories');
          final calories = find.byKey(caloriesKey);
          await tester.scrollUntilVisible(
            calories,
            100,
            scrollable: find
                .descendant(of: list, matching: find.byType(Scrollable))
                .first,
          );
          final energyRender = tester.renderObject(calories);
          final energyOffset = RenderAbstractViewport.of(
            energyRender,
          ).getOffsetToReveal(energyRender, 0).offset;
          scroll.position.jumpTo(
            energyOffset
                .clamp(
                  scroll.position.minScrollExtent,
                  scroll.position.maxScrollExtent,
                )
                .toDouble(),
          );
          await tester.pumpAndSettle();
          expect(scroll.position.pixels, greaterThan(0));
          expect(MediaQuery.textScalerOf(tester.element(facts)).scale(14), 28);
          final energyBounds = tester.getRect(calories);
          expect(
            tester.getRect(list).deflate(-.5).intersect(energyBounds).size,
            energyBounds.size,
          );
          expect(cta.hitTestable(), findsOneWidget);
          await saveCapture('ar-200-energy-ring');

          // A dense breakdown can span the viewport at 200%. Capture all
          // three shares together below the previous full ring.
          final carbs = find.byKey(const Key('recipe-detail-serving-carbs'));
          await Scrollable.ensureVisible(tester.element(carbs), alignment: .02);
          await tester.pumpAndSettle();
          final viewport = tester.getRect(list).deflate(-.5);
          for (final id in ['protein', 'carbs', 'fat']) {
            final metric = find.byKey(Key('recipe-detail-serving-$id'));
            final share = find.byKey(Key('recipe-detail-macro-energy-$id'));
            for (final value in [metric, share]) {
              final bounds = tester.getRect(value);
              expect(
                viewport.intersect(bounds).size,
                bounds.size,
                reason:
                    '$id at $bounds; scrolled ${scroll.position.pixels} inside $viewport',
              );
            }
          }
          expect(cta.hitTestable(), findsOneWidget);
          await saveCapture('ar-200');
          expect(tester.takeException(), isNull);
        }
        scroll.position.jumpTo(0);
        await tester.pumpAndSettle();
        final favorite = find.byKey(const Key('recipe-detail-favorite'));
        final favorites = RecipeFavoritesRepository(PreferencesRepository(db));
        await tester.runAsync(() async {
          await tester.tap(favorite);
          expect(await favorites.load(), contains(recipe.id));
        });
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: favorite,
            matching: find.byIcon(Icons.bookmark_rounded),
          ),
          findsOneWidget,
        );
        await tester.runAsync(() async {
          await tester.tap(favorite);
          expect(await favorites.load(), isNot(contains(recipe.id)));
        });
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      } finally {
        tester.view.resetPadding();
        tester.view.resetViewPadding();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        appearance.dispose();
        container.dispose();
        await tester.runAsync(db.close);
      }
    },
  );
}
