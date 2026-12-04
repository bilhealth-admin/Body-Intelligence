import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_food_log.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_nutrition_glass.dart';
import 'package:body_intelligence_log/features/daily_log/domain/saved_serving_nutrition_badge.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/saved_meal_confirmation.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/widgets/food_log_inline_save_celebration.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_presentation_localizer.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:body_intelligence_log/shared/widgets/bil_striped_progress.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _highProtein = SavedServingNutritionBadge.highProtein;
const _lowSaturatedFat = SavedServingNutritionBadge.lowSaturatedFat;

({bool valuesVisible, bool checking, bool unavailable, bool verifiedFreeDenied})
_macroAccess({required bool paid}) => (
  valuesVisible: paid,
  checking: false,
  unavailable: false,
  verifiedFreeDenied: !paid,
);

final class _SavedFoodSearch extends FoodRuntimeSearchAuthority {
  _SavedFoodSearch(super.repository, this.food)
    : super(catalogResolver: () async => null);

  final Food food;

  @override
  Stream<NutritionPreviewSearchResult> searchWithPreviewsProgressively(
    String query, {
    int limit = 30,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) => Stream.value(
    NutritionPreviewSearchResult(
      rows: [SavedNutritionPickerRow(food)],
      source: FoodRuntimeSearchSource.localOnly,
    ),
  );
}

SavedServingNutritionBadge? _badge({
  required double? calories,
  double? protein,
  double? saturatedFat,
  double? fat,
}) => SavedServingNutritionBadge.choose(
  calories: calories,
  protein: protein,
  saturatedFat: saturatedFat,
  fat: fat,
);

void main() {
  testWidgets('quick log celebrates the third recent row without moving it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final database = AppDatabase.forTesting(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final repository = FoodRepository(database);
    try {
      final foods = (await tester.runAsync(() async {
        for (final (index, name) in [
          'First recent food',
          'White Rice',
          'Chicken Breast',
        ].indexed) {
          final id = await repository.addFood(
            name: name,
            category: 'Test',
            servingSize: 125,
            servingUnit: 'g',
            calories: 181,
            protein: index == 2 ? 31 : 4.0 + index,
            carbs: 3,
            fats: 5,
            additionalNutrients: {
              if (index == 1) FoodNutrient.saturatedFat: 0.1,
            },
          );
          await database
              .into(database.recentFoods)
              .insert(
                RecentFoodsCompanion.insert(
                  foodId: Value(id),
                  lastUsedAt: Value(DateTime(2025, 1, 8 - index)),
                ),
              );
        }
        return repository.watchRecent().first;
      }))!;
      expect(foods.map((food) => food.name), [
        'First recent food',
        'White Rice',
        'Chicken Breast',
      ]);

      Future<void> openPage() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              premiumNutritionValueVisibilityProvider.overrideWith(
                (ref) => _macroAccess(paid: true),
              ),
              foodsProvider.overrideWithValue(AsyncData(foods)),
              foodLogPopularFoodsProvider.overrideWithValue(
                const AsyncData(<Food>[]),
              ),
              selectedLogDateProvider.overrideWith(
                (ref) => DateTime(2026, 9, 11),
              ),
            ],
            child: MaterialApp(
              theme: ThemeData.dark(),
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
      }

      final rows = foods
          .map((food) => find.byKey(Key('food-log-food-${food.id}')))
          .toList();
      final selected = rows.last;
      final third = foods.last.id;
      final add = find.byKey(Key('food-log-add-$third'));
      final check = find.byKey(Key('food-log-saved-$third'));
      Future<void> awaitCheck(Finder finder) async {
        for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(finder, findsOneWidget);
      }

      await openPage();
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      final positions = rows.map((row) => tester.getTopLeft(row).dy).toList();
      expect(positions[0], lessThan(positions[1]));
      expect(positions[1], lessThan(positions[2]));

      await tester.tap(add);
      await awaitCheck(check);
      expect(find.descendant(of: selected, matching: check), findsOneWidget);
      expect(tester.widget<Semantics>(check).properties.liveRegion, isTrue);
      expect(
        find.descendant(
          of: selected,
          matching: find.byType(FoodLogInlineSaveCelebration),
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.descendant(of: selected, matching: find.textContaining('125 g')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: selected,
          matching: find.text('High protein · 31 g'),
        ),
        findsOneWidget,
      );
      for (final tone in [
        BilProgressTone.protein,
        BilProgressTone.carbs,
        BilProgressTone.fat,
      ]) {
        expect(
          find.byKey(Key('food-log-inline-macro-${tone.name}')),
          findsNothing,
        );
      }
      for (final food in foods.take(2)) {
        expect(find.byKey(Key('food-log-saved-${food.id}')), findsNothing);
      }
      expect(rows.map((row) => tester.getTopLeft(row).dy), positions);
      await tester.pump(const Duration(milliseconds: 950));
      expect(check, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 420));
      await tester.pump(const Duration(milliseconds: 200));
      expect(check, findsNothing);
      expect(add, findsOneWidget);
      expect(rows.map((row) => tester.getTopLeft(row).dy), positions);

      final saved = (await tester.runAsync(
        () => database.select(database.mealItems).get(),
      ))!.single;
      expect(saved.foodId, third);
      expect(saved.quantity, 125);
      final ranked = (await tester.runAsync(
        () => repository.watchRecent().first,
      ))!;
      expect(ranked.first.id, third);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await openPage();
      expect(
        tester.getTopLeft(selected).dy,
        lessThan(tester.getTopLeft(rows.first).dy),
      );

      Finder plus(Food food) => find.byKey(Key('food-log-add-${food.id}'));
      Finder confirmed(Food food) =>
          find.byKey(Key('food-log-saved-${food.id}'));
      final firstFood = foods.first;
      final secondFood = foods[1];
      await tester.tap(plus(firstFood));
      await tester.tap(add);
      await awaitCheck(confirmed(firstFood));
      await awaitCheck(check);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(plus(secondFood));
      await awaitCheck(confirmed(secondFood));
      for (final (index, feedback) in [
        (0, 'Protein 4 g'),
        (1, 'Low saturated fat · 0.1 g'),
        (2, 'High protein · 31 g'),
      ]) {
        expect(
          find.descendant(of: rows[index], matching: confirmed(foods[index])),
          findsOneWidget,
        );
        expect(
          find.descendant(of: rows[index], matching: find.text(feedback)),
          findsOneWidget,
        );
      }
      for (final (index, badge) in [(1, _lowSaturatedFat), (2, _highProtein)]) {
        final row = rows[index];
        expect(
          find.descendant(
            of: row,
            matching: find.byKey(Key('food-log-serving-badge-${badge.name}')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.byWidgetPredicate((widget) {
              final key = widget.key;
              return key is ValueKey<String> &&
                  key.value.startsWith('food-log-inline-macro-');
            }),
          ),
          findsNothing,
        );
      }
      for (final (tone, label) in [
        (BilProgressTone.protein, 'Protein 4 g'),
        (BilProgressTone.carbs, 'Carbs 3 g'),
        (BilProgressTone.fat, 'Fat 5 g'),
      ]) {
        final chip = find.descendant(
          of: rows.first,
          matching: find.byKey(Key('food-log-inline-macro-${tone.name}')),
        );
        expect(chip, findsOneWidget);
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
        expect(
          (text.style!.color!.computeLuminance() + .05) /
              (decoration.color!.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
      }
      await tester.pump(const Duration(milliseconds: 1020));
      await tester.pump(const Duration(milliseconds: 190));
      expect(confirmed(firstFood), findsNothing);
      expect(check, findsNothing);
      expect(confirmed(secondFood), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 190));
      expect(confirmed(secondFood), findsNothing);
      expect(plus(secondFood), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      final entries = (await tester.runAsync(
        () => database.select(database.mealItems).get(),
      ))!;
      expect(
        entries.map((item) => item.foodId),
        unorderedEquals([third, firstFood.id, third, secondFood.id]),
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await database.close();
    }
  });

  test('protein requires both serving amount and energy share', () {
    expect(_badge(calories: 200, protein: 10, saturatedFat: 0), _highProtein);
    expect(_badge(calories: 200, protein: 9.9), isNull);
    expect(_badge(calories: 201, protein: 10), isNull);
    expect(_badge(calories: 50, protein: 20), isNull);
    expect(_badge(calories: 200, protein: double.infinity), isNull);
  });

  test(
    'reference servings classify using their nutrition, independent of name',
    () {
      expect(_badge(calories: 165, protein: 31, fat: 3.6), _highProtein);
      expect(
        _badge(calories: 204, protein: 4.2, saturatedFat: .1, fat: .4),
        _lowSaturatedFat,
      );
      expect(_badge(calories: 95, protein: .5, fat: .3), isNull);
      expect(_badge(calories: 16.5, protein: 3.1, fat: .36), isNull);
    },
  );

  test('explicit zero and both saturated fat limits are respected', () {
    expect(_badge(calories: 90, saturatedFat: 1, fat: 3), _lowSaturatedFat);
    expect(_badge(calories: 89, saturatedFat: 1), isNull);
    expect(_badge(calories: 300, saturatedFat: 1.01), isNull);
    expect(_badge(calories: 90, saturatedFat: 0, fat: 0), _lowSaturatedFat);
    expect(_badge(calories: 90, fat: 0), isNull);
    expect(_badge(calories: 90, saturatedFat: 0.5, fat: .4), isNull);
    expect(_badge(calories: 90, saturatedFat: -1), isNull);
    for (final calories in [null, 0.0, -1.0, double.nan, double.infinity]) {
      expect(_badge(calories: calories, saturatedFat: 0), isNull);
    }
  });

  test('badge copy is complete for all Food Log locales', () {
    expect(FoodLogRuntimeCopy.balanced, isTrue);
    for (final locale in FoodLogRuntimeCopy.supported) {
      final labels = FoodLogRuntimeCopy.nutritionBadgeLabels(locale);
      expect(labels.highProtein, isNotEmpty);
      expect(labels.lowSaturatedFat, isNotEmpty);
    }
  });

  test(
    'committed serving scales its full nutrient evidence before badges',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final date = DateTime(2026, 9, 11);
      final foodId = await FoodRepository(database).addFood(
        name: 'Measured sample',
        category: 'Test',
        servingSize: 100,
        servingUnit: 'g',
        calories: 180,
        protein: 18,
        carbs: 15,
        fats: 5,
        additionalNutrients: const {FoodNutrient.saturatedFat: .8},
      );
      Future<SavedMealFoodSummary> save(double grams) async =>
          SavedMealFoodSummary.fromMealItem(
            item: await MealRepository(database).addReviewedFoodAtomically(
              date: date,
              mealType: 'breakfast',
              foodId: foodId,
              quantity: grams,
              quantityInGrams: true,
            ),
            name: 'Measured sample',
            portion: '$grams g',
          );
      final small = await save(50);
      expect(small.calories, 90);
      expect(small.protein, 9);
      expect(small.saturatedFat, closeTo(.4, .000001));
      expect(
        _badge(
          calories: small.calories,
          protein: small.protein,
          saturatedFat: small.saturatedFat,
          fat: small.fat,
        ),
        _lowSaturatedFat,
      );
      final full = await save(100);
      expect(full.protein, 18);
      expect(
        _badge(
          calories: full.calories,
          protein: full.protein,
          saturatedFat: full.saturatedFat,
          fat: full.fat,
        ),
        _highProtein,
      );
    },
  );

  for (final (
        locale,
        protein,
        saturatedFat,
        expectedBadge,
        expectedPrefix,
        paid,
      )
      in const [
        ('en', 31.0, 0.4, _highProtein, 'High protein ·', true),
        ('ar', 2.0, 0.0, _lowSaturatedFat, 'قليل الدهون المشبعة ·', true),
        ('en', 3.0, null, null, 'Protein', true),
        ('en', 31.0, 0.4, _highProtein, 'High protein ·', false),
      ]) {
    testWidgets('quick log serving feedback in $locale $protein (paid=$paid)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final verifyFocusedSearch = expectedBadge == _highProtein;
      final servingSize = verifyFocusedSearch ? 125.0 : 100.0;
      final caloriesKnown = expectedBadge != null;
      final fatsKnown = expectedBadge != null;
      final fat = saturatedFat == 0 ? 0.0 : 2.0;
      final database = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      try {
        final repository = FoodRepository(database);
        final food = (await tester.runAsync(() async {
          final id = await repository.addFood(
            name: 'Measured sample',
            arabicName: 'عينة مقاسة',
            category: 'Test',
            servingSize: servingSize,
            servingUnit: 'g',
            calories: caloriesKnown ? 165 : 0,
            caloriesKnown: caloriesKnown,
            protein: protein,
            carbs: 3,
            fats: fatsKnown ? fat : 0,
            fatsKnown: fatsKnown,
            additionalNutrients: {FoodNutrient.saturatedFat: ?saturatedFat},
          );
          if (locale == 'ar') await repository.recordRecent(id);
          return (await repository.getFoods()).singleWhere(
            (food) => food.id == id,
          );
        }))!;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              premiumNutritionValueVisibilityProvider.overrideWith(
                (ref) => _macroAccess(paid: paid),
              ),
              if (verifyFocusedSearch)
                foodRuntimeSearchAuthorityProvider.overrideWithValue(
                  _SavedFoodSearch(repository, food),
                ),
              foodsProvider.overrideWithValue(AsyncData([food])),
              if (!verifyFocusedSearch)
                recentFoodsProvider.overrideWithValue(
                  AsyncData(locale == 'ar' ? [food] : []),
                ),
              foodLogPopularFoodsProvider.overrideWithValue(AsyncData([food])),
              selectedLogDateProvider.overrideWith(
                (ref) => DateTime(2026, 9, 11),
              ),
            ],
            child: MaterialApp(
              locale: Locale(locale),
              theme: ThemeData(splashFactory: InkRipple.splashFactory),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(locale == 'ar' ? 2 : 1),
                ),
                child: child!,
              ),
              home: const FoodLogPage(initialMealType: 'breakfast'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final search = find.descendant(
          of: find.byKey(const Key('food-log-search')),
          matching: find.byType(EditableText),
        );
        const query = 'Measured';
        if (verifyFocusedSearch) {
          await tester.showKeyboard(search);
          await tester.enterText(search, query);
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.pumpAndSettle();
          expect(tester.testTextInput.isVisible, isTrue);
        }
        final row = find.byKey(Key('food-log-food-${food.id}'));
        final add = find.byKey(Key('food-log-add-${food.id}'));
        await tester.scrollUntilVisible(
          add,
          160,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: row, matching: find.textContaining(' · ')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('food-log-serving-badge-highProtein')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('food-log-serving-badge-lowSaturatedFat')),
          findsNothing,
        );
        await tester.tap(add);
        final check = find.byKey(Key('food-log-saved-${food.id}'));
        for (var i = 0; i < 40 && check.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(check, findsOneWidget);
        final displayed = find.descendant(
          of: row,
          matching: find.textContaining(expectedPrefix),
        );
        expect(displayed, paid ? findsOneWidget : findsNothing);
        final copy = tester.element(row).strings;
        for (final (label, grams) in [
          ('Protein', protein),
          ('Carbs', 3.0),
          ('Fat', fatsKnown ? fat : null),
        ]) {
          final chip = grams == null
              ? find.textContaining('${copy.text(label)} ')
              : find.text(
                  '${copy.text(label)} ${FoodPresentationLocalizer.servingText(amount: copy.number(grams), unit: 'g', localeTag: locale)}',
                );
          expect(
            find.descendant(of: row, matching: chip),
            !paid || expectedBadge != null || grams == null
                ? findsNothing
                : findsOneWidget,
          );
        }
        if (!caloriesKnown) {
          expect(
            find.descendant(of: row, matching: find.textContaining('kcal')),
            findsNothing,
          );
        }
        if (paid && expectedBadge != null) {
          expect(
            find.descendant(
              of: row,
              matching: find.byKey(
                Key('food-log-serving-badge-${expectedBadge.name}'),
              ),
            ),
            findsOneWidget,
          );
        } else {
          expect(
            find.byKey(const Key('food-log-serving-badge-highProtein')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('food-log-serving-badge-lowSaturatedFat')),
            findsNothing,
          );
        }
        final confirmation = find.byKey(
          const Key('food-log-inline-confirmation'),
        );
        expect(confirmation, findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.widget<Semantics>(check).properties.liveRegion, isTrue);
        if (verifyFocusedSearch) {
          expect(tester.widget<EditableText>(search).controller.text, query);
          expect(
            tester.widget<EditableText>(search).focusNode.hasFocus,
            isTrue,
          );
          expect(tester.testTextInput.isVisible, isTrue);
          expect(
            find.descendant(of: row, matching: find.textContaining('125 g')),
            findsOneWidget,
          );
          final recent = (await tester.runAsync(
            () => repository.watchRecent().first,
          ))!;
          expect(recent.single.id, food.id);
          tester.view.viewInsets = const FakeViewPadding();
          await tester.enterText(search, '');
          await tester.pumpAndSettle();
          expect(find.text('Recent foods'), findsNothing);
        }
        expect(tester.takeException(), isNull);
        final item = (await tester.runAsync(
          () => database.select(database.mealItems).get(),
        ))!.single;
        expect(item.quantity, servingSize);
        expect(
          MealFoodEvidence.read(item).fullValue(FoodNutrient.saturatedFat),
          saturatedFat,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await database.close();
      }
    });
  }
}
