import 'package:body_intelligence_log/app/router/bil_external_route_navigator.dart';
import 'package:body_intelligence_log/app/router/bil_quick_add_diary_day.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_capture_day.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  for (final owner in [null, 'photo-capture-owner']) {
    test(
      'capture loads the owner cutoff before the preference stream for ${owner ?? 'guest'}',
      () async {
        final database = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: owner,
        );
        addTearDown(database.close);
        final policy = DiaryDayPolicy.custom(
          zoneId: tz.UTC.name,
          cutoffMinutes: 4 * 60,
          locationForId: (_) => tz.UTC,
        );
        await PreferencesRepository(
          database,
        ).set(diaryDayPolicyPreferenceKey, policy.encode());
        final zones = tz.LocationDatabase()..add(tz.UTC);
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            diaryDayPolicyProvider.overrideWithValue(const AsyncLoading()),
            diaryDayTimeZonesProvider.overrideWith((_) => zones),
          ],
        );
        addTearDown(container.dispose);

        final enteredAt = DateTime.utc(2026, 10, 11, 1, 30);
        final resolved = await resolveDiaryCaptureDay(
          container: container,
          database: database,
          isCurrent: () => true,
          enteredAt: enteredAt,
        );
        expect(resolved?.dayKey, '2026-10-10');
        expect(resolved?.eventInstant, enteredAt);
        final explicit = await resolveDiaryCaptureDay(
          container: container,
          database: database,
          isCurrent: () => true,
          enteredAt: enteredAt,
          explicitDate: DateTime(2026, 10, 6),
        );
        expect(explicit?.dayKey, '2026-10-06');
        expect(explicit?.eventInstant, enteredAt);
      },
    );
  }

  for (final location in ['/daily-log?focus=meal', '/daily-log/water']) {
    testWidgets(
      'external $location opens the account logical day without replacing history',
      (tester) async {
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        final policy = DiaryDayPolicy.custom(
          zoneId: tz.UTC.name,
          cutoffMinutes: 4 * 60,
          locationForId: (_) => tz.UTC,
        );
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            diaryDayPolicyProvider.overrideWithValue(AsyncData(policy)),
            dailyLogCalendarClockProvider.overrideWithValue(
              () => DateTime.utc(2026, 10, 11, 5),
            ),
          ],
        );
        addTearDown(container.dispose);
        final history = DateTime(2026, 10, 3);
        final manual = DateTime(2026, 10, 9);
        container.read(selectedLogDateProvider.notifier).state = history;
        final router = GoRouter(
          initialLocation: '/dashboard',
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (_, _) => const Scaffold(body: Text('Home root')),
            ),
            GoRoute(
              path: Uri.parse(location).path,
              builder: (_, state) => DiaryRouteDay.wrap(
                state.extra,
                Consumer(
                  builder: (_, ref, _) => Scaffold(
                    body: TextButton(
                      onPressed: () {
                        ref.read(selectedLogDateProvider.notifier).state =
                            manual;
                      },
                      child: Text(
                        'Visit day ${ref.watch(selectedLogDateProvider).day}',
                      ),
                    ),
                  ),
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
        final tap = BilExternalRouteNavigator(
          router,
          clock: () => DateTime.utc(2026, 10, 11, 3, 59),
        );
        tap.open(location);
        await tester.pumpAndSettle();
        expect(find.text('Visit day 10'), findsOneWidget);
        expect(container.read(selectedLogDateProvider), history);

        await tester.tap(find.text('Visit day 10'));
        await tester.pump();
        expect(find.text('Visit day 9'), findsOneWidget);
        expect(
          quickAddExplicitDiaryDate(router.state, container, database),
          manual,
        );
        tap.open(location);
        await tester.pump();
        expect(find.text('Visit day 9'), findsOneWidget);

        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Home root'), findsOneWidget);
        expect(container.read(selectedLogDateProvider), history);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'photo route keeps current explicit choice inside one owner scope',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final foreign = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: "different-photo-owner",
      );
      addTearDown(database.close);
      addTearDown(foreign.close);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          diaryDayPolicyProvider.overrideWithValue(
            const AsyncData(DiaryDayPolicy.calendar()),
          ),
        ],
      );
      addTearDown(container.dispose);
      final rootHistory = DateTime(2026, 10, 3);
      final initialDate = DateTime(2026, 10, 10);
      final selectedDate = DateTime(2026, 10, 9);
      final occurredAt = DateTime.utc(2026, 10, 11, 1, 30);
      final photo = DiaryMealPhotoRoute(
        day: DiaryRouteDay(date: initialDate, database: database),
        image: XFile('synthetic-photo.jpg'),
        occurredAt: occurredAt,
      );
      container.read(selectedLogDateProvider.notifier).state = rootHistory;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: DiaryRouteDay.wrap(
              photo,
              Consumer(
                builder: (_, ref, _) => Scaffold(
                  body: TextButton(
                    onPressed: () =>
                        ref.read(selectedLogDateProvider.notifier).state =
                            selectedDate,
                    child: const Text('Choose day'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        DiaryRouteDay.fromExtra(photo)?.selectedDateFor(database),
        initialDate,
      );
      await tester.tap(find.text('Choose day'));
      await tester.pump();
      expect(
        DiaryRouteDay.fromExtra(photo)?.selectedDateFor(database),
        selectedDate,
      );
      expect(DiaryRouteDay.fromExtra(photo)?.selectedDateFor(foreign), isNull);
      expect(photo.occurredAt, occurredAt);
      expect(container.read(selectedLogDateProvider), rootHistory);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
