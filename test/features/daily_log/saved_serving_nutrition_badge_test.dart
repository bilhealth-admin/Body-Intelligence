import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_food_log.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/saved_serving_nutrition_badge.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/saved_meal_confirmation.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _highProtein = SavedServingNutritionBadge.highProtein;
const _lowSaturatedFat = SavedServingNutritionBadge.lowSaturatedFat;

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
  test('protein requires both serving amount and energy share', () {
    expect(_badge(calories: 200, protein: 10, saturatedFat: 0), _highProtein);
    expect(_badge(calories: 200, protein: 9.9), isNull);
    expect(_badge(calories: 201, protein: 10), isNull);
    expect(_badge(calories: 50, protein: 20), isNull);
    expect(_badge(calories: 200, protein: double.infinity), isNull);
  });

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

  for (final (locale, protein, saturatedFat, expectedBadge, expectedPrefix)
      in const [
        ('en', 31.0, 0.4, _highProtein, 'High protein ·'),
        ('ar', 2.0, 0.0, _lowSaturatedFat, 'قليل الدهون المشبعة ·'),
        ('en', 3.0, null, null, 'Protein'),
      ]) {
    testWidgets('quick log shows saved serving feedback in $locale $protein', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
            servingSize: 100,
            servingUnit: 'g',
            calories: 165,
            protein: protein,
            carbs: 3,
            fats: saturatedFat == 0 ? 0 : 2,
            additionalNutrients: {
              if (saturatedFat != null) FoodNutrient.saturatedFat: saturatedFat,
            },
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
              foodsProvider.overrideWithValue(AsyncData([food])),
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
        expect(displayed, findsOneWidget);
        if (expectedBadge != null) {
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
        expect(find.byType(SnackBar), findsOneWidget);
        expect(tester.takeException(), isNull);
        final item = (await tester.runAsync(
          () => database.select(database.mealItems).get(),
        ))!.single;
        expect(item.quantity, 100);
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
