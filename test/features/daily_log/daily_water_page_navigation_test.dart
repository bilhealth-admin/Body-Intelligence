import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/diary_day_evidence_store.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_water_page.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_input_sections.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('water shortcut records chosen units on the selected day', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    const timeZoneChannel = MethodChannel('flutter_timezone');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      timeZoneChannel,
      (_) async => {'identifier': 'Asia/Amman'},
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(timeZoneChannel, null),
    );
    final repository = _RetryWaterEditRepository(database);
    final selectedDate = DateTime(2026, 8, 21);
    final rootHistory = DateTime(2026, 8, 19);
    final eventInstant = DateTime(2026, 8, 25, 1, 4, 37);
    final router = GoRouter(
      initialLocation: '/daily-log',
      routes: [
        GoRoute(
          path: '/daily-log',
          builder: (_, state) => DiaryRouteDay.wrap(
            state.extra,
            Scaffold(
              body: Consumer(
                builder: (context, ref, _) => DailyWaterShortcut(
                  entries: ref.watch(dailyWaterProvider),
                  onTap: () => context.go(
                    '/daily-log/water?from=/daily-log',
                    extra: DiaryRouteDay.fromSelection(context, ref),
                  ),
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/daily-log/water',
          builder: (_, state) => DiaryRouteDay.wrap(
            state.extra,
            DailyWaterPage(returnPath: state.uri.queryParameters['from']),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          waterRepositoryProvider.overrideWithValue(repository),
          dailyLogCalendarClockProvider.overrideWithValue(() => eventInstant),
          selectedLogDateProvider.overrideWith((_) => rootHistory),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final root = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
      listen: false,
    );
    router.go(
      '/daily-log',
      extra: DiaryRouteDay(date: selectedDate, database: database),
    );
    await tester.pumpAndSettle();

    final shortcut = find.byKey(const Key('daily-log-water-shortcut'));
    expect(shortcut, findsOneWidget);
    expect(
      tester.getSize(
        find.descendant(
          of: shortcut,
          matching: find.byKey(const Key('bil-crystal-arrow-bubble')),
        ),
      ),
      const Size.square(32),
    );
    final shortcutArtwork = find.byKey(const Key('daily-water-shortcut-art'));
    expect(tester.getSize(shortcutArtwork), const Size.square(40));
    expect(find.byKey(const Key('daily-log-water-section')), findsNothing);

    await tester.tap(find.byKey(const Key('daily-log-water-shortcut')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('daily-water-page')), findsOneWidget);
    final empty = find.byKey(const Key('daily-water-empty'));
    final emptyAdd = find.byKey(const Key('daily-water-empty-add'));
    expect(empty, findsOneWidget);
    expect(emptyAdd.hitTestable(), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Water total: 0 ml'), findsNothing);
    final emptyArtwork = find.byKey(const Key('daily-water-empty-art'));
    expect(tester.getSize(emptyArtwork), const Size.square(112));

    await tester.tap(emptyAdd);
    await tester.pumpAndSettle();
    expect(empty, findsNothing);
    expect(await repository.totalForDay(selectedDate), 0);
    expect(find.byKey(const Key('daily-log-water-section')), findsOneWidget);
    expect(find.text('Water total: 0 ml'), findsNothing);
    final entryArtwork = find.byKey(const Key('daily-water-entry-art'));
    expect(tester.getSize(entryArtwork), const Size(64, 52));

    await tester.tap(find.widgetWithText(ActionChip, '+250 ml'));
    await tester.pumpAndSettle();
    expect(await repository.totalForDay(selectedDate), 250);
    expect(find.text('Water total: 250 ml'), findsOneWidget);

    final unit = find.byKey(const Key('daily-log-water-unit'));
    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('US fl oz').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, '+8 US fl oz'));
    await tester.pumpAndSettle();
    expect(await repository.totalForDay(selectedDate), 487);

    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('L').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '٠٫٣٥');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('daily_log_add_water_action')));
    await tester.pumpAndSettle();
    expect(await repository.totalForDay(selectedDate), 837);
    final savedEntries = (await tester.runAsync(
      () => database.select(database.waterEntries).get(),
    ))!;
    expect(savedEntries, hasLength(3));
    expect(savedEntries.every((row) => row.dayKey == '2026-08-21'), isTrue);
    final store = DiaryDayEvidenceStore(database);
    final evidence = (await tester.runAsync(
      () => Future.wait(
        savedEntries.map(
          (row) => store.read(DiaryDayEvidenceKind.water, row.uuid),
        ),
      ),
    ))!;
    for (final entry in evidence) {
      expect(entry?.dayKey, '2026-08-21');
      expect(entry?.eventInstant, eventInstant.toUtc());
      expect(entry?.observedZoneId, 'Asia/Amman');
    }
    expect(
      savedEntries.every(
        (row) => row.occurredAt.isAtSameMomentAs(eventInstant),
      ),
      isTrue,
      reason:
          'Selecting a historical diary day cannot rewrite the event clock.',
    );
    expect(await repository.totalForDay(eventInstant), 0);
    expect(find.text('Water total: 0.837 L'), findsOneWidget);
    expect(
      await repository.totalForDay(selectedDate.add(const Duration(days: 1))),
      0,
    );

    final original = savedEntries.firstWhere((row) => row.amountMl == 250);
    final editButton = find.byKey(ValueKey('daily-water-edit-${original.id}'));
    await tester.ensureVisible(editButton);
    await tester.tap(editButton);
    await tester.pumpAndSettle();
    final edit = find.byKey(const Key('daily-water-edit-amount'));
    final editSave = find.widgetWithText(FilledButton, 'Save');
    await tester.enterText(edit, '٠');
    await tester.tap(editSave);
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a water amount from 1 to 5000 ml.'),
      findsOneWidget,
    );
    expect(await repository.totalForDay(selectedDate), 837);
    await tester.enterText(edit, '٠٫٣٥');
    await tester.tap(editSave);
    await tester.pumpAndSettle();
    expect(edit, findsOneWidget);
    expect(find.text('٠٫٣٥'), findsOneWidget);
    expect(find.text('Water could not be saved. Try again.'), findsOneWidget);
    expect(await repository.totalForDay(selectedDate), 837);
    expect(repository.attemptedAmounts, [350]);

    await tester.tap(editSave);
    await tester.pumpAndSettle();
    expect(edit, findsNothing);
    expect(repository.attemptedAmounts, [350, 350]);
    expect(find.text('Water total: 0.937 L'), findsOneWidget);
    final updated = (await tester.runAsync(
      () => database.select(database.waterEntries).get(),
    ))!.singleWhere((row) => row.id == original.id);
    expect(updated.uuid, original.uuid);
    expect(updated.dayKey, original.dayKey);
    expect(updated.occurredAt, original.occurredAt);
    expect(updated.revision, original.revision + 1);
    final preserved = await tester.runAsync(
      () => store.read(DiaryDayEvidenceKind.water, original.uuid),
    );
    expect(preserved?.eventInstant, eventInstant.toUtc());

    final back = find.byType(BackButton);
    final backTarget = tester.getRect(back);
    expect(backTarget.width, greaterThanOrEqualTo(48));
    expect(backTarget.height, greaterThanOrEqualTo(48));
    expect(
      tester.getSize(
        find.descendant(
          of: back,
          matching: find.byKey(const Key('bil-crystal-arrow-bubble')),
        ),
      ),
      const Size.square(40),
    );
    await tester.tapAt(Offset(backTarget.center.dx, backTarget.top + 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('daily-log-water-shortcut')), findsOneWidget);
    expect(find.text('937 ml'), findsOneWidget);
    expect(root.read(selectedLogDateProvider), rootHistory);
    expect(
      find.text('Today: 937 ml'),
      findsNothing,
      reason: 'A historical selected day must not be labelled Today',
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(Duration.zero);
    await tester.idle();
    router.dispose();
    await database.close();
    await tester.pump();
  });

  testWidgets(
    'a pending water write retires when the diary visit changes back',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final water = _RecordingWaterRepository(database);
      final day = DateTime(2026, 8, 20);
      final ledger = _PausingWaterLedger(database);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          waterRepositoryProvider.overrideWithValue(water),
          dailyLogRepositoryProvider.overrideWithValue(ledger),
          diaryDayPolicyProvider.overrideWithValue(
            const AsyncData(DiaryDayPolicy.calendar()),
          ),
          dailyLogCalendarClockProvider.overrideWithValue(
            () => DateTime(2026, 8, 21, 22),
          ),
          selectedLogDateProvider.overrideWith((_) => day),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: DailyWaterPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily-water-empty-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, '+250 ml'));
      await tester.pump();
      expect(ledger.requested, isTrue);

      container.read(selectedLogDateProvider.notifier).state = DateTime(
        2026,
        8,
        19,
      );
      await tester.pump();
      container.read(selectedLogDateProvider.notifier).state = day;
      await tester.pump();
      ledger.release.complete();
      await tester.pumpAndSettle();

      expect(water.writeCount, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.idle();
      container.dispose();
      await database.close();
      await tester.pump();
    },
  );
}

class _PausingWaterLedger extends DailyLogRepository {
  _PausingWaterLedger(super.database);

  final release = Completer<void>();
  bool requested = false;

  @override
  Future<AuthoritativeDailyLedger> readLedger(DateTime date) async {
    requested = true;
    await release.future;
    return AuthoritativeDailyLedger(
      date: date,
      state: DayLifecycleState.open,
      weightKg: null,
      calories: null,
      protein: null,
      carbohydrates: null,
      fat: null,
      fiber: null,
      netCarbohydrates: null,
      evidenceCompleteness: 0,
    );
  }
}

class _RecordingWaterRepository extends WaterRepository {
  _RecordingWaterRepository(super.database);

  int writeCount = 0;

  @override
  Stream<List<WaterEntry>> watchForDay(DateTime date) => Stream.value(const []);

  @override
  Future<int> add({
    required DateTime occurredAt,
    required int amountMl,
    DateTime? diaryDate,
  }) async {
    return ++writeCount;
  }
}

class _RetryWaterEditRepository extends WaterRepository {
  _RetryWaterEditRepository(super.database);

  final attemptedAmounts = <int>[];

  @override
  Future<void> updateAmount({
    required WaterEntry entry,
    required int amountMl,
    bool Function()? isCurrent,
  }) async {
    attemptedAmounts.add(amountMl);
    if (attemptedAmounts.length == 1) throw StateError('Temporary failure');
    await super.updateAmount(
      entry: entry,
      amountMl: amountMl,
      isCurrent: isCurrent,
    );
  }
}
