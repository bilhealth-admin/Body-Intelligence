import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_nutrition_glass.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/food_serving_nutrition_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const values = {
    TrackedNutrient.calories: 210.0,
    TrackedNutrient.carbohydrates: 35.0,
    TrackedNutrient.protein: 15.0,
    TrackedNutrient.fat: 0.0,
    TrackedNutrient.sodium: 0.0,
  };
  const goal = NutritionGoalTarget(
    calories: 2100,
    carbsPercent: 40,
    fatPercent: 30,
    proteinPercent: 30,
  );

  Future<void> show(
    WidgetTester tester, {
    required bool paid,
    Map<TrackedNutrient, double> nutrients = values,
    NutritionGoalTarget? target = goal,
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        key: ValueKey(paid),
        overrides: [
          premiumNutritionValueVisibilityProvider.overrideWith(
            (_) => (
              valuesVisible: paid,
              checking: false,
              unavailable: false,
              verifiedFreeDenied: !paid,
            ),
          ),
        ],
        child: MaterialApp(
          locale: locale,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SingleChildScrollView(
              child: FoodServingNutritionPreview(
                name: 'Reviewed serving',
                nutrients: nutrients,
                goal: target,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'review uses distinct energy and goal ratios and hides paid data',
    (tester) async {
      await show(tester, paid: true);
      expect(find.text('210 kcal'), findsOneWidget);
      expect(find.text('35 g'), findsOneWidget);
      expect(find.text('0 g'), findsOneWidget);
      expect(find.text('Calories · 70.0%'), findsOneWidget);
      final goalGroup = find.byKey(const Key('serving-preview-daily-goals'));
      final energyGroup = find.byKey(const Key('serving-preview-energy'));
      expect(
        tester.getTopLeft(goalGroup).dy,
        greaterThan(tester.getBottomLeft(energyGroup).dy),
      );
      expect(
        find.descendant(of: goalGroup, matching: find.text('10.0%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: goalGroup, matching: find.text('16.7%')),
        findsOneWidget,
      );
      final goalBars = find.descendant(
        of: goalGroup,
        matching: find.byType(LinearProgressIndicator),
      );
      expect(
        tester
            .widgetList<LinearProgressIndicator>(goalBars)
            .map((bar) => bar.value),
        orderedEquals([
          0.1,
          closeTo(1 / 6, 0.0001),
          0.0,
          closeTo(2 / 21, 0.0001),
        ]),
      );
      expect(find.text('Sodium · 0 mg'), findsNothing);
      await tester.tap(find.text('Nutrition Facts'));
      await tester.pumpAndSettle();
      expect(find.text('Sodium · 0 mg'), findsOneWidget);

      await show(tester, paid: false);
      expect(find.text('210 kcal'), findsOneWidget);
      expect(find.text('10.0%'), findsOneWidget);
      expect(find.text('35 g'), findsNothing);
      expect(find.text('Calories · 70.0%'), findsNothing);
      expect(find.text('16.7%'), findsNothing);
      expect(goalBars, findsOneWidget);
      await tester.tap(find.text('Nutrition Facts'));
      await tester.pumpAndSettle();
      expect(find.text('Sodium · 0 mg'), findsNothing);
    },
  );

  testWidgets('missing evidence or a missing goal never looks like a zero', (
    tester,
  ) async {
    await show(
      tester,
      paid: true,
      nutrients: const {TrackedNutrient.fat: 0},
      target: null,
    );
    expect(find.text('0 g'), findsOneWidget);
    expect(find.text('Not available'), findsNWidgets(3));
    expect(find.textContaining('%'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.text('Nutrition Facts'));
    await tester.pumpAndSettle();
    expect(find.text('No additional nutrient data available.'), findsOneWidget);
  });

  testWidgets('narrow large-text RTL review stacks goals without clipping', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await show(tester, paid: true, locale: const Locale('ar'), textScale: 1.8);
    expect(tester.takeException(), isNull);
    final goalGroup = find.byKey(const Key('serving-preview-daily-goals'));
    expect(Directionality.of(tester.element(goalGroup)), TextDirection.rtl);
    final goalBars = find.descendant(
      of: goalGroup,
      matching: find.byType(LinearProgressIndicator),
    );
    final topLeft = tester.getTopLeft(goalBars.at(0));
    final nextTopLeft = tester.getTopLeft(goalBars.at(1));
    expect(topLeft.dx, nextTopLeft.dx);
    expect(topLeft.dy, lessThan(nextTopLeft.dy));
  });
}
