import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/analytics/nutrition_analytics_page.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_engine.dart';
import 'package:body_intelligence_log/features/analytics/weekly_report_provider.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/dashboard/providers/dashboard_preferences_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/nutrition_goal_snapshot.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:body_intelligence_log/features/nutrition/providers/nutrition_goal_snapshot_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/shared/widgets/calendar/bil_crystal_date_picker.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

const _rootHistoryYear = 2019;

Future<(ProviderContainer, AppDatabase)> _mountNutrition(
  WidgetTester tester, {
  required DiaryDayPolicy policy,
  required DateTime now,
  required DateTime routeDate,
  int initialTab = 0,
  Future<void> Function(AppDatabase)? seed,
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final database = AppDatabase.forTesting(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
    localOwnerId: 'analytics-diary-date-fixture',
  );
  if (seed != null) await tester.runAsync(() => seed(database));
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(database),
      diaryDayPolicyProvider.overrideWithValue(AsyncData(policy)),
      dailyLogCalendarClockProvider.overrideWithValue(() => now),
      selectedLogDateProvider.overrideWith((_) => DateTime(_rootHistoryYear)),
      dailyMealsProvider.overrideWith(
        (_) => Stream.value(const <MealWithItems>[]),
      ),
      userProfileProvider.overrideWith((_) => Stream.value(null)),
      activeGoalProvider.overrideWith((_) => Stream.value(null)),
      dashboardNutrientDashboardProvider.overrideWith(
        (_) => Stream.value('core'),
      ),
      nutritionGoalSnapshotProvider.overrideWith(
        (_) => Stream.value(NutritionGoalSnapshot.resolve(const {}, const {})),
      ),
      nutritionGoalScheduleProvider.overrideWith(
        (_) => Stream.value(const NutritionGoalSchedule()),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: DiaryRouteDay.wrap(
          DiaryRouteDay(date: routeDate, database: database),
          NutritionAnalyticsPage(initialTab: initialTab),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container, database);
}

Future<void> _disposeNutrition(
  WidgetTester tester,
  (ProviderContainer, AppDatabase) harness,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  harness.$1.dispose();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.runAsync(harness.$2.close);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Nutrition shows confirmed closed net when no live item rows are available',
    (tester) async {
      final date = DateTime(2026, 11, 27);
      final harness = await _mountNutrition(
        tester,
        policy: const DiaryDayPolicy.calendar(),
        now: date,
        routeDate: date,
        initialTab: 1,
        seed: (db) async {
          final foodId = await FoodRepository(db).addFood(
            name: 'Reviewed net carbohydrate fixture',
            category: 'custom',
            calories: 120,
            protein: 2,
            carbs: 20,
            fats: 1,
            fiber: 4,
            servingSize: 100,
            servingUnit: 'g',
            printedLabelNutrition: ConfirmedPrintedLabelNutrition(
              printedBasis: ProductLabelBasis.per100Grams,
              carbohydrateBasis: PrintedCarbohydrateBasis.includesFiber,
              declaredCarbohydratesGrams: 20,
              netCarbohydratesGrams: 8,
            ),
          );
          final days = DailyLogRepository(db);
          await days.startDay(date);
          await MealRepository(db).addReviewedFoodAtomically(
            date: date,
            mealType: 'lunch',
            foodId: foodId,
            quantity: 50,
            quantityInGrams: true,
          );
          await days.closeDay(date);
        },
      );
      final tab = find.byKey(const Key('nutrition-nutrients-tab'));
      final card = find.byKey(
        const Key('nutrition-recorded-label-carbohydrates'),
      );
      await tester.scrollUntilVisible(
        card,
        250,
        scrollable: find.descendant(of: tab, matching: find.byType(Scrollable)),
      );
      expect(
        find.descendant(of: card, matching: find.text('Net carbs')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('4 g')),
        findsOneWidget,
      );
      await _disposeNutrition(tester, harness);
    },
  );

  late tz.LocationDatabase zones;
  setUpAll(() async {
    final container = ProviderContainer();
    try {
      zones = await container.read(diaryDayTimeZonesProvider.future);
    } finally {
      container.dispose();
    }
  });

  DiaryDayPolicy newYork() => DiaryDayPolicy.custom(
    zoneId: 'America/New_York',
    cutoffMinutes: 240,
    locationForId: zones.get,
  );

  final cases = [
    (
      name: 'spring DST',
      now: DateTime.utc(2026, 3, 9, 6),
      day: DateTime(2026, 3, 8),
    ),
    (
      name: 'fall DST',
      now: DateTime.utc(2026, 11, 2, 8),
      day: DateTime(2026, 11, 1),
    ),
  ];

  for (final fixture in cases) {
    test(
      'weekly default uses logical day and seven civil keys at ${fixture.name}',
      () {
        final container = ProviderContainer(
          overrides: [
            diaryDayPolicyProvider.overrideWithValue(AsyncData(newYork())),
            dailyLogCalendarClockProvider.overrideWithValue(() => fixture.now),
            selectedLogDateProvider.overrideWith(
              (_) => DateTime(_rootHistoryYear),
            ),
          ],
        );
        addTearDown(container.dispose);
        final selected = container.read(selectedWeeklyReportDateProvider);
        expect(selected, fixture.day);
        final report = const WeeklyReportEngine().build(
          asOf: selected,
          nutrition: const [],
          water: const [],
          weights: const [],
          mealCount: 0,
        );
        expect(report.days, hasLength(7));
        expect(report.days.map((day) => day.dayKey).toSet(), hasLength(7));
        expect(report.days.last.dayKey, dayKeyFor(fixture.day));
        expect(
          report.days.first.dayKey,
          dayKeyFor(
            DateTime(fixture.day.year, fixture.day.month, fixture.day.day - 6),
          ),
        );
        expect(
          container.read(selectedLogDateProvider),
          DateTime(_rootHistoryYear),
        );
      },
    );

    testWidgets(
      'Nutrition civil navigation and picker stay route-scoped at ${fixture.name}',
      (tester) async {
        final today = fixture.day;
        final futureDate = DateTime(today.year, today.month, today.day + 1);
        final harness = await _mountNutrition(
          tester,
          policy: newYork(),
          now: fixture.now,
          routeDate: futureDate,
        );
        try {
          final next = find.byKey(const Key('nutrition-next-day'));
          final previous = find.byKey(const Key('nutrition-previous-day'));
          final calendar = find.byKey(const Key('nutrition-day-calendar'));
          final scoped = ProviderScope.containerOf(
            tester.element(calendar),
            listen: false,
          );
          expect(scoped.read(selectedLogDateProvider), futureDate);
          expect(tester.widget<IconButton>(next).onPressed, isNull);

          await tester.tap(calendar);
          await tester.pumpAndSettle();
          final dialog = tester.widget<BilCrystalDatePickerDialog>(
            find.byType(BilCrystalDatePickerDialog),
          );
          expect(dialog.initialDate, today);
          expect(dialog.lastDate, today);
          expect(dialog.currentDate, today);
          Navigator.of(
            tester.element(find.byType(BilCrystalDatePickerDialog)),
          ).pop();
          await tester.pumpAndSettle();
          expect(scoped.read(selectedLogDateProvider), futureDate);

          await tester.tap(previous);
          await tester.pumpAndSettle();
          expect(scoped.read(selectedLogDateProvider), today);
          expect(tester.widget<IconButton>(next).onPressed, isNull);
          await tester.tap(previous);
          await tester.pumpAndSettle();
          expect(
            scoped.read(selectedLogDateProvider),
            DateTime(today.year, today.month, today.day - 1),
          );
          await tester.tap(next);
          await tester.pumpAndSettle();
          expect(scoped.read(selectedLogDateProvider), today);
          expect(
            harness.$1.read(selectedLogDateProvider),
            DateTime(_rootHistoryYear),
          );
          expect(tester.takeException(), isNull);
        } finally {
          await _disposeNutrition(tester, harness);
        }
      },
    );
  }

  test('weekly explicit selection survives clock and policy refresh', () async {
    var now = DateTime.utc(2026, 8, 1, 1);
    DateTime clock() => now;
    final first = DiaryDayPolicy.custom(
      zoneId: 'Etc/UTC',
      cutoffMinutes: 240,
      locationForId: (_) => tz.UTC,
    );
    final container = ProviderContainer(
      overrides: [
        diaryDayPolicyProvider.overrideWithValue(AsyncData(first)),
        dailyLogCalendarClockProvider.overrideWithValue(clock),
      ],
    );
    addTearDown(container.dispose);
    expect(
      container.read(selectedWeeklyReportDateProvider),
      DateTime(2026, 7, 31),
    );
    final reviewed = DateTime(2026, 6, 12);
    container.read(selectedWeeklyReportDateProvider.notifier).state = reviewed;
    now = DateTime.utc(2026, 8, 2, 12);
    container.updateOverrides([
      diaryDayPolicyProvider.overrideWithValue(
        const AsyncData(DiaryDayPolicy.calendar()),
      ),
      dailyLogCalendarClockProvider.overrideWithValue(clock),
    ]);
    await container.pump();
    container.invalidate(weeklyReportClockProvider);
    expect(
      container.read(weeklyReportClockProvider)(),
      DateUtils.dateOnly(now.toLocal()),
    );
    expect(container.read(selectedWeeklyReportDateProvider), reviewed);
  });

  testWidgets('retired Nutrition picker cannot replace a newer route day', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 8, 1, 1);
    final harness = await _mountNutrition(
      tester,
      policy: DiaryDayPolicy.custom(
        zoneId: 'Etc/UTC',
        cutoffMinutes: 240,
        locationForId: (_) => tz.UTC,
      ),
      now: now,
      routeDate: DateTime(2026, 7, 31),
    );
    try {
      final calendar = find.byKey(const Key('nutrition-day-calendar'));
      final scoped = ProviderScope.containerOf(
        tester.element(calendar),
        listen: false,
      );
      await tester.tap(calendar);
      await tester.pumpAndSettle();
      final dialog = find.byType(BilCrystalDatePickerDialog);
      final local = MaterialLocalizations.of(tester.element(dialog));
      final replacement = DateTime(2026, 7, 18);
      scoped.read(selectedLogDateProvider.notifier).state = replacement;
      await tester.pumpAndSettle();
      await tester.tap(find.text(local.okButtonLabel));
      await tester.pumpAndSettle();
      expect(scoped.read(selectedLogDateProvider), replacement);
      expect(
        harness.$1.read(selectedLogDateProvider),
        DateTime(_rootHistoryYear),
      );
      expect(tester.takeException(), isNull);
    } finally {
      await _disposeNutrition(tester, harness);
    }
  });

  testWidgets('empty diary can select an inclusive food-analysis period', (
    tester,
  ) async {
    final today = DateTime(2026, 5, 10);
    final first = DateTime(2026, 5, 7);
    final last = DateTime(2026, 5, 8);
    final harness = await _mountNutrition(
      tester,
      policy: newYork(),
      now: DateTime.utc(2026, 5, 11, 6),
      routeDate: today,
      initialTab: 3,
      seed: (database) async {
        final foods = FoodRepository(database);
        final meals = MealRepository(database);
        for (final (name, assignedDay, occurredAt) in [
          ('First boundary food', first, DateTime(2026, 5, 9)),
          ('Last boundary food', last, last),
          ('Outside boundary food', DateTime(2026, 5, 6), first),
        ]) {
          final foodId = await foods.addFood(
            name: name,
            category: 'Test',
            calories: 100,
            protein: 12,
            carbs: 8,
            fats: 2,
            servingSize: 100,
            servingUnit: 'g',
          );
          final mealId = await meals.createMeal(
            date: assignedDay,
            name: 'Lunch',
            type: 'lunch',
            occurredAt: occurredAt,
          );
          await meals.addMealItem(
            mealId: mealId,
            foodId: foodId,
            quantity: 100,
            quantityInGrams: true,
          );
        }
      },
    );
    try {
      final control = find.byKey(const Key('nutrition-food-analysis-range'));
      final dialog = find.byType(BilCrystalDatePickerDialog);
      final dayView = find.byKey(const Key('nutrition-food-analysis-day-view'));
      expect(control, findsOneWidget);
      expect(find.text('First boundary food'), findsNothing);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(tester.widget<BilCrystalDatePickerDialog>(dialog).lastDate, today);
      Navigator.of(tester.element(dialog)).pop(first);
      await tester.pumpAndSettle();
      final endPicker = tester.widget<BilCrystalDatePickerDialog>(dialog);
      expect(endPicker.firstDate, first);
      expect(endPicker.lastDate, today);
      Navigator.of(tester.element(dialog)).pop(last);
      await tester.pumpAndSettle();

      expect(find.text('First boundary food'), findsOneWidget);
      expect(find.text('Last boundary food'), findsOneWidget);
      expect(find.text('Outside boundary food'), findsNothing);
      expect(find.text('Known total: 24 g'), findsOneWidget);
      final scoped = ProviderScope.containerOf(tester.element(control));
      expect(scoped.read(selectedLogDateProvider), today);

      await tester.tap(dayView);
      await tester.pumpAndSettle();
      expect(find.text('First boundary food'), findsNothing);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(
        tester.widget<BilCrystalDatePickerDialog>(dialog).initialDate,
        first,
      );
      Navigator.of(tester.element(dialog)).pop();
      await tester.pumpAndSettle();
      expect(dayView, findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await _disposeNutrition(tester, harness);
    }
  });
}
