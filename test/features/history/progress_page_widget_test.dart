import 'dart:io';

import 'package:body_intelligence_log/app/router/app_router.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/core/units/measurement_units.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/data/repositories/body_measurement_repository.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/history/progress_page.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/dashboard/providers/dashboard_provider.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/features/weight/providers/weight_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:go_router/go_router.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

final _captureOverview = Platform.environment.containsKey(
  'BIL_CLOSURE_CAPTURE_STAGE',
);

void main() {
  setUpAll(() async {
    if (_captureOverview) await loadVisualEvidenceFont();
  });

  test('verified connected step history feeds progress without daily logs', () {
    final day = DateTime(2026, 9, 27, 23, 15);
    final values = progressMergedStepValues(
      const <DailyLog>[],
      ConnectedHealthSnapshot(
        status: ConnectedHealthStatus.synchronized,
        platformSource: 'Apple Health',
        availableSources: const ['Apple Health'],
        signals: const [],
        importedCount: 1,
        lastSyncAt: day,
        failureCode: null,
        deviceVerified: true,
        stepHistory: [
          ConnectedHealthSignalView(
            key: 'steps',
            value: 4321,
            unit: 'count',
            source: 'Apple Health',
            observedAt: day,
            confidence: 1,
          ),
        ],
      ),
    );

    expect(values[DateTime(2026, 9, 27)], 4321);
  });

  testWidgets('metric and date range use accessible bottom pickers', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          progressDailyLogsProvider.overrideWith((_) => Stream.value([])),
          weightHistoryProvider.overrideWith((_) => Stream.value([])),
          bodyMeasurementHistoryProvider.overrideWith((_) => Stream.value([])),
          measurementSystemProvider.overrideWith(
            (_) => Stream.value(MeasurementSystem.metric),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ProgressPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('progress-metric-selector')));
    await tester.pumpAndSettle();
    expect(find.text('Select a measurement'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Waist'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Waist'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress-empty-add')), findsOneWidget);

    await tester.tap(find.byKey(const Key('progress-range-selector')));
    await tester.pumpAndSettle();
    expect(find.text('Select a date range'), findsOneWidget);
    expect(find.text('1m'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('All'),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('All'), findsOneWidget);
  });

  testWidgets(
    'Diary overview opens real weekly readings and existing reports',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 932);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final now = DateTime(2026, 11, 28, 12);
      final logs = [
        for (final (day, steps) in [
          (21, 9000),
          (22, 0),
          (26, 1200),
          (27, null),
          (29, 8000),
        ])
          DailyLog(
            id: day,
            uuid: 'test-day-$day',
            date: DateTime(2026, 11, day),
            dayKey: dayKeyFor(DateTime(2026, 11, day)),
            notes: steps == null ? 'No step reading' : null,
            steps: steps,
            createdAt: now,
            updatedAt: now,
          ),
      ];
      final weights = [
        WeightEntry(
          id: 1,
          uuid: 'test-weight',
          date: DateTime(2026, 11, 24),
          weight: 87,
          measurementContext: 'differentConditions',
          createdAt: now,
          updatedAt: now,
          revision: 1,
          syncStatus: 'pending',
        ),
      ];

      final router = GoRouter(
        initialLocation: '/daily-log',
        routes: [
          GoRoute(
            path: '/daily-log',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/history?view=overview'),
                child: const Text('Open Progress'),
              ),
            ),
          ),
          GoRoute(
            path: '/history',
            builder: (_, state) => ProgressPage(
              initialOverview: state.uri.queryParameters['view'] == 'overview',
              initialMetric: ProgressMetric.values
                  .asNameMap()[state.extra as String?],
            ),
          ),
          GoRoute(
            path: '/analytics',
            builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
          ),
          GoRoute(
            path: '/analytics/nutrition',
            builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
          ),
          GoRoute(
            path: '/weekly-report',
            builder: (_, _) =>
                const Scaffold(body: Text('Weekly report route')),
          ),
        ],
      );
      final theme = BilFlagshipTheme.light();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            progressDailyLogsProvider.overrideWith((_) => Stream.value(logs)),
            weightHistoryProvider.overrideWith((_) => Stream.value(weights)),
            bodyMeasurementHistoryProvider.overrideWith(
              (_) => Stream.value([]),
            ),
            measurementSystemProvider.overrideWith(
              (_) => Stream.value(MeasurementSystem.metric),
            ),
            progressClockProvider.overrideWithValue(() => now),
            verifiedSubscriptionAccessProvider.overrideWithValue(
              const AsyncLoading(),
            ),
            allMealsProvider.overrideWith((_) => Stream.value([])),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('en'),
            theme: _captureOverview ? visualEvidenceTheme(theme) : theme,
            builder: (_, child) => RepaintBoundary(
              child: _captureOverview
                  ? visualEvidenceTextSurface(child)
                  : child,
            ),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
          ),
        ),
      );
      await tester.tap(find.text('Open Progress'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('progress-overview')), findsOneWidget);
      expect(find.text('Average · 600 steps'), findsOneWidget);
      expect(find.text('Recorded days · 2 / 7'), findsOneWidget);
      expect(find.text('Latest · 87.0 kg'), findsOneWidget);
      expect(find.byKey(const Key('progress-weight-start')), findsNothing);
      expect(find.byKey(const Key('progress-weight-change')), findsNothing);
      expect(find.text('Recorded days · 1 / 7'), findsOneWidget);
      await captureClosureSurface(
        tester,
        find.byKey(const Key('progress-overview')),
        'progress-overview-en',
      );

      await tester.tap(find.byKey(const Key('progress-overview-steps')));
      await tester.pumpAndSettle();
      expect(find.text('1w'), findsOneWidget);
      expect(find.text('Recorded days · 2 / 7'), findsOneWidget);
      expect(find.text('0 steps'), findsOneWidget);
      expect(find.text('9000 steps'), findsNothing);
      expect(find.text('8000 steps'), findsNothing);

      await tester.tap(find.byKey(const Key('progress-range-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1m'));
      await tester.pumpAndSettle();
      expect(find.text('Recorded days · 3 / 30'), findsOneWidget);
      expect(find.text('9000 steps'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('progress-overview-weight')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress-manage-weight')), findsOneWidget);
      expect(find.text('Recorded days · 1 / 7'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      for (final (name, target) in [
        ('Calories', '/analytics'),
        ('Nutrients', '/analytics/nutrition?tab=nutrients'),
        ('Macros', '/analytics/nutrition?tab=macros'),
        ('Weekly report', 'Weekly report route'),
      ]) {
        final link = find.byKey(ValueKey('progress-overview-$name'));
        await tester.ensureVisible(link);
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(find.text(target), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
      }
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Open Progress'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      router.dispose();
    },
  );

  testWidgets('Progress overview ends on the selected diary date', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1200);
    addTearDown(tester.view.reset);
    addTearDown(AppRouter.router.dispose);
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final now = DateTime(2026, 11, 28, 12);
    final selected = DateTime(2026, 11, 14);
    final meals = MealRepository(database);
    for (final (day, calories) in [(14, 314.0), (15, 987.0), (28, 525.0)]) {
      await meals.addQuickMacroEntry(
        date: DateTime(2026, 11, day),
        mealType: 'lunch',
        calories: calories,
        protein: 0,
        carbohydrates: 0,
        fat: 0,
        caloriesKnown: true,
        proteinKnown: false,
        carbohydratesKnown: false,
        fatKnown: false,
        occurredAt: now,
      );
    }
    final weights = [
      for (final (id, day, hour, weight) in [
        (1, 14, 18, 79.5),
        (2, 15, 0, 98.5),
        (3, 28, 11, 85.5),
        (4, 28, 18, 92.5),
      ])
        WeightEntry(
          id: id,
          uuid: 'diary-weight-$id',
          date: DateTime(2026, 11, day, hour),
          weight: weight,
          measurementContext: 'differentConditions',
          createdAt: now,
          updatedAt: now,
          revision: 1,
          syncStatus: 'pending',
        ),
    ];
    final logs = [
      for (final (day, steps) in [(14, 1200), (15, 8000), (28, 2400)])
        DailyLog(
          id: day,
          uuid: 'diary-steps-$day',
          date: DateTime(2026, 11, day),
          dayKey: dayKeyFor(DateTime(2026, 11, day)),
          steps: steps,
          createdAt: now,
          updatedAt: now,
        ),
    ];

    final history = AppRouter.router.configuration.routes
        .whereType<ShellRoute>()
        .single
        .routes
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == '/history');
    final router = GoRouter(
      initialLocation: '/history?view=overview&date=${dayKeyFor(selected)}',
      routes: [GoRoute(path: history.path, builder: history.builder)],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          progressClockProvider.overrideWithValue(() => now),
          progressDailyLogsProvider.overrideWith((_) => Stream.value(logs)),
          weightHistoryProvider.overrideWith((_) => Stream.value(weights)),
          measurementSystemProvider.overrideWith(
            (_) => Stream.value(MeasurementSystem.metric),
          ),
          verifiedSubscriptionAccessProvider.overrideWithValue(
            const AsyncLoading(),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
        ),
      ),
    );

    final range = find.byKey(const Key('progress-overview-window'));
    String expectedRange(DateTime end) {
      final formatter = MaterialLocalizations.of(tester.element(range));
      final start = DateTime(end.year, end.month, end.day - 6);
      return '${formatter.formatShortDate(start)} – '
          '${formatter.formatShortDate(end)}';
    }

    await tester.pumpAndSettle();
    expect(tester.widget<Text>(range).data, expectedRange(selected));
    expect(find.text('Latest · 79.5 kg'), findsOneWidget);
    expect(find.text('Latest · 98.5 kg'), findsNothing);
    expect(find.text('Average · 314 kcal'), findsOneWidget);
    expect(find.text('Average · 1200 steps'), findsOneWidget);

    for (final query in [
      '',
      '&date=2026-11-28',
      '&date=2026-11-29',
      '&date=2026-02-30',
      '&date=2026-11-14T00%3A00%3A00',
    ]) {
      router.go('/history?view=overview$query');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(range).data, expectedRange(now));
      expect(find.text('Latest · 85.5 kg'), findsOneWidget);
      expect(find.text('Latest · 92.5 kg'), findsNothing);
      expect(find.text('Average · 525 kcal'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final (locale, label) in const [
    (Locale('en'), 'Goals'),
    (Locale('ar'), 'الأهداف'),
  ]) {
    testWidgets(
      'Progress goals opens the existing route and keeps scroll in ${locale.languageCode}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 360);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final router = GoRouter(
          initialLocation: '/history',
          routes: [
            GoRoute(
              path: '/goals',
              builder: (_, _) =>
                  const Scaffold(body: Text('Existing goals route')),
            ),
            ShellRoute(
              builder: (_, _, child) => child,
              routes: [
                GoRoute(
                  path: '/history',
                  builder: (_, _) => const ProgressPage(initialOverview: true),
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        final arabic = locale.languageCode == 'ar';
        final contrastTheme = arabic
            ? BilFlagshipTheme.dark(isArabic: true, highContrast: true)
            : BilFlagshipTheme.light(highContrast: true);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              progressDailyLogsProvider.overrideWith((_) => Stream.value([])),
              weightHistoryProvider.overrideWith((_) => Stream.value([])),
              allMealsProvider.overrideWith((_) => Stream.value([])),
              measurementSystemProvider.overrideWith(
                (_) => Stream.value(MeasurementSystem.metric),
              ),
              verifiedSubscriptionAccessProvider.overrideWithValue(
                const AsyncLoading(),
              ),
              progressClockProvider.overrideWithValue(
                () => DateTime(2026, 11, 28),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              theme: _captureOverview
                  ? visualEvidenceTheme(
                      contrastTheme,
                      fontFamily: arabic
                          ? 'NotoArabicEvidence'
                          : 'RobotoEvidence',
                    )
                  : contrastTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2),
                  highContrast: true,
                ),
                child: RepaintBoundary(
                  key: const Key('progress-contrast-capture'),
                  child: child!,
                ),
              ),
              locale: locale,
              supportedLocales: const [Locale('en'), Locale('ar')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        final list = find.byKey(const Key('progress-overview'));
        final scrollable = find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        );
        await captureClosureSurface(
          tester,
          find.byKey(const Key('progress-contrast-capture')),
          'progress-overview-${locale.languageCode}-200-contrast',
        );
        final titlePosition = tester.getTopLeft(find.byType(AppBar));
        final action = find.byKey(const Key('progress-overview-goals'));
        await tester.scrollUntilVisible(action, 80, scrollable: scrollable);
        await tester.pumpAndSettle();
        final offset = tester
            .state<ScrollableState>(scrollable)
            .position
            .pixels;
        expect(tester.getTopLeft(find.byType(AppBar)), titlePosition);
        expect(offset, greaterThan(0));
        expect(
          find.descendant(of: action, matching: find.text(label)),
          findsOneWidget,
        );
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.text('Existing goals route'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(list, findsOneWidget);
        expect(
          tester.state<ScrollableState>(scrollable).position.pixels,
          closeTo(offset, 0.1),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }

  for (final system in MeasurementSystem.values) {
    testWidgets('weight overview compares only saved days for $system', (
      tester,
    ) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final weights = WeightRepository(database);
      final today = DateTime(2026, 11, 28, 18);
      await weights.addWeight(99, date: DateTime(2026, 11, 21));
      await weights.addWeight(80, date: DateTime(2026, 11, 22));
      await weights.addWeight(79.5, date: DateTime(2026, 11, 27));
      await weights.addWeight(105, date: DateTime(2026, 11, 29));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            progressDailyLogsProvider.overrideWith((_) => Stream.value([])),
            allMealsProvider.overrideWith((_) => Stream.value([])),
            measurementSystemProvider.overrideWith((_) => Stream.value(system)),
            progressClockProvider.overrideWithValue(() => today),
            verifiedSubscriptionAccessProvider.overrideWithValue(
              const AsyncLoading(),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: ProgressPage(initialOverview: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final imperial = system == MeasurementSystem.imperial;
      final card = find.byKey(const Key('progress-overview-weight'));
      expect(
        find.descendant(of: card, matching: find.text('Recorded days · 2 / 7')),
        findsOneWidget,
      );
      expect(
        find.text(imperial ? 'Start · 176.4 lb' : 'Start · 80.0 kg'),
        findsOneWidget,
      );
      expect(
        find.text(imperial ? 'Latest · 175.3 lb' : 'Latest · 79.5 kg'),
        findsOneWidget,
      );
      expect(
        find.text(imperial ? 'Change · -1.1 lb' : 'Change · -0.5 kg'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  for (final paid in [true, false]) {
    testWidgets(
      'Progress nutrition shows basic calories and protects full macro trends ($paid)',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final repository = MealRepository(db);
        final today = DateTime(2026, 11, 28);
        Future<void> save(
          int offset,
          double kcal, {
          bool macrosKnown = true,
        }) async {
          final date = DateTime(today.year, today.month, today.day + offset);
          await repository.addQuickMacroEntry(
            date: date,
            mealType: 'lunch',
            calories: kcal,
            protein: macrosKnown ? 10 : 0,
            carbohydrates: macrosKnown ? 25 : 0,
            fat: 0,
            caloriesKnown: true,
            proteinKnown: macrosKnown,
            carbohydratesKnown: macrosKnown,
            fatKnown: macrosKnown,
            occurredAt: DateTime(2026, 11, 28, 12),
          );
        }

        await save(-6, 100);
        await save(-1, 150);
        await save(-1, 50, macrosKnown: false);
        await save(1, 999);
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              progressDailyLogsProvider.overrideWith((_) => Stream.value([])),
              weightHistoryProvider.overrideWith((_) => Stream.value([])),
              measurementSystemProvider.overrideWith(
                (_) => Stream.value(MeasurementSystem.metric),
              ),
              progressClockProvider.overrideWithValue(() => today),
              verifiedSubscriptionAccessProvider.overrideWithValue(
                AsyncData(
                  SubscriptionState(
                    plan: paid ? CommercePlan.premium : CommercePlan.free,
                    entitlements: const {},
                    authority: EntitlementAuthority.verifiedServer,
                    isPurchasable: false,
                    canRestorePurchases: false,
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: ProgressPage(initialOverview: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final calorie = find.byKey(
          const Key('progress-nutrition-average-calories'),
        );
        expect(tester.widget<Text>(calorie).data, 'Average · 150 kcal');
        if (paid) {
          final protein = find.byKey(
            const Key('progress-nutrition-average-protein'),
          );
          final fat = find.byKey(const Key('progress-nutrition-average-fat'));
          expect(tester.widget<Text>(protein).data, 'Average · 10.0 g');
          expect(tester.widget<Text>(fat).data, 'Average · 0.0 g');
          final caloriesCard = find.byKey(
            const Key('progress-overview-Calories'),
          );
          final macros = find.byKey(const Key('progress-overview-Macros'));
          final weight = find.byKey(const Key('progress-overview-weight'));
          final steps = find.byKey(const Key('progress-overview-steps'));
          final cardTops = [
            caloriesCard,
            weight,
            macros,
            steps,
          ].map((card) => tester.getTopLeft(card).dy).toList();
          expect(cardTops, orderedEquals([...cardTops]..sort()));

          expect(
            find.descendant(
              of: caloriesCard,
              matching: find.text('Recorded days · 2 / 7'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: macros,
              matching: find.text('Recorded days · 1 / 7'),
            ),
            findsNWidgets(3),
          );
        } else {
          expect(
            find.byKey(const Key('progress-nutrition-average-protein')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('progress-overview-Calories')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets('each circumference is entered in analytics and keeps the day', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final today = DateTime(2026, 9, 27);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          progressDailyLogsProvider.overrideWith((_) => Stream.value([])),
          weightHistoryProvider.overrideWith((_) => Stream.value([])),
          measurementSystemProvider.overrideWith(
            (_) => Stream.value(MeasurementSystem.metric),
          ),
          progressClockProvider.overrideWithValue(() => today),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ProgressPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> chooseMetric(String label) async {
      await tester.tap(find.byKey(const Key('progress-metric-selector')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(label),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> addValue(String value) async {
      await tester.tap(find.byKey(const Key('progress-empty-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('measurement-entry-value')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('measurement-entry-value')),
        value,
      );
      await tester.tap(find.byKey(const Key('measurement-entry-save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    await chooseMetric('Waist');
    await addValue('88.4');
    expect(find.byKey(const Key('progress-real-series-chart')), findsOneWidget);
    expect(find.text('88.4 cm'), findsWidgets);

    await chooseMetric('Neck');
    await addValue('37.2');
    final saved = await BodyMeasurementRepository(database).getForDay(today);
    expect(saved?.waistCm, 88.4);
    expect(saved?.neckCm, 37.2);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
    await tester.pump(const Duration(milliseconds: 1));
  });
}
