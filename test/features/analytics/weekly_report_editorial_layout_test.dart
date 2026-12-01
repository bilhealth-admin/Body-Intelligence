import 'dart:io';
import 'dart:ui' as ui;

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_tokens.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_engine.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_page.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_provider.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/connected_health/steps_goal_preference.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/visual_evidence_font.dart';

const _captureKey = Key('weekly-report-editorial-capture');
const _foodDays = [
  ('2026-11-23', 1740.0, 101.0, 168.0, 64.0, 'vegetable', 'Chickpea salad'),
  ('2026-11-24', 1965.0, 112.0, 214.0, 66.0, 'protein', 'Roast chicken'),
  ('2026-11-26', 1810.0, 97.0, 184.0, 69.0, 'fruit', 'Yogurt and berries'),
  ('2026-11-27', 2050.0, 122.0, 207.0, 77.0, 'protein', 'Roast chicken'),
  ('2026-11-29', 1870.0, 104.0, 192.0, 70.0, 'vegetable', 'Chickpea salad'),
];

void main() {
  setUpAll(loadVisualEvidenceFont);
  final end = DateTime(2026, 11, 29);
  final macroGoal = WeeklyMacroMix.fromGrams((
    protein: 120,
    carbs: 220,
    fat: 68,
  ))!;
  final report = const WeeklyReportEngine().build(
    asOf: end,
    mealCount: _foodDays.length,
    allTimeFoodCount: 48,
    allTimeMealCount: 32,
    allTimeExerciseDays: 13,
    allTimeSteps: 174830,
    loggingStreakDays: 3,
    dailyCalorieGoal: 2100,
    macroGoalsByDay: {
      for (var day = 23; day <= 29; day++) '2026-11-$day': macroGoal,
    },
    nutrition: [
      for (final (day, kcal, protein, carbs, fat, category, name) in _foodDays)
        WeeklyNutritionObservation(
          dayKey: day,
          calories: kcal,
          proteinG: protein,
          carbsG: carbs,
          fatG: fat,
          sodiumMg: 900,
          foodCategory: category,
          foodName: name,
          recordedMacros: (protein: protein, carbs: carbs, fat: fat),
        ),
    ],
    water: const [
      WeeklyWaterObservation(dayKey: '2026-11-23', amountMl: 1800),
      WeeklyWaterObservation(dayKey: '2026-11-27', amountMl: 2100),
    ],
    weights: const [],
    activity: const [
      WeeklyActivityObservation(
        dayKey: '2026-11-23',
        steps: 7380,
        verifiedActiveEnergyKcal: 270,
        exerciseNotes: 'Walk',
      ),
      WeeklyActivityObservation(dayKey: '2026-11-24', steps: 9400),
      WeeklyActivityObservation(dayKey: '2026-11-25', steps: 0),
      WeeklyActivityObservation(dayKey: '2026-11-27', steps: 10760),
      WeeklyActivityObservation(dayKey: '2026-11-29', steps: 8100),
    ],
  );

  for (final (language, brightness, width, scale) in const [
    ('ar', Brightness.dark, 390.0, 1.0),
    ('en', Brightness.light, 430.0, 1.0),
    ('ar', Brightness.light, 320.0, 2.0),
  ]) {
    testWidgets(
      'weekly design shows summary and working charts $language $brightness $width $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 844);
        addTearDown(tester.view.reset);
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        final arabic = language == 'ar';
        final theme = visualEvidenceTheme(
          brightness == Brightness.dark
              ? BilFlagshipTheme.dark(isArabic: arabic)
              : BilFlagshipTheme.light(isArabic: arabic),
          fontFamily: arabic ? 'NotoArabicEvidence' : 'RobotoEvidence',
        );
        final parentTheme = theme.copyWith(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.deepPurple,
            brightness: brightness,
          ),
        );
        final name =
            '$language-${brightness.name}-${width.toInt()}-${(scale * 100).toInt()}';

        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                weeklyReportProvider.overrideWith((_) async => report),
                accountCreatedAtProvider.overrideWithValue(
                  DateTime(2026, 9, 1),
                ),
                userProfileProvider.overrideWith((_) => Stream.value(null)),
                preferencesRepositoryProvider.overrideWithValue(
                  PreferencesRepository(database),
                ),
                storedDailyStepGoalProvider.overrideWith((_) async => 10000),
                verifiedEntitlementOwnerIdProvider.overrideWithValue(
                  'weekly-editorial-synthetic-member',
                ),
                verifiedSubscriptionStateProvider.overrideWithValue(
                  AsyncData(
                    SubscriptionState(
                      plan: CommercePlan.free,
                      entitlements: FreePlan.entitlements,
                      authority: EntitlementAuthority.verifiedServer,
                      isPurchasable: false,
                      canRestorePurchases: false,
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: parentTheme,
                locale: Locale(language),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    disableAnimations: true,
                  ),
                  child: RepaintBoundary(key: _captureKey, child: child!),
                ),
                home: const WeeklyReportPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('weekly-glance-anchor')), findsOneWidget);
          expect(
            find.byKey(const Key('weekly-report-previous')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          final accent = brightness == Brightness.dark
              ? const Color(0xFF82C4F2)
              : BilFlagshipTokens.cyan500;
          final calendar = find.byKey(const Key('weekly-report-calendar'));
          expect(
            tester
                .widget<Icon>(
                  find.descendant(of: calendar, matching: find.byType(Icon)),
                )
                .color,
            accent,
          );
          await _save(tester, 'weekly-$name-overview');

          final scroll = find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          Future<Rect> show(Key key) async {
            final target = find.byKey(key);
            await tester.scrollUntilVisible(target, 360, scrollable: scroll);
            await tester.pumpAndSettle();
            final rect = tester.getRect(target);
            expect(rect.top, lessThan(844));
            expect(rect.bottom, greaterThan(0));
            expect(tester.takeException(), isNull);
            return rect;
          }

          await show(const Key('weekly-calories-section'));
          if (scale == 1) await _save(tester, 'weekly-$name-calories');
          final upgrade = find.byKey(const Key('weekly-go-premium'));
          await show(const Key('weekly-go-premium'));
          final upgradeButton = find.descendant(
            of: upgrade,
            matching: find.byType(FilledButton),
          );
          final upgradeContext = tester.element(upgradeButton);
          final scheme = Theme.of(upgradeContext).colorScheme;
          expect(scheme.primary, accent);
          expect(
            tester
                .widget<FilledButton>(upgradeButton)
                .style!
                .backgroundColor!
                .resolve({}),
            scheme.primaryContainer,
          );
          if (scale == 1) await _save(tester, 'weekly-$name-upgrade');

          for (final (key, label) in const [
            (Key('weekly-macros-section'), 'macros'),
            (Key('weekly-exercise-section'), 'activity'),
          ]) {
            await show(key);
            if (scale == 1) await _save(tester, 'weekly-$name-$label');
          }

          await show(const Key('weekly-steps-zero-2026-11-25'));
          expect(
            find.byKey(const Key('weekly-steps-day-2026-11-26')),
            findsOneWidget,
          );
          final streakKey = const Key('weekly-keep-section');
          await show(streakKey);
          final number = find.descendant(
            of: find.byKey(streakKey),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Text && widget.data?.startsWith('3 ') == true,
            ),
          );
          expect(tester.widget<Text>(number).style?.color, accent);
          if (scale == 1) await _save(tester, 'weekly-$name-streak');
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      },
    );
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  final directory = Platform.environment['BIL_WEEKLY_REDESIGN_CAPTURES'];
  if (directory == null) return;
  await settleVisualAssetImages(tester);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
