import 'dart:io';
import 'dart:ui' as ui;

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/engine/daily_return_engine.dart';
import 'package:body_intelligence_log/engine/data_honesty_engine.dart';
import 'package:body_intelligence_log/engine/one_best_action_engine.dart';
import 'package:body_intelligence_log/engine/what_changed_engine.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/connected_health/providers/connected_health_provider.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/connected_health_card.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/live_health_watch.dart';
import 'package:body_intelligence_log/features/dashboard/providers/dashboard_preferences_provider.dart';
import 'package:body_intelligence_log/features/dashboard/widgets/daily_return_card.dart';
import 'package:body_intelligence_log/features/dashboard/widgets/dashboard_header.dart';
import 'package:body_intelligence_log/features/dashboard/widgets/dashboard_shell.dart';
import 'package:body_intelligence_log/features/dashboard/widgets/dashboard_top_bar.dart';
import 'package:body_intelligence_log/features/dashboard/widgets/premium_dashboard_benchmark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../visual_closure/visual_evidence_font.dart';

final _now = DateTime(2026, 9, 16, 16, 31);

final class _HealthFixture implements ConnectedHealthGateway {
  static final snapshot = ConnectedHealthSnapshot(
    status: ConnectedHealthStatus.synchronized,
    platformSource: 'Apple Health',
    availableSources: const ['Apple Health'],
    signals: [
      for (final metric in const [
        ('steps', 4321.0, 'steps'),
        ('heartRate', 75.0, 'bpm'),
        ('activeEnergy', 321.0, 'kcal'),
      ])
        ConnectedHealthSignalView(
          key: metric.$1,
          value: metric.$2,
          unit: metric.$3,
          source: 'Apple Watch',
          observedAt: _now,
          confidence: .98,
        ),
    ],
    importedCount: 3,
    lastSyncAt: _now,
    failureCode: null,
    deviceVerified: true,
  );

  @override
  Future<ConnectedHealthSnapshot> load() async => snapshot;
  @override
  Future<void> openSystemSettings() async {}
  @override
  Future<ConnectedHealthSnapshot> requestPermissions() async => snapshot;
  @override
  Future<ConnectedHealthSnapshot> requestWeightWritePermission() async =>
      snapshot;
  @override
  Future<ConnectedHealthSnapshot> revokePermissions() async => snapshot;
  @override
  Future<ConnectedHealthSnapshot> synchronize() async => snapshot;
}

const _dailyReport = DailyReturnReport(
  state: DailyReturnState.partial,
  hasWeight: true,
  hasMeals: true,
  hasWater: false,
  bestAction: BestAction(
    type: BestActionType.none,
    title: '',
    reason: '',
    evidence: [],
  ),
  changed: WhatChangedReport(
    interpretation: ChangeInterpretation.insufficient,
    summary: '',
    evidence: [],
    alternatives: [],
  ),
  honesty: DataHonestyReport(
    score: 0,
    reliability: DataReliability.insufficient,
    strengths: [],
    missing: [],
  ),
  daysAway: 0,
);

Widget _subject(
  Locale locale,
  double scale, {
  double weight = 87,
  ValueChanged<String>? onSummaryTap,
  bool dark = false,
  DailyReturnState dailyState = DailyReturnState.partial,
}) {
  final arabic = locale.languageCode == 'ar';
  final theme = dark
      ? BilFlagshipTheme.dark(isArabic: arabic)
      : BilFlagshipTheme.light(isArabic: arabic);
  final allRecorded = dailyState == DailyReturnState.complete;
  final report = dailyState == DailyReturnState.partial
      ? _dailyReport
      : DailyReturnReport(
          state: dailyState,
          hasWeight: allRecorded,
          hasMeals: allRecorded,
          hasWater: allRecorded,
          bestAction: _dailyReport.bestAction,
          changed: _dailyReport.changed,
          honesty: _dailyReport.honesty,
          daysAway: 0,
        );
  return ProviderScope(
    overrides: [
      connectedHealthGatewayProvider.overrideWithValue(_HealthFixture()),
      liveHealthNowProvider.overrideWithValue(() => _now),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: visualEvidenceTheme(
        theme,
        fontFamily: arabic ? 'NotoArabicEvidence' : 'RobotoEvidence',
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: DashboardShell(
        child: RepaintBoundary(
          key: const Key('dashboard-polish-review'),
          child: ColoredBox(
            color: theme.scaffoldBackgroundColor,
            child: Column(
              children: [
                DashboardTopBar(onProfile: () {}),
                const SizedBox(height: 12),
                PremiumDashboardBenchmark(
                  arabic: arabic,
                  actionTitle: '',
                  actionReason: '',
                  actionEvidence: '',
                  confidence: '',
                  onAction: null,
                  hero: const DashboardHeader(),
                  dailyIntelligence: DailyReturnCard(
                    report: report,
                    changedSummary: '',
                    actionTitle: '',
                    actionReason: '',
                    missingEvidence: '',
                    onPrimaryAction: null,
                    onWeightTap: () => onSummaryTap?.call('weight'),
                    onMealsTap: () => onSummaryTap?.call('meals'),
                    onWaterTap: () => onSummaryTap?.call('water'),
                  ),
                  connectedHealth: ConnectedHealthCard(
                    languageCode: locale.languageCode,
                    compact: true,
                    dashboardCompact: true,
                  ),
                  bodyTwinSummary: arabic
                      ? 'التوأم الجسدي ينتظر وزنًا محليًا موثوقًا'
                      : 'Body Twin is waiting for a trusted local weight',
                  bodyTwinEvidence: '',
                  nutritionSummary: '',
                  nutritionEvidence: '',
                  trendSummary: '',
                  trendEvidence: '',
                  loggingItems: const [],
                  caloriesConsumed: 640,
                  caloriesGoal: 2100,
                  baseCaloriesGoal: 2100,
                  caloriesBurned: 321,
                  netCalories: 319,
                  remainingCalories: 1460,
                  weightTrendValues: [weight],
                  stepTrendValues: const [4321],
                  todaySteps: 4321,
                  nutrientDashboardPreset: 'Heart healthy',
                  visibleSections: const {
                    DashboardSectionIds.aiCoach,
                    DashboardSectionIds.connectedHealth,
                    DashboardSectionIds.calories,
                    DashboardSectionIds.macros,
                    DashboardSectionIds.activity,
                    DashboardSectionIds.bodyTwin,
                    DashboardSectionIds.discover,
                  },
                  premiumUnlocked: true,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _captureFitnessLayout(
  WidgetTester tester,
  String directoryPath,
  String filename,
) async {
  await settleVisualAssetImages(tester);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('dashboard-polish-review')),
  );
  final hub = tester.renderObject<RenderBox>(
    find.byKey(const Key('connected-health-card')),
  );
  final bounds = hub.localToGlobal(Offset.zero, ancestor: boundary) & hub.size;
  final layer = boundary.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(bounds, pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final directory = Directory(directoryPath);
      await directory.create(recursive: true);
      await File(
        '${directory.path}/$filename.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void _testFitnessSummary(Locale locale) {
  final arabic = locale.languageCode == 'ar';
  for (final (width, scale, weight) in const [
    (390.0, 1.0, 87.0),
    (430.0, 1.7, 87.0),
    (430.0, 2.0, 87.0),
    (320.0, 2.0, 87.0),
    (320.0, 2.0, 187.0),
  ]) {
    testWidgets(
      '${locale.languageCode} ${width.toInt()} at ${scale}x fitness summary follows the watch (${weight.toInt()} kg)',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final tapped = <String>[];
        await tester.pumpWidget(
          _subject(locale, scale, weight: weight, onSummaryTap: tapped.add),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        await container.read(connectedHealthProvider.notifier).refresh();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final watch = tester.getRect(
          find.byKey(const Key('dashboard-live-fitness-watch-slot')),
        );
        const ids = ['weight', 'meals', 'water'];
        final cards = [
          for (final id in ids) find.byKey(Key('dashboard-summary-$id')),
        ];
        final rects = [for (final card in cards) tester.getRect(card)];
        final sideBySide = find.byKey(
          const Key('dashboard-fitness-side-by-side'),
        );
        final summaryGroup = find.byKey(
          const Key('dashboard-fitness-summary-large-text'),
        );
        if (scale == 1.0) {
          expect(sideBySide, findsOneWidget);
          expect(summaryGroup, findsNothing);
          for (final rect in rects) {
            expect(rect.left, greaterThanOrEqualTo(watch.right));
          }
          for (var index = 0; index < rects.length; index++) {
            expect(rects[index].width, closeTo(rects[0].width, .01));
            expect(rects[index].height, closeTo(rects[0].height, .01));
            expect(rects[index].height, greaterThanOrEqualTo(48));
            if (index > 0) {
              expect(rects[index].top - rects[index - 1].bottom, 8);
            }
          }
        } else {
          expect(sideBySide, findsNothing);
          expect(summaryGroup, findsOneWidget);
          final group = tester.getRect(summaryGroup);
          for (final rect in rects) {
            expect(rect.top, greaterThanOrEqualTo(watch.bottom));
            expect(rect.left, greaterThanOrEqualTo(group.left - .01));
            expect(rect.right, lessThanOrEqualTo(group.right + .01));
          }
          void expectEqualNeighbors(Rect first, Rect second) {
            expect(first.top, second.top);
            expect(first.width, closeTo(second.width, .01));
            expect(first.height, closeTo(second.height, .01));
            if (arabic) {
              expect(first.left, greaterThanOrEqualTo(second.right));
            } else {
              expect(first.right, lessThanOrEqualTo(second.left));
            }
          }

          if (width == 430) {
            expectEqualNeighbors(rects[0], rects[1]);
            expectEqualNeighbors(rects[1], rects[2]);
          } else if (weight == 187) {
            expect(rects[0].width, closeTo(group.width, .01));
            expect(rects[1].top, greaterThanOrEqualTo(rects[0].bottom));
            expectEqualNeighbors(rects[1], rects[2]);
          } else {
            expectEqualNeighbors(rects[0], rects[1]);
            expect(rects[2].top, greaterThanOrEqualTo(rects[0].bottom));
            expect(rects[2].width, closeTo(group.width, .01));
          }
        }

        final labels = arabic
            ? ['الوزن', 'الوجبات', 'الماء']
            : ['Weight', 'Meals', 'Water'];
        for (var index = 0; index < cards.length; index++) {
          final card = cards[index];
          final rail = find.descendant(
            of: card,
            matching: find.byKey(const Key('dashboard-fitness-action-accent')),
          );
          final status = find.descendant(
            of: card,
            matching: find.byKey(const Key('dashboard-fitness-action-status')),
          );
          expect(rail, findsOneWidget);
          expect(status, findsOneWidget);
          expect(tester.getSize(rail).width, 3);
          final railBounds = tester.getRect(rail);
          final statusBounds = tester.getRect(status);
          expect(railBounds.top - rects[index].top, 8);
          expect(rects[index].bottom - railBounds.bottom, 8);
          if (arabic) {
            expect(railBounds.center.dx, greaterThan(rects[index].center.dx));
            expect(statusBounds.center.dx, lessThan(rects[index].center.dx));
          } else {
            expect(railBounds.center.dx, lessThan(rects[index].center.dx));
            expect(statusBounds.center.dx, greaterThan(rects[index].center.dx));
          }
          final content = [
            labels[index],
            if (index == 0) '${weight.toStringAsFixed(1)} kg',
          ];
          for (final value in content) {
            final text = find.descendant(of: card, matching: find.text(value));
            expect(text, findsOneWidget);
            expect(
              tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
              isFalse,
            );
            final bounds = tester.getRect(text);
            expect(bounds.left, greaterThanOrEqualTo(rects[index].left - .01));
            expect(bounds.right, lessThanOrEqualTo(rects[index].right + .01));
            expect(bounds.top, greaterThanOrEqualTo(rects[index].top - .01));
            expect(bounds.bottom, lessThanOrEqualTo(rects[index].bottom + .01));
          }
        }
        expect(
          find.descendant(
            of: cards[1],
            matching: find.byIcon(Icons.check_circle_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cards[2],
            matching: find.byIcon(Icons.circle_outlined),
          ),
          findsOneWidget,
        );
        final capture =
            Platform.environment['BIL_DASHBOARD_FITNESS_CAPTURE_DIR'];
        if (capture != null &&
            ((arabic && width == 320 && weight == 187) ||
                (!arabic && width == 430 && scale == 1.7))) {
          await _captureFitnessLayout(
            tester,
            capture,
            'fitness-summary-${locale.languageCode}-${width.toInt()}-${scale}x',
          );
        }
        for (final card in cards) {
          await tester.ensureVisible(card);
          await tester.pumpAndSettle();
          await tester.tap(card);
        }
        expect(tapped, ids);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }
}

void main() {
  setUpAll(
    () => loadVisualEvidenceFontWhenCapturing('BIL_CAPTURE_DASHBOARD_POLISH'),
  );
  testWidgets('all fitness actions show a green check after recording', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _subject(const Locale('en'), 1.7, dailyState: DailyReturnState.empty),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container.read(connectedHealthProvider.notifier).refresh();
    await tester.pumpAndSettle();

    const ids = ['weight', 'meals', 'water'];
    Finder status(String id) => find.descendant(
      of: find.byKey(Key('dashboard-summary-$id')),
      matching: find.byKey(const Key('dashboard-fitness-action-status')),
    );
    for (final id in ids) {
      expect(tester.widget<Icon>(status(id)).icon, Icons.circle_outlined);
    }

    await tester.pumpWidget(
      _subject(const Locale('en'), 1.7, dailyState: DailyReturnState.complete),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final id in ids) {
      final icon = tester.widget<Icon>(status(id));
      expect(icon.icon, Icons.check_circle_rounded);
      expect(icon.color, const Color(0xFF168067));
    }
    final capture = Platform.environment['BIL_DASHBOARD_FITNESS_CAPTURE_DIR'];
    if (capture != null) {
      await _captureFitnessLayout(
        tester,
        capture,
        'fitness-actions-recorded-en-light-430-170',
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
  for (final (locale, dark, width, scale) in const [
    (Locale('en'), false, 390.0, 1.0),
    (Locale('ar'), true, 320.0, 2.0),
  ]) {
    final tag = [
      locale.languageCode,
      dark ? 'dark' : 'light',
      width.toInt(),
    ].join('-');
    testWidgets('fitness actions use neutral empty states ($tag)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tapped = <String>[];
      await tester.pumpWidget(
        _subject(
          locale,
          scale,
          dark: dark,
          dailyState: DailyReturnState.empty,
          onSummaryTap: tapped.add,
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      await container.read(connectedHealthProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final observedAccents = <Color>{};
      for (final (id, icon, accent) in const [
        ('weight', Icons.monitor_weight_outlined, Color(0xFF59459A)),
        ('meals', Icons.restaurant_outlined, Color(0xFF905631)),
        ('water', Icons.water_drop_outlined, Color(0xFF165CF2)),
      ]) {
        final action = find.byKey(Key('dashboard-summary-$id'));
        final status = find.descendant(
          of: action,
          matching: find.byIcon(Icons.circle_outlined),
        );
        expect(status, findsOneWidget);
        expect(
          find.descendant(
            of: action,
            matching: find.byIcon(Icons.cancel_rounded),
          ),
          findsNothing,
        );
        final actionIcon = tester.widget<Icon>(
          find.descendant(of: action, matching: find.byIcon(icon)),
        );
        final rail = tester.widget<DecoratedBox>(
          find.descendant(
            of: action,
            matching: find.byKey(const Key('dashboard-fitness-action-accent')),
          ),
        );
        final railColor = (rail.decoration as BoxDecoration).color;
        expect(actionIcon.color, railColor);
        if (dark) {
          expect(
            railColor!.computeLuminance(),
            greaterThan(accent.computeLuminance()),
          );
        } else {
          expect(railColor, accent);
        }
        final background = Theme.of(
          tester.element(action),
        ).colorScheme.surfaceContainerLowest;
        final foregroundLuminance = railColor!.computeLuminance();
        final backgroundLuminance = background.computeLuminance();
        final contrast = dark
            ? (foregroundLuminance + .05) / (backgroundLuminance + .05)
            : (backgroundLuminance + .05) / (foregroundLuminance + .05);
        expect(contrast, greaterThanOrEqualTo(3));
        observedAccents.add(railColor);
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      }
      expect(observedAccents, hasLength(3));
      expect(
        find.bySemanticsLabel(
          locale.languageCode == 'ar'
              ? 'الماء. سجّل الماء تدريجيًا خلال يومك.'
              : 'Water. Record water as you move through the day.',
        ),
        findsOneWidget,
      );
      final capture = Platform.environment['BIL_DASHBOARD_FITNESS_CAPTURE_DIR'];
      if (capture != null) {
        await _captureFitnessLayout(
          tester,
          capture,
          'fitness-actions-empty-$tag',
        );
      }
      for (final id in ['weight', 'meals', 'water']) {
        final action = find.byKey(Key('dashboard-summary-$id'));
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
      }
      expect(tapped, ['weight', 'meals', 'water']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
  for (final locale in const [Locale('en'), Locale('ar')]) {
    _testFitnessSummary(locale);
    for (final width in const [320.0, 390.0, 430.0]) {
      for (final scale in const [1.0, 1.6, 2.0]) {
        testWidgets(
          '${locale.languageCode} ${width.toInt()} at ${scale}x retains all content and burned calories',
          (tester) async {
            tester.view.physicalSize = Size(width, 844);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            await tester.pumpWidget(_subject(locale, scale));
            final container = ProviderScope.containerOf(
              tester.element(find.byType(MaterialApp)),
            );
            await container.read(connectedHealthProvider.notifier).refresh();
            await tester.pumpAndSettle();
            final layoutException = tester.takeException();
            if (layoutException != null &&
                locale.languageCode == 'en' &&
                width == 320 &&
                scale == 1) {
              // Diagnostic only: preserve the failure and print the exact
              // RenderFlex ancestry once. Never suppress a real overflow.
              debugDumpRenderTree();
            }
            expect(layoutException, isNull);

            // Health and budget presentations must retain the verified value.
            expect(
              find.byKey(const Key('watch-metric-active-energy')),
              findsOneWidget,
            );
            final calories = find.byKey(
              const Key('dashboard-reference-calories-card'),
            );
            expect(calories, findsOneWidget);
            expect(
              find.byKey(const Key('dashboard-heart-circle-card')),
              findsNothing,
            );
            expect(
              find.descendant(of: calories, matching: find.text('321')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('dashboard-burn-policy-note')),
              findsOneWidget,
            );
            // Keep the entire verified burned-calorie explanation inside
            // its card; swallowing Flutter exceptions cannot pass this check.
            expect(
              tester
                  .getBottomLeft(
                    find.byKey(const Key('dashboard-burn-policy-note')),
                  )
                  .dy,
              lessThanOrEqualTo(tester.getBottomLeft(calories).dy),
              reason: 'The full burn-policy note must fit inside the card.',
            );
            final remaining = tester.widget<Text>(
              find.byKey(
                const Key('dashboard-reference-calorie-remaining-value'),
              ),
            );
            expect(remaining.textSpan!.toPlainText(), '1,460');

            // Inspect the lower half too; compact tiles and the single-point
            // trend must not overflow when accessibility fonts are enabled.
            final position = tester
                .state<ScrollableState>(
                  find
                      .descendant(
                        of: find.byKey(const Key('dashboard-scroll-view')),
                        matching: find.byType(Scrollable),
                      )
                      .first,
                )
                .position;
            position.jumpTo(position.maxScrollExtent);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(position.outOfRange, isFalse);

            if (Platform.environment['BIL_CAPTURE_DASHBOARD_POLISH'] == '1' &&
                width == 390 &&
                scale == 1) {
              position.jumpTo(0);
              await tester.pumpAndSettle();
              await settleVisualAssetImages(tester);
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const Key('dashboard-polish-review')),
              );
              await tester.runAsync(() async {
                final image = await boundary.toImage(pixelRatio: 2);
                try {
                  final bytes = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  final directory = Directory('build/dashboard_polish_review');
                  await directory.create(recursive: true);
                  await File(
                    '${directory.path}/${locale.languageCode}.png',
                  ).writeAsBytes(bytes!.buffer.asUint8List());
                } finally {
                  image.dispose();
                }
              });
            }
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          },
        );
      }
    }
  }
}
