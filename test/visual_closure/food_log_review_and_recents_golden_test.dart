import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart'
    show FoodNutrient;
import 'package:body_intelligence_log/features/nutrition/presentation/food_serving_nutrition_preview.dart';
import 'package:body_intelligence_log/features/nutrition/services/active_mobile_catalog_resolver.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/shared/widgets/bil_striped_progress.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_evidence_font.dart';

final _selectedDay = DateTime(2026, 12, 3);
const _goal = NutritionGoalTarget(
  calories: 2000,
  carbsPercent: 45,
  proteinPercent: 25,
  fatPercent: 30,
);

void main() {
  setUpAll(loadVisualEvidenceFont);

  testWidgets('populated BIL Add Food serving review on the phone', (
    tester,
  ) async {
    final fixture = await _mount(tester, dark: false, seedPair: true);
    try {
      final row = _rowReview(fixture.recents.last);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await _waitFor(
        tester,
        find.byKey(const Key('food-log-serving-quantity-field')),
      );
      await tester.pumpAndSettle();

      final quantity = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('food-log-serving-quantity-field')),
          matching: find.byType(TextField),
        ),
      );
      expect(double.tryParse(quantity.controller!.text), 125);

      final previewFinder = find.byType(FoodServingNutritionPreview);
      final preview = tester.widget<FoodServingNutritionPreview>(previewFinder);
      expect(preview.nutrients[TrackedNutrient.calories], 181);
      expect(preview.nutrients[TrackedNutrient.protein], 31);
      expect(preview.nutrients[TrackedNutrient.carbohydrates], 3);
      expect(preview.nutrients[TrackedNutrient.fat], 5);
      expect(preview.goal?.calories, _goal.calories);
      expect(preview.goal?.proteinGrams, _goal.proteinGrams);
      final energy = find.byKey(const Key('serving-preview-energy'));
      final goals = find.byKey(const Key('serving-preview-daily-goals'));
      expect(
        tester.getTopLeft(energy).dy,
        lessThan(tester.getTopLeft(goals).dy),
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('serving-preview-calories')))
            .data,
        '181 kcal',
      );
      for (final amount in ['31 g', '3 g', '5 g']) {
        expect(
          find.descendant(of: energy, matching: find.text(amount)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: goals, matching: find.textContaining('Daily goal')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: goals, matching: find.text('24.8%')),
        findsOneWidget,
      );

      await settleVisualAssetImages(tester);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Overlay).first,
        matchesGoldenFile('goldens/food_log_add_food_en_light_phone.png'),
      );

      final facts = find.byKey(const Key('serving-preview-nutrition-facts'));
      await tester.ensureVisible(facts);
      await tester.pumpAndSettle();
      await tester.tap(facts);
      await tester.pumpAndSettle();
      final sodium = find.text('Sodium · 221 mg');
      expect(sodium, findsOneWidget);
      await tester.ensureVisible(sodium);
      await tester.pumpAndSettle();
      expect(sodium.hitTestable(), findsOneWidget);

      final paired = find.byKey(
        ValueKey('food-log-serving-pair-${fixture.recents.first.id}'),
      );
      await tester.ensureVisible(paired);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(paired).value, isFalse);
      expect(
        find.descendant(of: paired, matching: find.text('Brown Rice')),
        findsOneWidget,
      );
      expect(
        (await tester.runAsync(
          () => MealRepository(
            fixture.database,
          ).watchMealsForDate(_selectedDay).first,
        ))!,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('BIL Recently logged third row confirmation on the phone', (
    tester,
  ) async {
    final fixture = await _mount(tester, dark: true);
    try {
      final foods = fixture.recents;
      expect(foods.map((food) => food.name), [
        'Brown Rice',
        'Cucumber',
        'Chicken Breast',
      ]);
      expect(find.text('Recent foods'), findsOneWidget);
      final rows = foods.map(_row).toList();
      final third = foods.last;
      final add = find.byKey(Key('food-log-add-${third.id}'));
      final check = find.byKey(Key('food-log-saved-${third.id}'));
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();

      List<double> positions() =>
          rows.map((row) => tester.getTopLeft(row).dy).toList();
      final before = positions();
      expect(before.first, lessThan(before[1]));
      expect(before[1], lessThan(before.last));

      await tester.tap(add);
      await _waitFor(tester, check);
      await tester.pump(const Duration(milliseconds: 430));
      expect(find.descendant(of: rows.last, matching: check), findsOneWidget);
      expect(tester.widget<Semantics>(check).properties.liveRegion, isTrue);
      expect(positions(), before);
      expect(find.byType(SnackBar), findsNothing);

      final highProtein = _scopedKey(
        rows.last,
        'food-log-serving-badge-highProtein',
      );
      expect(highProtein, findsOneWidget);
      expect(
        find.descendant(of: highProtein, matching: find.textContaining('31 g')),
        findsOneWidget,
      );
      expect(
        _scopedKey(rows.last, 'food-log-serving-badge-lowSaturatedFat'),
        findsNothing,
      );
      for (final tone in _macroTones) {
        expect(
          _scopedKey(rows.last, 'food-log-inline-macro-${tone.name}'),
          findsNothing,
        );
      }

      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Overlay).first,
        matchesGoldenFile(
          'goldens/food_log_recent_third_confirmed_en_dark_phone.png',
        ),
      );

      await tester.pump(const Duration(milliseconds: 940));
      await tester.pump(const Duration(milliseconds: 200));
      expect(check, findsNothing);
      expect(add, findsOneWidget);
      expect(highProtein, findsNothing);
      expect(positions(), before);
      final saved = (await tester.runAsync(
        () => fixture.database.select(fixture.database.mealItems).get(),
      ))!.single;
      expect(saved.foodId, third.id);
      expect(saved.quantity, 125);
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('BIL Recently logged neutral food shows a single macro row', (
    tester,
  ) async {
    final fixture = await _mount(
      tester,
      dark: true,
      firstFood: _FirstFood.apple,
    );
    try {
      final neutral = fixture.recents.first;
      expect(neutral.name, 'Medium Apple');
      expect(find.text('Recent foods'), findsOneWidget);
      final row = _row(neutral);
      final add = find.byKey(Key('food-log-add-${neutral.id}'));
      final check = find.byKey(Key('food-log-saved-${neutral.id}'));
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await _waitFor(tester, check);
      await tester.pump(const Duration(milliseconds: 430));

      expect(
        _scopedKey(row, 'food-log-serving-badge-highProtein'),
        findsNothing,
      );
      expect(
        _scopedKey(row, 'food-log-serving-badge-lowSaturatedFat'),
        findsNothing,
      );
      expect(find.byType(SnackBar), findsNothing);

      final chipBounds = <Rect>[];
      for (final (tone, label) in [
        (BilProgressTone.protein, 'Protein 0.5 g'),
        (BilProgressTone.carbs, 'Carbs 25 g'),
        (BilProgressTone.fat, 'Fat 0.3 g'),
      ]) {
        final chip = _scopedKey(row, 'food-log-inline-macro-${tone.name}');
        expect(chip.hitTestable(), findsOneWidget);
        chipBounds.add(tester.getRect(chip));
        final decoration =
            tester.widget<DecoratedBox>(chip).decoration as BoxDecoration;
        final accent = BilProgressPalette.color(tone, Brightness.dark);
        expect(
          (decoration.border! as Border).top.color,
          accent.withValues(alpha: .55),
        );
        final text = tester.widget<Text>(
          find.descendant(of: chip, matching: find.text(label)),
        );
        final foreground = text.style!.color!.computeLuminance();
        final fill = decoration.color!.computeLuminance();
        expect((foreground + .05) / (fill + .05), greaterThanOrEqualTo(4.5));
      }
      final tileBounds = tester.getRect(row);
      expect(chipBounds.first.left - tileBounds.left, greaterThanOrEqualTo(14));
      expect(
        tileBounds.right - chipBounds.last.right,
        greaterThanOrEqualTo(14),
      );
      for (var i = 1; i < chipBounds.length; i++) {
        expect(
          chipBounds[i].center.dy,
          closeTo(chipBounds.first.center.dy, .01),
        );
        expect(chipBounds[i].left, greaterThan(chipBounds[i - 1].right));
      }

      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Overlay).first,
        matchesGoldenFile(
          'goldens/food_log_recent_neutral_confirmed_en_dark_phone.png',
        ),
      );
      final saved = (await tester.runAsync(
        () => fixture.database.select(fixture.database.mealItems).get(),
      ))!.single;
      expect(saved.foodId, neutral.id);
      expect(saved.quantity, 182);
      expect(
        MealFoodEvidence.read(saved).fullValue(FoodNutrient.saturatedFat),
        isNull,
      );
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('reviewed rice shows only the scaled low saturated fat callout', (
    tester,
  ) async {
    final fixture = await _mount(
      tester,
      dark: true,
      firstFood: _FirstFood.whiteRice,
    );
    try {
      final rice = fixture.recents.first;
      final row = _row(rice);
      final review = _rowReview(rice);
      await tester.ensureVisible(review);
      final originalTop = tester.getTopLeft(row).dy;
      await tester.tap(review);
      await tester.pumpAndSettle();
      final quantity = find.descendant(
        of: find.byKey(const Key('food-log-serving-quantity-field')),
        matching: find.byType(TextField),
      );
      final preview = find.byType(FoodServingNutritionPreview);
      double? reviewedCalories() => tester
          .widget<FoodServingNutritionPreview>(preview)
          .nutrients[TrackedNutrient.calories];
      expect(reviewedCalories(), 204);
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '316');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      expect(reviewedCalories(), 408);
      final confirm = find.byKey(const Key('food-log-serving-confirm'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await _waitFor(tester, _scopedKey(row, 'food-log-saved-${rice.id}'));
      await tester.pump(const Duration(milliseconds: 430));
      expect(tester.getTopLeft(row).dy, originalTop);
      expect(find.byKey(const Key('saved-meal-confirmation')), findsNothing);

      final lowSatFat = _scopedKey(
        row,
        'food-log-serving-badge-lowSaturatedFat',
      );
      expect(lowSatFat, findsOneWidget);
      expect(
        _scopedKey(row, 'food-log-serving-badge-highProtein'),
        findsNothing,
      );
      expect(
        find.descendant(
          of: lowSatFat,
          matching: find.text('Low saturated fat · 0.2 g'),
        ),
        findsOneWidget,
      );
      final icon = tester.widget<Icon>(
        find.descendant(
          of: lowSatFat,
          matching: find.byIcon(Icons.water_drop_outlined),
        ),
      );
      expect(
        icon.color,
        BilProgressPalette.color(BilProgressTone.fat, Brightness.dark),
      );
      for (final tone in _macroTones) {
        expect(
          _scopedKey(row, 'food-log-inline-macro-${tone.name}'),
          findsNothing,
        );
      }
      expect(find.byType(SnackBar), findsNothing);
      final saved = (await tester.runAsync(
        () => fixture.database.select(fixture.database.mealItems).get(),
      ))!.single;
      expect(saved.foodId, rice.id);
      expect(saved.quantity, 316);
      final evidence = MealFoodEvidence.read(saved);
      expect(evidence.value(TrackedNutrient.calories), 408);
      expect(evidence.value(TrackedNutrient.carbohydrates), 90);
      expect(evidence.value(TrackedNutrient.protein), closeTo(8.4, .00001));
      expect(evidence.value(TrackedNutrient.fat), closeTo(.8, .00001));
      expect(
        evidence.fullValue(FoodNutrient.saturatedFat),
        closeTo(.2, .00001),
      );
    } finally {
      await _unmount(tester);
    }
  });
}

enum _FirstFood { brownRice, apple, whiteRice }

const _macroTones = [
  BilProgressTone.protein,
  BilProgressTone.carbs,
  BilProgressTone.fat,
];

Finder _scopedKey(Finder parent, String key) =>
    find.descendant(of: parent, matching: find.byKey(Key(key)));

Finder _row(Food food) => find.byKey(Key('food-log-food-${food.id}'));

Finder _rowReview(Food food) => find.byKey(Key('food-log-review-${food.id}'));

Future<void> _waitFor(WidgetTester tester, Finder target) async {
  for (var tick = 0; tick < 40 && target.evaluate().isEmpty; tick++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(target, findsOneWidget);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

Future<({AppDatabase database, List<Food> recents})> _mount(
  WidgetTester tester, {
  required bool dark,
  bool seedPair = false,
  _FirstFood firstFood = _FirstFood.brownRice,
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final database = AppDatabase.forTesting(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
    localOwnerId: 'visual-food-log-owner',
  );
  addTearDown(database.close);
  final foods = FoodRepository(database);
  final meals = MealRepository(database);

  final recents = (await tester.runAsync(() async {
    final brownRice = await foods.addFood(
      name: 'Brown Rice',
      category: 'Grains',
      servingSize: 100,
      servingUnit: 'g',
      calories: 123,
      protein: 2.7,
      carbs: 25.6,
      fats: 1,
    );
    final cucumber = await foods.addFood(
      name: 'Cucumber',
      category: 'Vegetables',
      servingSize: 75,
      servingUnit: 'g',
      calories: 11,
      protein: .5,
      carbs: 2.7,
      fats: .1,
    );
    final chicken = await foods.addFood(
      name: 'Chicken Breast',
      category: 'Poultry',
      servingSize: 125,
      servingUnit: 'g',
      calories: 181,
      protein: 31,
      carbs: 3,
      fats: 5,
      sodium: 221,
      potassium: 340,
    );
    if (seedPair) {
      for (final day in [DateTime(2026, 12, 1), DateTime(2026, 12, 2)]) {
        for (final id in [brownRice, chicken]) {
          await meals.addReviewedFoodAtomically(
            date: day,
            mealType: 'breakfast',
            foodId: id,
            quantity: 100,
            quantityInGrams: true,
          );
        }
      }
    }
    final firstRecent = switch (firstFood) {
      _FirstFood.brownRice => brownRice,
      _FirstFood.apple => await foods.addFood(
        name: 'Medium Apple',
        category: 'Fruit',
        servingSize: 182,
        servingUnit: 'g',
        calories: 95,
        protein: .5,
        carbs: 25,
        fats: .3,
      ),
      _FirstFood.whiteRice => await foods.addFood(
        name: 'White Rice',
        category: 'Grains',
        servingSize: 158,
        servingUnit: 'g',
        calories: 204,
        protein: 4.2,
        carbs: 45,
        fats: .4,
        additionalNutrients: const {FoodNutrient.saturatedFat: .1},
      ),
    };
    for (final (index, food) in [firstRecent, cucumber, chicken].indexed) {
      await database
          .into(database.recentFoods)
          .insert(
            RecentFoodsCompanion.insert(
              foodId: Value(food),
              lastUsedAt: Value(DateTime(2026, 11, 28 - index)),
            ),
          );
    }
    return foods.watchRecent().first;
  }))!;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        foodsProvider.overrideWithValue(AsyncData(recents)),
        activeMobileCatalogResolverProvider.overrideWithValue(
          _InactiveCatalog(),
        ),
        seedCatalogProvider.overrideWith((ref) async {}),
        foodRuntimeSearchAuthorityProvider.overrideWithValue(
          FoodRuntimeSearchAuthority(foods, catalogResolver: () async => null),
        ),
        foodLogPopularFoodsProvider.overrideWithValue(
          const AsyncData(<Food>[]),
        ),
        dailyLogCalendarClockProvider.overrideWithValue(() => _selectedDay),
        selectedLogDateProvider.overrideWith((ref) => _selectedDay),
        nutritionGoalScheduleProvider.overrideWithValue(
          const AsyncData(NutritionGoalSchedule()),
        ),
        defaultNutritionGoalTargetProvider.overrideWithValue(_goal),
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
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        theme: visualEvidenceTheme(
          BilFlagshipTheme.light().copyWith(platform: TargetPlatform.iOS),
        ),
        darkTheme: visualEvidenceTheme(
          BilFlagshipTheme.dark().copyWith(platform: TargetPlatform.iOS),
        ),
        builder: (context, child) => visualEvidenceTextSurface(child),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const FoodLogPage(initialMealType: 'breakfast'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (database: database, recents: recents);
}

class _InactiveCatalog extends ActiveMobileCatalogResolver {
  @override
  Future<void> prepareBundledCore() async {}
}
