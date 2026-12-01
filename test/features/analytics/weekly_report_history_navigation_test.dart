import '../../support/bil_waiting_indicators.dart';
import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_engine.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_page.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_provider.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  for (final locale in [const Locale('en'), const Locale('ar')]) {
    testWidgets(
      'calorie chart opens exact day and returns to the same column in ${locale.languageCode}',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final report = const WeeklyReportEngine().build(
          asOf: DateTime(2026, 8, 11),
          mealCount: 2,
          water: const [],
          weights: const [],
          nutrition: const [
            WeeklyNutritionObservation(
              dayKey: '2026-08-09',
              calories: 0,
              proteinG: 0,
              sodiumMg: 0,
            ),
            WeeklyNutritionObservation(
              dayKey: '2026-08-10',
              foodName: 'Test photo',
              calorieSource: 'Photo estimate',
              calories: null,
              proteinG: 5,
              sodiumMg: 0,
            ),
          ],
        );
        await tester.pumpWidget(
          _weeklyApp(database: db, load: () async => report, locale: locale),
        );
        await tester.pumpAndSettle();
        final chart = find.byKey(const Key('weekly-calorie-day-2026-08-09'));
        await tester.scrollUntilVisible(
          chart,
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(chart);
        await tester.pumpAndSettle();
        final pos = tester.getCenter(chart);
        final next = find.byKey(const Key('weekly-calorie-day-2026-08-10'));
        expect(tester.getCenter(next).dx > pos.dx, locale.languageCode == 'en');
        for (final fixture in [
          (9, '0 kcal'),
          (
            10,
            locale.languageCode == 'ar'
                ? 'سجل السعرات غير مكتمل'
                : 'Incomplete calorie records',
          ),
          (
            11,
            locale.languageCode == 'ar'
                ? 'لا توجد أطعمة مسجلة'
                : 'No foods logged',
          ),
        ]) {
          final date = DateTime(2026, 8, fixture.$1);
          final dateKey = '2026-08-${fixture.$1.toString().padLeft(2, '0')}';
          await tester.tap(find.byKey(ValueKey('weekly-calorie-day-$dateKey')));
          await tester.pumpAndSettle();
          final title = find.byKey(const Key('weekly-selected-day'));
          final local = MaterialLocalizations.of(tester.element(title));
          expect(tester.widget<Text>(title).data, local.formatFullDate(date));
          expect(
            find.descendant(
              of: find.byType(BottomSheet),
              matching: find.text(fixture.$2),
            ),
            findsOneWidget,
          );
          if (fixture.$1 == 10) {
            expect(
              find.descendant(
                of: find.byType(BottomSheet),
                matching: find.text('Test photo'),
              ),
              findsOneWidget,
            );
            expect(
              find.text(
                locale.languageCode == 'ar'
                    ? 'تقدير من صورة'
                    : 'Photo estimate',
              ),
              findsOneWidget,
            );
          }
          await tester.tap(find.text(local.closeButtonLabel));
          await tester.pumpAndSettle();
          expect(tester.getCenter(chart), pos);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('weekly report cold-open recovery is bounded and backs off', () {
    expect(weeklyReportRetryDelay(0), const Duration(milliseconds: 250));
    expect(weeklyReportRetryDelay(1), const Duration(milliseconds: 500));
    expect(weeklyReportRetryDelay(2), const Duration(seconds: 1));
    expect(weeklyReportRetryDelay(3), const Duration(seconds: 2));
    expect(weeklyReportRetryDelay(4), const Duration(seconds: 3));
    expect(weeklyReportRetryDelay(5), const Duration(seconds: 5));
    expect(weeklyReportRetryDelay(6), isNull);
  });

  test(
    'historical weekly report selection starts today and persists a week',
    () {
      final today = DateTime(2026, 8, 11, 18, 30);
      final container = ProviderContainer(
        overrides: [weeklyReportClockProvider.overrideWithValue(() => today)],
      );
      addTearDown(container.dispose);

      expect(container.read(selectedWeeklyReportDateProvider), today);
      container.read(selectedWeeklyReportDateProvider.notifier).state = today
          .subtract(const Duration(days: 7));
      expect(
        container.read(selectedWeeklyReportDateProvider),
        DateTime(2026, 8, 4, 18, 30),
      );
    },
  );

  testWidgets('previous-week action changes the report repository window', (
    tester,
  ) async {
    final today = DateTime(2026, 8, 11);
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final report = const WeeklyReportEngine().build(
      asOf: DateTime(2026, 8, 11),
      nutrition: const [],
      water: const [],
      weights: const [],
      mealCount: 0,
    );
    final container = ProviderContainer(
      overrides: [
        weeklyReportClockProvider.overrideWithValue(() => today),
        weeklyReportProvider.overrideWith((ref) async => report),
        accountCreatedAtProvider.overrideWithValue(null),
        userProfileProvider.overrideWith((ref) => Stream.value(null)),
        preferencesRepositoryProvider.overrideWithValue(
          PreferencesRepository(database),
        ),
        dietaryPreferencesProvider.overrideWith(
          (ref) => Stream.value(const DietaryPreferences()),
        ),
        verifiedSubscriptionStateProvider.overrideWithValue(
          AsyncData(FreePlan.createState()),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: WeeklyReportPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('weekly-report-previous')));
    await tester.pump();
    expect(
      container.read(selectedWeeklyReportDateProvider),
      DateTime(2026, 8, 4),
    );
  });

  testWidgets('weekly report arrows keep chronological direction in RTL', (
    tester,
  ) async {
    final today = DateTime(2026, 8, 11);
    final report = const WeeklyReportEngine().build(
      asOf: today,
      nutrition: const [],
      water: const [],
      weights: const [],
      mealCount: 0,
    );

    Future<ProviderContainer> pump(Locale locale) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final container = ProviderContainer(
        overrides: [
          weeklyReportClockProvider.overrideWithValue(() => today),
          weeklyReportProvider.overrideWith((ref) async => report),
          accountCreatedAtProvider.overrideWithValue(null),
          preferencesRepositoryProvider.overrideWithValue(
            PreferencesRepository(database),
          ),
          dietaryPreferencesProvider.overrideWith(
            (ref) => Stream.value(const DietaryPreferences()),
          ),
          userProfileProvider.overrideWith((ref) => Stream.value(null)),
          verifiedSubscriptionStateProvider.overrideWithValue(
            AsyncData(FreePlan.createState()),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const WeeklyReportPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    final ltr = await pump(const Locale('en'));
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('weekly-report-previous')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.chevron_left_rounded,
    );
    await tester.tap(find.byKey(const Key('weekly-report-previous')));
    expect(ltr.read(selectedWeeklyReportDateProvider), DateTime(2026, 8, 4));
    await tester.pump();
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('weekly-report-next')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.chevron_right_rounded,
    );
    await tester.tap(find.byKey(const Key('weekly-report-next')));
    expect(ltr.read(selectedWeeklyReportDateProvider), today);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final rtl = await pump(const Locale('ar'));
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('weekly-report-previous')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.chevron_right_rounded,
    );
    await tester.tap(find.byKey(const Key('weekly-report-previous')));
    expect(rtl.read(selectedWeeklyReportDateProvider), DateTime(2026, 8, 4));
    await tester.pump();
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('weekly-report-next')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.chevron_left_rounded,
    );
    await tester.tap(find.byKey(const Key('weekly-report-next')));
    expect(rtl.read(selectedWeeklyReportDateProvider), today);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('first opening moves from loading to the digest without reopen', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final report = _emptyReport();
    final pending = Completer<WeeklyReportSnapshot>();

    await tester.pumpWidget(
      _weeklyApp(database: database, load: () => pending.future),
    );
    await tester.pump();

    expect(find.byType(BilFeatureWelcomeStatus), findsOneWidget);
    expect(find.byKey(const Key('weekly-pulse-hero')), findsNothing);

    pending.complete(report);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('weekly-pulse-hero')), findsOneWidget);
    expect(bilWaitingIndicators(), findsNothing);
  });

  testWidgets('failed first load exposes a retry that renders the digest', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    var attempts = 0;

    await tester.pumpWidget(
      _weeklyApp(
        database: database,
        load: () async {
          attempts++;
          if (attempts == 1) throw StateError('read failed');
          return _emptyReport();
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('weekly-report-retry')), findsOneWidget);
    expect(find.byKey(const Key('weekly-pulse-hero')), findsNothing);

    await tester.tap(find.byKey(const Key('weekly-report-retry')));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.byKey(const Key('weekly-pulse-hero')), findsOneWidget);
  });
}

WeeklyReportSnapshot _emptyReport() => const WeeklyReportEngine().build(
  asOf: DateTime(2026, 8, 11),
  nutrition: const [],
  water: const [],
  weights: const [],
  mealCount: 0,
);

Widget _weeklyApp({
  required AppDatabase database,
  required Future<WeeklyReportSnapshot> Function() load,
  Locale locale = const Locale('en'),
}) => ProviderScope(
  overrides: [
    weeklyReportProvider.overrideWith((ref) => load()),
    accountCreatedAtProvider.overrideWithValue(null),
    userProfileProvider.overrideWith((ref) => Stream.value(null)),
    preferencesRepositoryProvider.overrideWithValue(
      PreferencesRepository(database),
    ),
    dietaryPreferencesProvider.overrideWith(
      (ref) => Stream.value(const DietaryPreferences()),
    ),
    verifiedSubscriptionStateProvider.overrideWithValue(
      AsyncData(FreePlan.createState()),
    ),
  ],
  child: MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: const WeeklyReportPage(),
  ),
);
