import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/router/bil_quick_add_presenter.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/features/daily_log/daily_body_context_page.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  testWidgets('Quick Add keeps the active diary day from the action tap', (
    tester,
  ) async {
    final fixture = await _Fixture.start(tester);
    for (final (label, action) in const [
      ('Log food', null),
      ('Scan barcode', 'barcode'),
      ('Log food by voice', 'voice'),
    ]) {
      fixture.router.go('/dashboard');
      fixture.clock = DateTime.utc(2026, 10, 11, 3, 59);
      await tester.pumpAndSettle();
      await fixture.tapQuickAdd(tester, label);
      fixture.clock = DateTime.utc(2026, 10, 11, 4, 1);
      await tester.pumpAndSettle();

      final route = fixture.router.state;
      expect(route.uri.path, '/daily-log');
      expect(route.uri.queryParameters['foodLog'], '1');
      expect(route.uri.queryParameters['action'], action);
      expect(route.uri.queryParameters['from'], '/dashboard');
      expect(
        DiaryRouteDay.fromExtra(
          route.extra,
        )?.selectedAssignmentFor(fixture.database)?.source,
        DiaryDaySource.customCutoff,
      );
      expect(fixture.router.canPop(), isTrue);
      expect(find.text('Diary day: 2026-10-10'), findsOneWidget);
      expect(fixture.container.read(selectedLogDateProvider), _rootHistory);
    }
  });

  testWidgets('a manual choice of the displayed day is retained by Quick Add', (
    tester,
  ) async {
    final fixture = await _Fixture.start(tester);
    await fixture.tapQuickAdd(tester, 'Log food');
    await tester.pumpAndSettle();
    expect(find.text('Diary day: 2026-10-10'), findsOneWidget);
    await tester.tap(find.text('Choose displayed day'));
    await tester.pumpAndSettle();
    await fixture.tapQuickAdd(tester, 'Log food');
    await tester.pumpAndSettle();
    expect(
      DiaryRouteDay.fromExtra(
        fixture.router.state.extra,
      )?.selectedAssignmentFor(fixture.database)?.source,
      DiaryDaySource.explicitSelection,
    );
    expect(find.text('Diary day: 2026-10-10'), findsOneWidget);
  });

  testWidgets('Quick Add notes return to the inherited historical diary day', (
    tester,
  ) async {
    final fixture = await _Fixture.start(tester);
    final day = DateTime(2026, 10, 7);
    fixture.router.go(
      '/daily-log',
      extra: DiaryRouteDay(date: day, database: fixture.database),
    );
    await tester.pumpAndSettle();
    expect(find.text('Diary day: 2026-10-07'), findsOneWidget);
    await fixture.tapQuickAdd(tester, 'Daily notes');
    await tester.pumpAndSettle();

    final notes = fixture.router.state;
    expect(notes.uri.path, '/daily-log/body-context');
    expect(notes.uri.queryParameters['from'], '/daily-log');
    expect(fixture.router.canPop(), isFalse);
    expect(
      DiaryRouteDay.fromExtra(notes.extra)?.selectedDateFor(fixture.database),
      day,
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(fixture.router.state.uri.path, '/daily-log');
    expect(find.text('Diary day: 2026-10-07'), findsOneWidget);
    expect(fixture.container.read(selectedLogDateProvider), _rootHistory);
  });
}

final _rootHistory = DateTime(2026, 10, 3);

class _Fixture {
  _Fixture()
    : database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'quick-add-diary-owner',
      );

  final AppDatabase database;
  late final ProviderContainer container;
  late final GoRouter router;
  DateTime clock = DateTime.utc(2026, 10, 11, 3, 59);

  static Future<_Fixture> start(WidgetTester tester) async {
    final fixture = _Fixture();
    fixture.container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(fixture.database),
        selectedLogDateProvider.overrideWith((_) => _rootHistory),
        selectedDailyLogProvider.overrideWithValue(const AsyncData(null)),
        dailyLogCalendarClockProvider.overrideWithValue(() => fixture.clock),
        diaryDayPolicyProvider.overrideWithValue(
          AsyncData(
            DiaryDayPolicy.custom(
              zoneId: tz.UTC.name,
              cutoffMinutes: 4 * 60,
              locationForId: (_) => tz.UTC,
            ),
          ),
        ),
      ],
    );
    fixture.router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        for (final path in ['/dashboard', '/daily-log'])
          GoRoute(
            path: path,
            builder: (_, state) => DiaryRouteDay.wrap(
              state.extra,
              Consumer(
                builder: (context, ref, _) => Scaffold(
                  body: Column(
                    children: [
                      Text(
                        'Diary day: ${dayKeyFor(ref.watch(selectedLogDateProvider))}',
                      ),
                      FilledButton(
                        onPressed: () =>
                            showBilQuickAdd(context, originPath: path),
                        child: const Text('Open Quick Add'),
                      ),
                      if (path == '/daily-log')
                        TextButton(
                          onPressed: () => selectDiaryDate(
                            ref,
                            ref.read(selectedLogDateProvider),
                          ),
                          child: const Text('Choose displayed day'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        GoRoute(
          path: '/daily-log/body-context',
          builder: (_, state) => DiaryRouteDay.wrap(
            state.extra,
            DailyBodyContextPage(returnPath: state.uri.queryParameters['from']),
          ),
        ),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.router.dispose();
      fixture.container.dispose();
      await fixture.database.close();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: fixture.container,
        child: MaterialApp.router(
          routerConfig: fixture.router,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    return fixture;
  }

  Future<void> tapQuickAdd(WidgetTester tester, String label) async {
    await tester.tap(find.text('Open Quick Add'));
    await tester.pumpAndSettle();
    final action = find.text(label);
    await tester.ensureVisible(action);
    await tester.tap(action);
  }
}
