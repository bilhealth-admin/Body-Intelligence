import 'dart:io';
import 'dart:ui' as ui;

import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_meals_list.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_summary_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/visual_evidence_font.dart';
import '../nutrition/food_basis_fixtures.dart';
import 'daily_log_nutrition_fixtures.dart';

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final output = Platform.environment['BIL_DIARY_EVIDENCE_CAPTURE_DIR'];
  if (output == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(output).create(recursive: true);
      await File('$output/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUpAll(loadVisualEvidenceFont);
  for (final language in ['en', 'ar']) {
    for (final dark in [false, true]) {
      testWidgets('native diary evidence capture $language dark=$dark', (
        tester,
      ) async {
        final key = GlobalKey();
        final theme = visualEvidenceTheme(
          dark
              ? BilFlagshipTheme.dark(isArabic: language == 'ar')
              : BilFlagshipTheme.light(isArabic: language == 'ar'),
          fontFamily: language == 'ar'
              ? 'NotoArabicEvidence'
              : 'RobotoEvidence',
        );
        final item = calorieOnlyDiaryItem();
        final meal = diaryMeal(
          [item],
          foods: {
            item.foodId: basisFood().copyWith(
              name: language == 'ar' ? 'إضافة سعرات فقط' : 'Add calories only',
              isCustom: true,
            ),
          },
        );
        Future<void> pump(Widget child) => pumpDiaryEvidence(
          tester,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: child,
          ),
          language: language,
          width: 428,
          theme: theme,
          repaintKey: key,
        );
        final suffix = '$language-${dark ? 'dark' : 'light'}';
        await pump(
          DailyLogSnapshot(
            arabic: language == 'ar',
            meals: [meal],
            water: const [],
            calorieGoal: 2000,
            carbsGoal: 250,
            proteinGoal: 100,
            fatGoal: 70,
          ),
        );
        expect(
          diaryText(tester, 'daily-summary-calories-value'),
          contains('1905'),
        );
        for (final entry in const {
          'carbs': 250,
          'protein': 100,
          'fat': 70,
        }.entries) {
          final macro = diaryText(tester, 'daily-summary-${entry.key}-grams');
          expect(macro, startsWith('—'));
          expect(macro, contains('/ ${entry.value}'));
        }
        await _capture(tester, key, 'diary-calorie-only-$suffix');
        await pump(
          DailyLogSnapshot(
            arabic: language == 'ar',
            meals: [
              diaryMeal([diaryMacroGoalItem()]),
            ],
            water: const [],
            calorieGoal: 2000,
            carbsGoal: 100,
            fatGoal: 100,
          ),
        );
        expect(
          tester
              .widget<Semantics>(
                find.byKey(const Key('daily-summary-carbs-percent')),
              )
              .properties
              .hint,
          language == 'ar' ? '40 جم متبقية' : '40 g remaining',
        );
        expect(
          tester
              .widget<Semantics>(
                find.byKey(const Key('daily-summary-fat-percent')),
              )
              .properties
              .hint,
          language == 'ar' ? '10 جم فوق الهدف' : '10 g over',
        );
        expect(
          diaryText(tester, 'daily-summary-protein-status'),
          language == 'ar' ? 'بلا هدف' : 'No goal',
        );
        final calories = tester.getRect(
          find.byKey(const Key('daily-summary-calories-card')),
        );
        final macroCard = find.byKey(const Key('daily-summary-macros-card'));
        final macros = tester.getRect(macroCard);
        final toggle = find.byKey(const Key('daily-summary-macro-mode-toggle'));
        final toggleBounds = tester.getRect(toggle);
        final toggleSize = toggleBounds.size;
        final fields = tester.getRect(
          find.byKey(const Key('daily-log-summary-macros-glass')),
        );
        expect(toggleBounds.top, closeTo(fields.top, .1));
        if (language == 'ar') {
          expect(toggleBounds.right, lessThanOrEqualTo(fields.left));
        } else {
          expect(toggleBounds.left, greaterThanOrEqualTo(fields.right));
        }
        expect(
          find.descendant(of: toggle, matching: find.byType(Text)),
          findsNothing,
        );
        final glyph = find.descendant(
          of: toggle,
          matching: find.byIcon(Icons.sync_alt_rounded),
        );
        expect(tester.widget<Icon>(glyph).size, 16);
        expect(calories.left, 16);
        expect(macros.left, 16);
        expect(calories.width, 396);
        expect(macros.top - calories.bottom, 8);
        expect(toggleSize.width, greaterThanOrEqualTo(48));
        expect(toggleSize.height, greaterThanOrEqualTo(48));
        final cardDecoration =
            tester.widget<Container>(macroCard).decoration! as BoxDecoration;
        expect(cardDecoration.border, isNull);
        final background = cardDecoration.color!;
        expect(
          background,
          Theme.of(tester.element(macroCard)).colorScheme.surface,
        );
        final overStatus = tester.widget<Text>(
          find.byKey(const Key('daily-summary-fat-grams')),
        );
        final luminances = [
          background.computeLuminance(),
          overStatus.style!.color!.computeLuminance(),
        ]..sort();
        final contrast = (luminances.last + 0.05) / (luminances.first + 0.05);
        expect(contrast, greaterThanOrEqualTo(4.5));
        debugPrint(
          'Today 428 $suffix: calories=${calories.height}, '
          'macros=${macros.height}, toggle=$toggleSize, '
          'warningContrast=${contrast.toStringAsFixed(2)}',
        );
        await _capture(tester, key, 'diary-macro-targets-$suffix');
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('daily-summary-carbs-left')),
          findsOneWidget,
        );
        await _capture(tester, key, 'diary-macro-remaining-$suffix');
        await pump(
          Column(
            children: [
              DailyMealDetailSummary(meal: meal, calorieGoal: 2000),
              const SizedBox(height: 12),
              DailyMealDetailItems(
                meal: meal,
                showFoodTimestamps: false,
                onEdit: (_, _) async {},
                onActions: (_, _) async {},
              ),
            ],
          ),
        );
        expect(diaryText(tester, 'daily-food-insights-1'), 'C —  P —  F —');
        expect(tester.takeException(), isNull);
        await _capture(tester, key, 'diary-meal-evidence-$suffix');
      });
    }
  }
}
