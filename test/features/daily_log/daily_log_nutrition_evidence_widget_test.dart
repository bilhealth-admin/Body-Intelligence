import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_meals_list.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_summary_widgets.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import 'package:body_intelligence_log/features/settings/premium_meal_features_page.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../nutrition/food_basis_fixtures.dart';
import 'daily_log_nutrition_fixtures.dart';

DailyLogSnapshot _snapshot(List<MealWithItems> meals) => DailyLogSnapshot(
  arabic: false,
  meals: meals,
  water: const [],
  calorieGoal: 2000,
  carbsGoal: 250,
  proteinGoal: 100,
  fatGoal: 70,
);

DailyMealDetailItems _detail(MealWithItems meal) => DailyMealDetailItems(
  meal: meal,
  showFoodTimestamps: false,
  onEdit: (_, _) async {},
  onActions: (_, _) async {},
);

void main() {
  for (final language in ['en', 'ar']) {
    for (final brightness in Brightness.values) {
      testWidgets(
        '$language $brightness calorie-only keeps 1905 and unknown macros at 200%',
        (tester) async {
          final meal = diaryMeal([calorieOnlyDiaryItem()]);
          await pumpDiaryEvidence(
            tester,
            _snapshot([meal]),
            language: language,
            brightness: brightness,
            scale: 2,
            width: 320,
          );
          expect(
            diaryText(tester, 'daily-summary-calories-value'),
            contains('1905'),
          );
          for (final macro in {
            'carbs': 250,
            'protein': 100,
            'fat': 70,
          }.entries) {
            expect(
              diaryText(tester, 'daily-summary-${macro.key}-grams'),
              language == 'ar'
                  ? '— / ${macro.value} \u2068جم\u2069'
                  : '— / ${macro.value} g',
            );
            expect(
              tester
                  .widget<Semantics>(
                    find.byKey(Key('daily-summary-${macro.key}-percent')),
                  )
                  .properties
                  .value,
              '—',
            );
          }
          for (final macro in ['carbs', 'protein', 'fat']) {
            expect(
              tester
                  .widget<Text>(find.byKey(Key('daily-summary-$macro-grams')))
                  .textDirection,
              TextDirection.ltr,
            );
          }
        },
      );
    }
  }

  testWidgets(
    'one unknown row makes a partial total and remaining unavailable',
    (tester) async {
      final known = modernDiaryItem();
      final unknown = modernDiaryItem(id: 2, values: const {});
      await pumpDiaryEvidence(
        tester,
        _snapshot([
          diaryMeal([known, unknown]),
        ]),
      );
      expect(
        diaryText(tester, 'daily-summary-calories-value'),
        startsWith('—'),
      );
      expect(diaryText(tester, 'daily-summary-calories-status'), 'Unavailable');
      expect(diaryText(tester, 'daily-summary-protein-grams'), '— / 100 g');
      expect(diaryText(tester, 'daily-summary-protein-status'), 'Unavailable');
      expect(_macroBar('protein'), findsNothing);
      expect(
        diaryText(tester, 'daily-summary-calories-value'),
        isNot(contains('123')),
      );
    },
  );

  testWidgets('Today shows remaining, over, and no target from known grams', (
    tester,
  ) async {
    final snapshot = _macroGoalExample();
    await pumpDiaryEvidence(tester, snapshot);

    expect(diaryText(tester, 'daily-summary-carbs-grams'), '60 g / 100');
    expect(_macroHint(tester, 'carbs'), '40 g remaining');
    expect(
      tester.widget<LinearProgressIndicator>(_macroBar('carbs')).value,
      .6,
    );
    expect(diaryText(tester, 'daily-summary-fat-grams'), '110 g / 100');
    expect(_macroHint(tester, 'fat'), '10 g over');
    expect(tester.widget<LinearProgressIndicator>(_macroBar('fat')).value, 1);
    expect(
      tester
          .widget<Semantics>(find.byKey(const Key('daily-summary-fat-percent')))
          .properties
          .value,
      '110%',
    );
    expect(diaryText(tester, 'daily-summary-protein-grams'), '50 g');
    expect(diaryText(tester, 'daily-summary-protein-status'), 'No goal');
    expect(_macroBar('protein'), findsNothing);

    await tester.tap(find.byKey(const Key('daily-summary-carbs-grams')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Goal − Consumed'), findsOneWidget);
    expect(find.textContaining('Consumed 60 g'), findsOneWidget);
    expect(find.textContaining('Goal 100 g'), findsOneWidget);
  });

  testWidgets('Today switches macro energy, eaten grams, and grams left', (
    tester,
  ) async {
    await pumpDiaryEvidence(tester, _macroGoalExample());

    await _rotateMacroMode(tester);
    expect(
      find.byKey(const Key('daily-summary-macro-mode-left')),
      findsOneWidget,
    );
    await _rotateMacroMode(tester);
    expect(
      find.byKey(const Key('daily-summary-macro-mode-percent')),
      findsOneWidget,
    );
    for (final expected in {
      'carbs': '17%',
      'fat': '69%',
      'protein': '14%',
    }.entries) {
      expect(
        diaryText(tester, 'daily-summary-${expected.key}-energy-share'),
        expected.value,
      );
      expect(_macroBar(expected.key), findsNothing);
    }
    expect(find.byKey(const Key('daily-summary-carbs-grams')), findsNothing);
    final segments = tester
        .widgetList<Expanded>(
          find.descendant(
            of: _macroEnergyTrack,
            matching: find.byType(Expanded),
          ),
        )
        .toList();
    expect(segments.map((segment) => segment.flex), [1678, 6923, 1399]);
    expect(segments.map((segment) => (segment.child as ColoredBox).color), [
      const Color(0xFF0A8F88),
      const Color(0xFF6F1096),
      const Color(0xFFC56A00),
    ]);

    await _rotateMacroMode(tester);
    expect(
      find.byKey(const Key('daily-summary-macro-mode-grams')),
      findsOneWidget,
    );
    expect(diaryText(tester, 'daily-summary-carbs-grams'), '60 g / 100');
    expect(_macroEnergyTrack, findsNothing);
    expect(
      tester.widget<LinearProgressIndicator>(_macroBar('carbs')).value,
      .6,
    );
    expect(
      find.byKey(const Key('daily-summary-carbs-energy-share')),
      findsNothing,
    );

    await _selectMacroMode(tester, 'left');
    expect(diaryText(tester, 'daily-summary-carbs-left'), '40 g');
    expect(diaryText(tester, 'daily-summary-carbs-status'), 'remaining');
    expect(
      tester.widget<LinearProgressIndicator>(_macroBar('carbs')).value,
      .6,
    );
    expect(diaryText(tester, 'daily-summary-fat-left'), '10 g');
    expect(diaryText(tester, 'daily-summary-fat-status'), 'over');
    expect(tester.widget<LinearProgressIndicator>(_macroBar('fat')).value, 1);
    expect(diaryText(tester, 'daily-summary-protein-left'), '—');
    expect(diaryText(tester, 'daily-summary-protein-status'), 'No goal');
    expect(_macroBar('protein'), findsNothing);
  });

  testWidgets('empty diary has a neutral energy track and three zero values', (
    tester,
  ) async {
    await pumpDiaryEvidence(tester, _snapshot([]));
    await _selectMacroMode(tester, 'percent');
    for (final macro in ['carbs', 'fat', 'protein']) {
      expect(diaryText(tester, 'daily-summary-$macro-energy-share'), '0%');
    }
    expect(_macroEnergyTrack, findsOneWidget);
    expect(
      find.descendant(of: _macroEnergyTrack, matching: find.byType(Expanded)),
      findsNothing,
    );
  });

  testWidgets('RTL at 200% leaves partial macro energy shares unavailable', (
    tester,
  ) async {
    final meal = diaryMeal([
      modernDiaryItem(
        basisGrams: 240,
        values: const {FoodNutrient.carbohydrates: 60, FoodNutrient.fat: 110},
      ),
    ]);
    await pumpDiaryEvidence(
      tester,
      _snapshot([meal]),
      language: 'ar',
      scale: 2,
      width: 320,
    );
    await _selectMacroMode(tester, 'percent');

    for (final macro in ['carbs', 'fat', 'protein']) {
      expect(diaryText(tester, 'daily-summary-$macro-energy-share'), '—');
    }
    expect(_macroEnergyTrack, findsNothing);
    await _selectMacroMode(tester, 'left');
    expect(diaryText(tester, 'daily-summary-protein-left'), '—');
    expect(_macroBar('protein'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('checking nutrition access hides amounts and calculation help', (
    tester,
  ) async {
    await pumpDiaryEvidence(
      tester,
      _macroGoalExample(),
      subscription: const AsyncLoading(),
    );
    expect(
      find.byKey(const Key('premium-nutrition-checking')),
      findsNWidgets(3),
    );
    expect(find.bySemanticsLabel('40 g remaining'), findsNothing);
    expect(find.bySemanticsLabel('10 g over'), findsNothing);
    final details = find
        .ancestor(
          of: find.byKey(const Key('daily-summary-carbs-grams')),
          matching: find.byType(Tooltip),
        )
        .first;
    expect(TooltipVisibility.of(tester.element(details)), isFalse);

    expect(_macroModeToggle, findsNothing);
    expect(
      find.byKey(const Key('daily-summary-carbs-energy-share')),
      findsNothing,
    );
  });

  testWidgets('verified Free keeps the macro upgrade without a mode toggle', (
    tester,
  ) async {
    await pumpDiaryEvidence(
      tester,
      _macroGoalExample(),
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
    expect(_macroModeToggle, findsNothing);
    final upgrades = find.byKey(const Key('premium-nutrition-glass'));
    expect(upgrades, findsNWidgets(3));
    expect(tester.widget<InkWell>(upgrades.first).onTap, isNotNull);
    expect(find.bySemanticsLabel('40 g remaining'), findsNothing);
  });

  testWidgets(
    'unavailable nutrition access keeps retry without a mode toggle',
    (tester) async {
      await pumpDiaryEvidence(
        tester,
        _macroGoalExample(),
        subscription: AsyncError(StateError('offline'), StackTrace.empty),
      );
      expect(_macroModeToggle, findsNothing);
      final retries = find.byKey(
        const Key('premium-nutrition-entitlement-retry'),
      );
      expect(retries, findsNWidgets(3));
      expect(tester.widget<InkWell>(retries.first).onTap, isNotNull);
      expect(find.bySemanticsLabel('40 g remaining'), findsNothing);
    },
  );

  testWidgets(
    'the meal detail ring and macro dials do not invent unknown nutrients',
    (tester) async {
      await pumpDiaryEvidence(
        tester,
        DailyMealDetailSummary(
          // This component scene exercises visible macro dials explicitly.
          // Unset/disabled preference behavior is covered by the page suite.
          macroDisplay: const MealMacroDisplay(
            enabled: true,
            mode: MealMacroDisplayMode.grams,
          ),
          meal: diaryMeal([calorieOnlyDiaryItem()]),
          calorieGoal: 2000,
          carbsGoal: 250,
          proteinGoal: 100,
          fatGoal: 70,
        ),
      );
      final ring = tester.widget<DailyLogCalorieMacroRing>(
        find.byType(DailyLogCalorieMacroRing),
      );
      expect(ring.calories, 1905);
      expect(ring.carbs, isNull);
      expect(ring.protein, isNull);
      expect(ring.fat, isNull);
      final dials = find.byKey(const Key('daily-meal-detail-macros'));
      expect(
        find.descendant(of: dials, matching: find.text('—')),
        findsNWidgets(3),
      );
      expect(
        find.descendant(of: dials, matching: find.text('0 g')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'meal cards show unavailable total and percentages for missing rows',
    (tester) async {
      final meal = diaryMeal([modernDiaryItem(values: const {})]);
      await pumpDiaryEvidence(
        tester,
        DailyMealsList(
          arabic: false,
          meals: AsyncData([meal]),
          showEmptyMealSlots: false,
          mealMacroDisplay: const MealMacroDisplay(
            enabled: true,
            mode: MealMacroDisplayMode.grams,
          ),
          onAdd: (_) {},
          onEdit: (_, _) async {},
          onActions: (_, _) async {},
        ),
      );
      expect(diaryText(tester, 'daily-meal-totals-breakfast'), startsWith('—'));
      final macros = find.byKey(const Key('daily-meal-macros-breakfast'));
      for (final label in ['Carbohydrates · g', 'Protein · g', 'Fat · g']) {
        expect(
          find.descendant(of: macros, matching: find.text(label)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: macros, matching: find.text('—')),
        findsNWidgets(3),
      );
      expect(
        find.descendant(of: macros, matching: find.text('0')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'modern row names and nutrient values come from the immutable item',
    (tester) async {
      final item = modernDiaryItem();
      final changed = basisFood().copyWith(
        name: 'New catalog name',
        protein: 99,
      );
      await pumpDiaryEvidence(
        tester,
        _detail(diaryMeal([item], foods: {item.foodId: changed})),
      );
      expect(find.text('Cooked food'), findsOneWidget);
      expect(find.text('New catalog name'), findsNothing);
      expect(diaryText(tester, 'daily-food-insights-1'), contains('P 10 g'));
    },
  );

  testWidgets('a valid immutable name survives a missing catalog row', (
    tester,
  ) async {
    await pumpDiaryEvidence(tester, _detail(diaryMeal([modernDiaryItem()])));
    expect(find.text('Cooked food'), findsOneWidget);
    expect(find.text('Historical food'), findsNothing);
  });

  testWidgets('a malformed snapshot hides catalog name and misleading zeros', (
    tester,
  ) async {
    final item = modernDiaryItem(
      values: const {},
    ).copyWith(foodEvidenceJson: const Value('{invalid'));
    await pumpDiaryEvidence(
      tester,
      _detail(diaryMeal([item], foods: {item.foodId: basisFood()})),
    );
    expect(find.text('Historical food'), findsOneWidget);
    expect(find.text('Cooked food'), findsNothing);
    expect(diaryText(tester, 'daily-food-insights-1'), 'C —  P —  F —');
    final row = find.byKey(const Key('daily-food-row-1'));
    expect(find.descendant(of: row, matching: find.text('0')), findsNothing);
    expect(find.descendant(of: row, matching: find.text('—')), findsOneWidget);
  });

  testWidgets(
    'owner mismatch makes a fixed snapshot unavailable in totals and row',
    (tester) async {
      final item = modernDiaryItem(
        kind: CoachFoodSourceKind.userFixed,
        ownerKey: 'owner-a',
      );
      final meal = diaryMeal(
        [item],
        foods: {item.foodId: basisFood()},
        ownerKey: 'owner-b',
      );
      await pumpDiaryEvidence(
        tester,
        Column(
          children: [
            _snapshot([meal]),
            _detail(meal),
          ],
        ),
      );
      expect(
        diaryText(tester, 'daily-summary-calories-value'),
        startsWith('—'),
      );
      expect(diaryText(tester, 'daily-food-insights-1'), 'C —  P —  F —');
      expect(find.text('Cooked food'), findsNothing);
    },
  );

  testWidgets('a missing modern envelope is unavailable in the real row', (
    tester,
  ) async {
    final item = modernDiaryItem(
      values: const {},
    ).copyWith(foodEvidenceJson: const Value(null));
    final meal = diaryMeal([item], foods: {item.foodId: basisFood()});
    await pumpDiaryEvidence(
      tester,
      Column(
        children: [
          _snapshot([meal]),
          _detail(meal),
        ],
      ),
    );
    expect(diaryText(tester, 'daily-summary-calories-value'), startsWith('—'));
    expect(diaryText(tester, 'daily-food-insights-1'), 'C —  P —  F —');
    expect(find.text('Cooked food'), findsNothing);
  });

  testWidgets('explicit modern known zeros stay visible zeros', (tester) async {
    final item = modernDiaryItem(
      values: const {
        FoodNutrient.calories: 0,
        FoodNutrient.carbohydrates: 0,
        FoodNutrient.protein: 0,
        FoodNutrient.fat: 0,
      },
    );
    await pumpDiaryEvidence(
      tester,
      _snapshot([
        diaryMeal([item]),
      ]),
    );
    expect(diaryText(tester, 'daily-summary-calories-value'), startsWith('0 '));
    for (final macro in {'carbs': 250, 'protein': 100, 'fat': 70}.entries) {
      expect(
        diaryText(tester, 'daily-summary-${macro.key}-grams'),
        '0 g / ${macro.value}',
      );
      expect(_macroHint(tester, macro.key), '${macro.value} g remaining');
      expect(
        tester
            .widget<Semantics>(
              find.byKey(Key('daily-summary-${macro.key}-percent')),
            )
            .properties
            .value,
        '0%',
      );
    }
  });

  testWidgets(
    'net carbohydrate rows need both carbohydrate and fiber evidence',
    (tester) async {
      final item = modernDiaryItem(values: const {FoodNutrient.fiber: 2});
      final meal = diaryMeal([item]);
      await pumpDiaryEvidence(
        tester,
        DailyMealDetailItems(
          meal: meal,
          useNetCarbs: true,
          showFoodTimestamps: false,
          onEdit: (_, _) async {},
          onActions: (_, _) async {},
        ),
      );
      expect(diaryText(tester, 'daily-food-insights-1'), 'NC —  P —  F —');
    },
  );
}

DailyLogSnapshot _macroGoalExample() => DailyLogSnapshot(
  arabic: false,
  meals: [
    diaryMeal([diaryMacroGoalItem()]),
  ],
  water: const [],
  calorieGoal: 2000,
  carbsGoal: 100,
  fatGoal: 100,
);

Finder get _macroEnergyTrack =>
    find.byKey(const Key('daily-summary-macro-energy-track'));

String? _macroHint(WidgetTester tester, String nutrient) => tester
    .widget<Semantics>(find.byKey(Key('daily-summary-$nutrient-percent')))
    .properties
    .hint;

Finder _macroBar(String nutrient) => find.descendant(
  of: find.byKey(Key('daily-summary-$nutrient-percent')),
  matching: find.byType(LinearProgressIndicator),
);

Finder get _macroModeToggle =>
    find.byKey(const Key('daily-summary-macro-mode-toggle'));

Future<void> _rotateMacroMode(WidgetTester tester) async {
  await tester.ensureVisible(_macroModeToggle);
  await tester.tap(_macroModeToggle);
  await tester.pumpAndSettle();
}

Future<void> _selectMacroMode(WidgetTester tester, String mode) async {
  final state = find.byKey(Key('daily-summary-macro-mode-$mode'));
  for (var attempt = 0; attempt < 2 && state.evaluate().isEmpty; attempt++) {
    await _rotateMacroMode(tester);
  }
  expect(state, findsOneWidget);
}
