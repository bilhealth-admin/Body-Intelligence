import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_summary_widgets.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import 'package:body_intelligence_log/features/settings/premium_meal_features_page.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'daily_log_nutrition_fixtures.dart';
import 'meal_platform_evidence_font.dart';
import '../../visual_closure/closure_surface_capture.dart';

const initialGoal = NutritionGoalTarget(
  calories: 1000,
  carbsPercent: 45,
  proteinPercent: 20,
  fatPercent: 35,
);
const nextGoal = NutritionGoalTarget(
  calories: 600,
  carbsPercent: 50,
  proteinPercent: 20,
  fatPercent: 30,
);
ThemeData theme(String language, bool dark) => mealPlatformEvidenceTheme(
  dark
      ? BilFlagshipTheme.dark(isArabic: language == 'ar')
      : BilFlagshipTheme.light(isArabic: language == 'ar'),
);
void main() {
  setUpAll(loadMealPlatformEvidenceFont);
  for (final language in ['en', 'ar']) {
    for (final dark in [false, true]) {
      for (final width in [320.0, 390.0, 430.0]) {
        for (final scale in [1.0, 2.0]) {
          testWidgets(
            'compact meal macros and goal editor $language dark=$dark $width $scale',
            (tester) async {
              final boundary = GlobalKey();
              var edits = 0;
              await pumpDiaryEvidence(
                tester,
                DailyMealDetailSummary(
                  // These component layout cases explicitly show macro dials;
                  // they do not read page-level persisted display preferences.
                  macroDisplay: const MealMacroDisplay(
                    enabled: true,
                    mode: MealMacroDisplayMode.grams,
                  ),
                  calorieGoal: 2000,
                  meal: null,
                  mealGoal: initialGoal,
                  onEditMealGoal: () => edits++,
                ),
                language: language,
                width: width,
                scale: scale,
                theme: theme(language, dark),
                repaintKey: boundary,
              );
              final macroTotals = find.byKey(
                const Key('daily-meal-detail-macro-totals'),
              );
              final targets = find.byKey(const Key('daily-meal-detail-goal'));
              final macroDials = find.byKey(
                const Key('daily-meal-detail-macros'),
              );
              expect(macroDials, findsOneWidget);
              for (final name in ['carbs', 'fat', 'protein']) {
                final indicator = find.descendant(
                  of: find.byKey(Key('daily-meal-macro-$name')),
                  matching: find.byType(CircularProgressIndicator),
                );
                expect(
                  tester.getSize(indicator).shortestSide,
                  greaterThanOrEqualTo(78),
                );
              }
              final metricSizes = tester
                  .widgetList<NutrientMetric>(
                    find.descendant(
                      of: macroTotals,
                      matching: find.byType(NutrientMetric),
                    ),
                  )
                  .map((widget) => tester.getSize(find.byWidget(widget)))
                  .toList();
              for (final size in metricSizes) {
                expect(size.height, closeTo(metricSizes.first.height, .01));
                expect(size.width, closeTo(metricSizes.first.width, .01));
              }
              expect(find.text('/ 1000'), findsNothing);
              expect(
                find.descendant(of: macroTotals, matching: find.text('0.0')),
                findsNWidgets(3),
              );
              expect(
                find.descendant(
                  of: macroTotals,
                  matching: find.text('Unavailable'),
                ),
                findsNothing,
              );
              expect(
                tester.getRect(macroTotals).top,
                greaterThan(tester.getRect(macroDials).bottom),
              );
              expect(
                tester.getRect(targets).top,
                greaterThan(tester.getRect(macroTotals).bottom),
              );
              expect(
                find.descendant(
                  of: targets,
                  matching: find.textContaining('1000'),
                ),
                findsOneWidget,
              );
              final edit = find.byKey(const Key('daily-meal-edit-goal'));
              await tester.ensureVisible(edit);
              await tester.pumpAndSettle();
              expect(edit.hitTestable(), findsOneWidget);
              expect(
                tester.getSize(edit).shortestSide,
                greaterThanOrEqualTo(48),
              );
              await tester.tap(edit);
              await tester.pump();
              expect(edits, 1);
              expect(
                tester
                    .getRect(
                      find.byKey(
                        Key(
                          language == 'ar'
                              ? 'daily-meal-goal-label'
                              : 'daily-meal-goal-calories',
                        ),
                      ),
                    )
                    .right,
                closeTo(tester.getRect(targets).right, .01),
              );
              expect(
                find.descendant(
                  of: targets,
                  matching: find.textContaining('112.5'),
                ),
                findsNothing,
              );
              expect(
                find.descendant(
                  of: targets,
                  matching: find.textContaining('38.9'),
                ),
                findsNothing,
              );
              if (language == 'ar' && !dark && width == 390 && scale == 1) {
                await captureClosureSurface(
                  tester,
                  find.byKey(boundary),
                  'meal-goals-ar',
                );
              }
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  }
  testWidgets(
    'known zero is not the missing dash; partial evidence remains unknown',
    (tester) async {
      await pumpDiaryEvidence(
        tester,
        DailyMealDetailSummary(
          meal: diaryMeal([
            modernDiaryItem(
              values: const {
                FoodNutrient.calories: 100,
                FoodNutrient.protein: 0,
                FoodNutrient.carbohydrates: 20,
                FoodNutrient.fat: null,
              },
            ),
          ]),
        ),
        theme: theme('en', false),
      );
      final macroTotals = find.byKey(
        const Key('daily-meal-detail-macro-totals'),
      );
      expect(
        find.descendant(of: macroTotals, matching: find.text('0.0')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: macroTotals, matching: find.text('20.0')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: macroTotals, matching: find.text('—')),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'missing meal target does not relabel the daily goal as a meal goal',
    (tester) async {
      await pumpDiaryEvidence(
        tester,
        const DailyMealDetailSummary(
          meal: null,
          calorieGoal: 2000,
          carbsGoal: 250,
          proteinGoal: 100,
          fatGoal: 70,
        ),
        theme: theme('en', false),
      );
      final targets = find.byKey(const Key('daily-meal-detail-goal'));
      expect(
        find.descendant(of: targets, matching: find.textContaining('2000')),
        findsNothing,
      );
      expect(
        find.descendant(of: targets, matching: find.textContaining('250')),
        findsNothing,
      );
      expect(
        find.descendant(of: targets, matching: find.text('— kcal')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('daily-meal-analysis-details')),
        findsNothing,
      );
    },
  );

  group('Optional meal nutrition details', () {
    final meal = diaryMeal([
      modernDiaryItem(
        values: const {
          FoodNutrient.calories: 140,
          FoodNutrient.sodium: 0,
          FoodNutrient.potassium: 50,
          FoodNutrient.magnesium: 12,
        },
      ),
      modernDiaryItem(
        id: 2,
        values: const {
          FoodNutrient.calories: 190,
          FoodNutrient.sodium: 0,
          FoodNutrient.magnesium: 18,
        },
      ),
    ]);

    for (final locale in ['en', 'ar']) {
      testWidgets('paid meal evidence and saved targets in $locale', (
        tester,
      ) async {
        await pumpDiaryEvidence(
          tester,
          DailyMealDetailSummary(meal: meal, mealGoal: initialGoal),
          width: 320,
          scale: 2,
          language: locale,
          theme: theme(locale, false),
        );
        final details = find.byKey(const Key('daily-meal-analysis-details'));
        final sodium = find.byKey(const Key('daily-meal-mineral-sodium'));
        expect(sodium, findsNothing);
        await tester.ensureVisible(details);
        await tester.tap(details);
        await tester.pumpAndSettle();

        final potassium = find.byKey(const Key('daily-meal-mineral-potassium'));
        final magnesium = find.byKey(const Key('daily-meal-mineral-magnesium'));
        expect(tester.widget<NutrientMetric>(sodium).value, 0);
        expect(tester.widget<NutrientMetric>(potassium).value, isNull);
        expect(
          find.descendant(of: potassium, matching: find.text('—')),
          findsOneWidget,
        );
        expect(tester.widget<NutrientMetric>(magnesium).value, 30);
        expect(
          find.descendant(of: magnesium, matching: find.text('30.0')),
          findsOneWidget,
        );
        for (final (name, amount) in [
          ('carbs', initialGoal.carbsGrams),
          ('fat', initialGoal.fatGrams),
          ('protein', initialGoal.proteinGrams),
        ]) {
          final metric = find.byKey(Key('daily-meal-target-$name'));
          expect(tester.widget<NutrientMetric>(metric).value, amount);
        }
        expect(
          find.descendant(
            of: details,
            matching: find.byIcon(Icons.lock_outline_rounded),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Free keeps known values masked and omits unsaved meal goals', (
      tester,
    ) async {
      await pumpDiaryEvidence(
        tester,
        DailyMealDetailSummary(
          meal: meal,
          calorieGoal: 2000,
          carbsGoal: 250,
          fatGoal: 70,
          proteinGoal: 100,
        ),
        subscription: AsyncData(
          SubscriptionState(
            plan: CommercePlan.free,
            entitlements: const {},
            authority: EntitlementAuthority.verifiedServer,
            isPurchasable: false,
            canRestorePurchases: false,
          ),
        ),
      );
      final details = find.byKey(const Key('daily-meal-analysis-details'));
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();

      final magnesium = find.byKey(const Key('daily-meal-mineral-magnesium'));
      expect(
        find.descendant(
          of: magnesium,
          matching: find.byIcon(Icons.lock_outline_rounded),
        ),
        findsOneWidget,
      );
      final maskedValue = find.descendant(
        of: magnesium,
        matching: find.byWidgetPredicate(
          (widget) => widget is Opacity && widget.opacity == 0,
        ),
      );
      expect(maskedValue, findsOneWidget);
      expect(
        find.descendant(of: maskedValue, matching: find.text('30.0')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('daily-meal-target-carbs')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('SQLite meal goal', () {
    late AppDatabase database;
    late NutritionGoalScheduleRepository repository;
    setUp(() async {
      // Bind Drift's executor and stream scheduling outside WidgetTester fake time.
      database = AppDatabase.forTesting(NativeDatabase.memory());
      await database.customSelect('SELECT 1').get();
      repository = NutritionGoalScheduleRepository(
        PreferencesRepository(database),
      );
    });
    tearDown(() => database.close());
    testWidgets(
      'real external SQLite goal save updates the displayed meal target',
      (tester) async {
        await tester.runAsync(
          () => repository.saveMeal('breakfast', initialGoal),
        );
        await pumpDiaryEvidence(
          tester,
          ProviderScope(
            overrides: [
              nutritionGoalScheduleRepositoryProvider.overrideWithValue(
                repository,
              ),
              nutritionGoalScheduleProvider.overrideWith(
                (ref) => repository.watch(),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) => DailyMealDetailSummary(
                meal: null,
                calorieGoal: 2000,
                mealGoal: ref
                    .watch(nutritionGoalScheduleProvider)
                    .value
                    ?.mealTargets['breakfast'],
              ),
            ),
          ),
          theme: theme('en', false),
        );
        for (
          var i = 0;
          i < 50 && find.textContaining('1000').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        final targets = find.byKey(const Key('daily-meal-detail-goal'));
        expect(
          find.descendant(of: targets, matching: find.textContaining('1000')),
          findsOneWidget,
        );
        await tester.runAsync(() => repository.saveMeal('breakfast', nextGoal));
        for (
          var i = 0;
          i < 50 && find.textContaining('600').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(
          find.descendant(of: targets, matching: find.textContaining('600')),
          findsOneWidget,
        );
        expect(find.textContaining('1000'), findsNothing);
        final saved = await tester.runAsync(repository.read);
        expect(saved!.mealTargets['breakfast']!.calories, 600);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });
  for (final language in ['en', 'ar']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Today back edge and separated day arrows $language $scale', (
        tester,
      ) async {
        var back = 0, previous = 0, next = 0;
        final paintKey = GlobalKey();
        await pumpDiaryEvidence(
          tester,
          DiaryDateNavigator(
            date: DateUtils.dateOnly(DateTime.now()),
            arabic: language == 'ar',
            todayHeader: true,
            onBack: () => back++,
            onPrevious: () => previous++,
            onNext: () => next++,
            onPick: () {},
          ),
          language: language,
          width: 320,
          scale: scale,
          theme: theme(language, false),
          repaintKey: paintKey,
        );
        final title = find.text(language == 'ar' ? 'اليوم' : 'Today');
        expect(title, findsOneWidget);
        final style = tester.widget<Text>(title).style!;
        expect(style.fontWeight, FontWeight.w800);
        expect(
          style.color,
          Theme.of(tester.element(title)).colorScheme.onSurface,
        );
        await captureClosureSurface(
          tester,
          find.byKey(paintKey),
          'today-title-$language-${scale.round()}x',
        );
        final b = find.byKey(const Key('daily-log-back'));
        final p = find.byKey(const Key('daily-log-previous'));
        final n = find.byKey(const Key('daily-log-next'));
        final rect = tester.getRect(
          find.byKey(const Key('daily-log-date-bar')),
        );
        final br = tester.getRect(b);
        expect(
          language == 'ar'
              ? (rect.right - br.right).abs()
              : (br.left - rect.left).abs(),
          lessThan(1),
        );
        final previousRect = tester.getRect(p);
        final nextRect = tester.getRect(n);
        final gap = language == 'ar'
            ? previousRect.left - nextRect.right
            : nextRect.left - previousRect.right;
        // Compact glyphs keep their independent 48-point touch targets.
        expect(gap, greaterThanOrEqualTo(8));
        for (final button in [b, p, n]) {
          expect(button.hitTestable(), findsOneWidget);
          expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          final arrow =
              tester.widget<IconButton>(button).icon as BilCrystalArrow;
          expect(arrow.extent, button == b ? 40 : 32);
          await tester.tap(button);
          await tester.pump();
        }
        expect([back, previous, next], [1, 1, 1]);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
