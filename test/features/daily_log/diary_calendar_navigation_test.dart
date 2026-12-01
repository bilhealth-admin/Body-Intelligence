import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_calendar_navigation.dart';
import 'package:body_intelligence_log/features/daily_log/daily_water_page.dart';
import 'package:body_intelligence_log/features/daily_log/daily_body_context_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_today_sections.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/shared/widgets/calendar/bil_crystal_date_picker.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/data/latest.dart' as timezones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  test(
    'navigation follows named-zone civil dates through 23-hour and 25-hour days',
    () {
      timezones.initializeTimeZones();
      final zone = tz.getLocation('America/New_York');
      final fall = tz.TZDateTime(zone, 2026, 11, 1);
      final spring = tz.TZDateTime(zone, 2026, 3, 8);
      expect(tz.TZDateTime(zone, 2026, 11, 2).difference(fall).inHours, 25);
      expect(tz.TZDateTime(zone, 2026, 3, 9).difference(spring).inHours, 23);
      final end = DateTime(2027);
      expect(diaryCalendarStep(fall, 1, end), DateTime(2026, 11, 2));
      expect(
        diaryCalendarStep(tz.TZDateTime(zone, 2026, 3, 9), -1, end),
        DateTime(2026, 3, 8),
      );
    },
  );
  final last = DateTime(2026, 11, 28);
  late AppDatabase db;
  late ProviderContainer container;
  setUp(() {
    db = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'calendar-fixture',
    );
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });
  Future<void> mount(
    WidgetTester tester,
    DateTime day, {
    Locale locale = const Locale('en'),
  }) async {
    container.read(selectedLogDateProvider.notifier).state = day;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Consumer(
            builder: (context, ref, _) {
              final date = ref.watch(selectedLogDateProvider);
              final days = ref.watch(diaryWeekFoodDaysProvider(date));
              return Scaffold(
                body: Column(
                  children: [
                    DiaryCalendarNavigation(
                      date: date,
                      arabic: false,
                      lastDate: last,
                    ),
                    DailyLogWeekStrip(
                      date: date,
                      loggedFoodDays: days.asData?.value ?? {},
                      onSelected: (d) =>
                          ref.read(selectedLogDateProvider.notifier).state = d,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }

  for (final water in [true, false]) {
    testWidgets(
      '${water ? 'Water' : 'Body context'} accepts a planned diary day without overwriting it on picker cancellation',
      (tester) async {
        final now = DateUtils.dateOnly(DateTime.now());
        final future = DateUtils.addDaysToDate(now, 6);
        container.read(selectedLogDateProvider.notifier).state = future;
        final path = water ? '/daily-log/water' : '/daily-log/body-context';
        final router = GoRouter(
          initialLocation: path,
          routes: [
            GoRoute(
              path: path,
              builder: (_, _) =>
                  water ? const DailyWaterPage() : const DailyBodyContextPage(),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              locale: const Locale('ar'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
            ),
          ),
        );
        try {
          await tester.pumpAndSettle();
          final bar = find.byKey(const Key('daily-log-date-bar'));
          final material = MaterialLocalizations.of(tester.element(bar));
          expect(
            find.descendant(
              of: bar,
              matching: find.text(
                material.formatCompactDate(future).replaceAll('\u200F', ''),
              ),
            ),
            findsOneWidget,
          );
          final pick = find.descendant(
            of: bar,
            matching: find.byType(TextButton),
          );
          await tester.tap(pick);
          await tester.pumpAndSettle();
          final dialog = tester.widget<BilCrystalDatePickerDialog>(
            find.byType(BilCrystalDatePickerDialog),
          );
          expect(dialog.initialDate, now);
          expect(dialog.lastDate, now);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(container.read(selectedLogDateProvider), future);
          expect(await db.select(db.waterEntries).get(), isEmpty);
          expect(await db.select(db.dailyLogs).get(), isEmpty);
        } finally {
          await finish(tester);
        }
      },
    );
  }

  testWidgets('fast arrows advance civil dates without crossing either bound', (
    tester,
  ) async {
    await mount(tester, DateTime(2026, 11, 26, 22));
    final next = find.byKey(const Key('daily-log-next'));
    await tester.tap(next);
    await tester.tap(next);
    await tester.tap(next);
    expect(container.read(selectedLogDateProvider), last);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(next).onPressed, isNull);
    final previous = find.byKey(const Key('daily-log-previous'));
    container.read(selectedLogDateProvider.notifier).state = DateTime(
      2000,
      1,
      2,
      22,
    );
    await tester.pumpAndSettle();
    await tester.tap(previous);
    await tester.tap(previous);
    expect(container.read(selectedLogDateProvider), DateTime(2000));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(previous).onPressed, isNull);
    await finish(tester);
  });
  testWidgets(
    'a future diary date can open a historical-only picker, cancel preserves it, and a superseded dialog cannot change the current visit',
    (tester) async {
      final future = DateTime(2026, 12, 5);
      await mount(tester, future);
      final pick = find.descendant(
        of: find.byKey(const Key('daily-log-date-bar')),
        matching: find.byType(TextButton),
      );
      await tester.tap(pick);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<BilCrystalDatePickerDialog>(
              find.byType(BilCrystalDatePickerDialog),
            )
            .initialDate,
        last,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(container.read(selectedLogDateProvider), future);
      final older = DateTime(2026, 11, 10);
      container.read(selectedLogDateProvider.notifier).state = older;
      await tester.pumpAndSettle();
      await tester.tap(pick);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<BilCrystalDatePickerDialog>(
              find.byType(BilCrystalDatePickerDialog),
            )
            .initialDate,
        older,
      );
      container.read(selectedLogDateProvider.notifier).state = last;
      await tester.pump();
      container.read(selectedLogDateProvider.notifier).state = older;
      await tester.pump();
      Navigator.of(
        tester.element(find.byType(BilCrystalDatePickerDialog)),
      ).pop(DateTime(2026, 11, 8));
      await tester.pumpAndSettle();
      expect(container.read(selectedLogDateProvider), older);
      await tester.tap(pick);
      await tester.pumpAndSettle();
      final active = find.byType(BilCrystalDatePickerDialog);
      await tester.tap(
        find.descendant(of: active, matching: find.text('8')).first,
      );
      await tester.pumpAndSettle();
      final ok = MaterialLocalizations.of(tester.element(active)).okButtonLabel;
      await tester.tap(find.descendant(of: active, matching: find.text(ok)));
      await tester.pumpAndSettle();
      expect(container.read(selectedLogDateProvider), DateTime(2026, 11, 8));
      await finish(tester);
    },
  );
  testWidgets(
    'selected and logged week days are independent and deleting the last food clears its mark',
    (tester) async {
      final yesterday = DateUtils.addDaysToDate(last, -1);
      final meals = MealRepository(db);
      await meals.addQuickMacroEntry(
        date: yesterday,
        mealType: 'lunch',
        calories: 120,
        protein: 0,
        carbohydrates: 0,
        fat: 0,
        caloriesKnown: true,
        proteinKnown: false,
        carbohydratesKnown: false,
        fatKnown: false,
      );
      await mount(tester, last, locale: const Locale('ar'));
      final spokenFood = find.bySemanticsLabel(RegExp('سُجّل طعام'));
      expect(spokenFood, findsOneWidget);
      final mark = find.byKey(Key('diary-week-food-${dayKeyFor(yesterday)}'));
      expect(mark, findsOneWidget);
      expect(
        find.byKey(Key('diary-week-food-${dayKeyFor(last)}')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(ValueKey('daily-log-week-${yesterday.toIso8601String()}')),
      );
      await tester.pumpAndSettle();
      expect(container.read(selectedLogDateProvider), yesterday);
      expect(mark, findsOneWidget);
      final item = await db.select(db.mealItems).getSingle();
      await meals.deleteMealItem(item.id);
      for (var i = 0; i < 30 && mark.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(mark, findsNothing);
      expect(spokenFood, findsNothing);
      expect(container.read(selectedLogDateProvider), yesterday);
      await finish(tester);
    },
  );
}
