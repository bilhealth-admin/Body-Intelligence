import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/dashboard/providers/dashboard_provider.dart';
import 'package:body_intelligence_log/features/dashboard/presentation/dashboard_diary_navigation.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;

DiaryDayPolicy _policy() => DiaryDayPolicy.custom(
  zoneId: 'Etc/UTC',
  cutoffMinutes: 4 * 60,
  locationForId: (_) => tz.UTC,
);

void main() {
  test(
    'Dashboard and Today use the same default diary day and persisted rows',
    () async {
      final policy = _policy();
      final now = DateTime.utc(2026, 8, 1, 1, 30);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      for (final key in ['2026-07-31', '2026-08-01']) {
        await db
            .into(db.meals)
            .insert(MealsCompanion.insert(date: now, dayKey: key));
      }
      final water = WaterRepository(db);
      await water.add(
        occurredAt: now,
        diaryDate: DateTime(2026, 7, 31),
        amountMl: 250,
      );
      await water.add(
        occurredAt: now,
        diaryDate: DateTime(2026, 8, 1),
        amountMl: 500,
      );
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          diaryDayPolicyProvider.overrideWithValue(AsyncData(policy)),
          dailyLogCalendarClockProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);
      final subscriptions = [
        container.listen(todayMealsProvider, (_, _) {}),
        container.listen(dailyMealsProvider, (_, _) {}),
        container.listen(todayWaterProvider, (_, _) {}),
        container.listen(dailyWaterProvider, (_, _) {}),
      ];
      addTearDown(() {
        for (final subscription in subscriptions) {
          subscription.close();
        }
      });

      final dashboard = container.read(dashboardDiaryDayProvider);
      expect(dashboard.dayKey, '2026-07-31');
      expect(
        dashboard.dayKey,
        container.read(currentDiaryDayResolverProvider)().dayKey,
      );
      expect(
        (await container.read(todayMealsProvider.future)).single.meal.dayKey,
        (await container.read(dailyMealsProvider.future)).single.meal.dayKey,
      );
      final dashboardWater = (await container.read(
        todayWaterProvider.future,
      )).single;
      final diaryWater = (await container.read(
        dailyWaterProvider.future,
      )).single;
      expect(dashboardWater.id, diaryWater.id);
      expect(dashboardWater.amountMl, 250);
      expect(dashboardWater.occurredAt.toUtc(), now);
      container.read(selectedLogDateProvider.notifier).state = DateTime(
        2026,
        8,
        1,
      );
      expect(
        (await container.read(dailyWaterProvider.future)).single.amountMl,
        500,
      );
      expect(
        (await container.read(todayWaterProvider.future)).single.amountMl,
        250,
      );
    },
  );

  testWidgets(
    'Dashboard crosses the cutoff without moving an explicit diary visit',
    (tester) async {
      final policy = _policy();
      var now = DateTime.utc(2026, 8, 1, 3, 59);
      final container = ProviderContainer(
        overrides: [
          diaryDayPolicyProvider.overrideWithValue(AsyncData(policy)),
          dailyLogCalendarClockProvider.overrideWithValue(() => now),
        ],
      );
      try {
        final followed = <String>[];
        container.listen(
          dashboardDiaryDayProvider,
          (_, day) => followed.add(day.dayKey),
          fireImmediately: true,
        );
        final explicitDate = DateTime(2026, 7, 18);
        container.read(selectedLogDateProvider.notifier).state = explicitDate;
        now = DateTime.utc(2026, 8, 1, 4);
        await tester.pump(const Duration(minutes: 1));
        await container.pump();
        expect(followed, ['2026-07-31', '2026-08-01']);
        expect(container.read(selectedLogDateProvider), explicitDate);
      } finally {
        container.dispose();
      }
    },
  );

  testWidgets('Dashboard route and its overlay keep a separate diary visit', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        diaryDayPolicyProvider.overrideWithValue(AsyncData(_policy())),
        dailyLogCalendarClockProvider.overrideWithValue(
          () => DateTime.utc(2026, 8, 1, 1, 30),
        ),
      ],
    );
    addTearDown(container.dispose);
    final history = DateTime(2026, 7, 18);
    container.read(selectedLogDateProvider.notifier).state = history;
    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => openDashboardDiaryToday(context, '/daily-log'),
              child: const Text('Open Today'),
            ),
          ),
        ),
        GoRoute(
          path: '/daily-log',
          builder: (_, state) => DiaryRouteDay.wrap(
            state.extra,
            Consumer(
              builder: (context, ref, _) {
                final day = ref.watch(selectedLogDateProvider);
                final visit = ref.watch(diaryDateVisitProvider);
                return Scaffold(
                  body: Column(
                    children: [
                      Text('Diary ${dayKeyFor(day)}'),
                      TextButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => DiaryRouteDay.inheritForOverlay(
                            context,
                            Consumer(
                              builder: (dialogContext, dialogRef, _) {
                                final sameVisit = identical(
                                  visit,
                                  dialogRef.watch(diaryDateVisitProvider),
                                );
                                return AlertDialog(
                                  title: Text(
                                    sameVisit ? 'Same visit' : 'Other visit',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(dialogContext).pop(),
                                      child: const Text('Close overlay'),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                        child: const Text('Open overlay'),
                      ),
                      TextButton(
                        onPressed: () =>
                            ref.read(selectedLogDateProvider.notifier).state =
                                DateTime(2026, 7, 30),
                        child: const Text('Choose day'),
                      ),
                      TextButton(
                        onPressed: () => context.push(
                          '/daily-log/water',
                          extra: DiaryRouteDay.fromSelection(context, ref),
                        ),
                        child: const Text('Open Water'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        GoRoute(
          path: '/daily-log/water',
          builder: (_, state) => DiaryRouteDay.wrap(
            state.extra,
            Consumer(
              builder: (_, ref, _) {
                final day = ref.watch(selectedLogDateProvider);
                return Scaffold(body: Text('Water ${dayKeyFor(day)}'));
              },
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('Open Today'));
    await tester.pumpAndSettle();
    expect(find.text('Diary 2026-07-31'), findsOneWidget);
    await tester.tap(find.text('Open overlay'));
    await tester.pumpAndSettle();
    expect(find.text('Same visit'), findsOneWidget);
    await tester.tap(find.text('Close overlay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Water'));
    await tester.pumpAndSettle();
    expect(find.text('Water 2026-07-30'), findsOneWidget);
    expect(container.read(selectedLogDateProvider), history);
    router.go('/dashboard');
    await tester.pumpAndSettle();
    router.go('/daily-log');
    await tester.pumpAndSettle();
    expect(find.text('Diary 2026-07-18'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
