import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/analytics/bil_launch_event.dart';
import 'package:body_intelligence_log/app/analytics/bil_launch_qa_report.dart';
import 'package:body_intelligence_log/app/analytics/bil_local_launch_preview_runtime.dart';
import 'package:body_intelligence_log/app/analytics/bil_local_launch_qa_store.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('QA settings copy requires a separate valid participant code', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 1, 8);
    final (database, controller) = (await tester.runAsync(() async {
      final database = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
        localOwnerId: 'synthetic-private-owner',
      );
      final controller = BilLocalLaunchPreviewController(
        () => true,
        () => true,
        BilLocalLaunchQaStore(PreferencesRepository(database)),
        now: () => now,
      );
      await controller.initialize();
      await controller.setEnabled(true);
      controller.qualifiedForegroundVisit();
      controller.expectMealCommit()!();
      await controller.pendingWrite;
      return (database, controller);
    }))!;
    final channel =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final copies = <String>[];
    channel.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copies.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bilLocalLaunchPreviewProvider.overrideWithValue(controller),
          ],
          child: const MaterialApp(
            home: Scaffold(body: BilLocalLaunchPreviewTile()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final copy = find.byKey(const Key('local-launch-qa-copy-trace'));
      await tester.tap(copy);
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('local-launch-qa-participant-code'));
      final confirm = find.byKey(const Key('confirm-local-launch-qa-copy'));
      await tester.enterText(field, 'not-an-operator-code');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(copies, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(copies, isEmpty);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      const code = 'qa_0123456789abcdef0123456789abcdef';
      await tester.enterText(field, code);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      for (var step = 0; step < 20 && copies.isEmpty; step++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      final record = BilLaunchQaRecord.fromJson(jsonDecode(copies.single));
      expect(record.participantCode, code);
      expect(record.source, BilLaunchQaSource.deviceQa);
      expect(record.events, hasLength(2));
      expect(copies.single, isNot(contains('synthetic-private-owner')));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      channel.setMockMethodCallHandler(SystemChannels.platform, null);
      controller.dispose();
      await tester.runAsync(database.close);
    }
  });

  test(
    'QA returns retain verified saves across two on-disk SQLite reopens',
    () async {
      final temp = await Directory.systemTemp.createTemp('bil-launch-qa-');
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/account.sqlite');
      final openedAt = DateTime.utc(2026, 11, 15, 8);
      var now = openedAt;
      const code = 'qa_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

      Future<void> inApp(
        Future<void> Function(
          BilLocalLaunchPreviewController,
          PreferencesRepository,
        )
        exercise,
      ) async {
        final db = AppDatabase.forTesting(
          NativeDatabase(file),
          localOwnerId: 'qa-owner',
        );
        final preferences = PreferencesRepository(db);
        final controller = BilLocalLaunchPreviewController(
          () => true,
          () => true,
          BilLocalLaunchQaStore(preferences),
          now: () => now,
        );
        try {
          await controller.initialize();
          await exercise(controller, preferences);
          await controller.pendingWrite;
        } finally {
          controller.dispose();
          await db.close();
        }
      }

      await inApp((controller, preferences) async {
        controller.qualifiedForegroundVisit();
        expect(controller.expectMealCommit(), isNull);
        expect(await preferences.get(BilLocalLaunchQaStore.storageKey), isNull);
        expect(
          await controller.exportQaTrace(participantCode: code, approved: true),
          isNull,
        );

        await controller.setEnabled(true);
        expect(controller.metrics!.firstDayOpened, 0);
        controller.qualifiedForegroundVisit();
        controller
            .expectMealCommit(); // A failed save never invokes the ticket.
        await controller.pendingWrite;
        final first = await BilLocalLaunchQaStore(preferences).read();
        expect(first!.map((event) => event.name), [
          BilLaunchEventName.firstDayOpened,
        ]);

        final committed = controller.expectMealCommit()!;
        committed();
        committed();
        await controller.pendingWrite;
        final stored = jsonDecode(
          (await preferences.get(BilLocalLaunchQaStore.storageKey))!,
        );
        expect(stored['schema'], 'BIL_QA_FOOD_LOG_TRACE_V1');
        final events = stored['events'] as List;
        expect(events, hasLength(2));
        expect(
          events.every((event) => (event as Map).keys.toSet().length == 2),
          isTrue,
        );
        expect(
          await controller.exportQaTrace(
            participantCode: code,
            approved: false,
          ),
          isNull,
        );
      });

      now = openedAt.add(const Duration(days: 7));
      await inApp((controller, _) async {
        expect(controller.enabled, isTrue);
        expect(controller.metrics!.firstMealWithin24Hours, 1);
        expect(controller.metrics!.completedDay7Windows, 0);
        controller.expectMealCommit()!();
        controller.expectMealCommit()!();
        now = DateTime.utc(2026, 11, 23);
        expect(controller.metrics!.returnedAndLoggedDay7, 1);
        expect(controller.metrics!.completedDay30Windows, 0);
      });

      now = openedAt.add(const Duration(days: 30));
      await inApp((controller, preferences) async {
        expect(controller.metrics!.returnedAndLoggedDay7, 1);
        final stale = controller.expectMealCommit()!;
        controller.expectMealCommit()!();
        await controller.pendingWrite;
        expect(await BilLocalLaunchQaStore(preferences).read(), hasLength(4));
        now = DateTime.utc(2026, 12, 16);
        expect(controller.metrics!.returnedAndLoggedDay30, 1);
        final copied = (await controller.exportQaTrace(
          participantCode: code,
          approved: true,
        ))!;
        expect(copied, isNot(contains('qa-owner')));
        final record = BilLaunchQaRecord.fromJson(jsonDecode(copied));
        final aggregate = BilLaunchQaReport.aggregate(
          [record, record],
          source: BilLaunchQaSource.deviceQa,
          asOfUtc: now,
        );
        expect(aggregate.consentingParticipants, 1);
        expect(aggregate.metrics.returnedAndLoggedDay7, 1);
        expect(aggregate.metrics.returnedAndLoggedDay30, 1);
        await controller.setEnabled(false);
        expect(
          await controller.exportQaTrace(participantCode: code, approved: true),
          isNull,
        );
        stale();
        expect(controller.metrics, isNull);
        expect(await preferences.get(BilLocalLaunchQaStore.storageKey), isNull);
      });

      await inApp((controller, _) async => expect(controller.enabled, isFalse));
    },
  );

  test(
    'a second owner and a stale store cannot resurrect a cleared trace',
    () async {
      final one = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'qa-one',
      );
      final two = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'qa-two',
      );
      addTearDown(one.close);
      addTearDown(two.close);
      final preferences = PreferencesRepository(one);
      final initial = BilLocalLaunchQaStore(preferences);
      expect(await initial.read(), isNull);
      await initial.replace(const [], isCurrent: () => true);
      final stale = BilLocalLaunchQaStore(preferences);
      expect(await stale.read(), isEmpty);
      await initial.replace(null, isCurrent: () => true);
      final event = BilLaunchEvent(
        name: BilLaunchEventName.firstDayOpened,
        occurredAt: DateTime.utc(2026, 11, 15),
      );
      await expectLater(
        stale.replace([event], isCurrent: () => true),
        throwsStateError,
      );
      await expectLater(
        initial.replace([event], isCurrent: () => false),
        throwsStateError,
      );
      expect(await initial.read(), isNull);
      expect(
        await BilLocalLaunchQaStore(PreferencesRepository(two)).read(),
        isNull,
      );
    },
  );

  test('QA trace rejects malformed consent rows and payload values', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'qa-scope',
    );
    addTearDown(db.close);
    final preferences = PreferencesRepository(db);
    final store = BilLocalLaunchQaStore(preferences);
    await preferences.set(
      BilLocalLaunchQaStore.storageKey,
      jsonEncode({
        'schema': 'BIL_QA_FOOD_LOG_TRACE_V1',
        'events': [
          {
            'name': 'firstDayOpened',
            'at': '2026-11-15T00:00:00',
            'note': 'not accepted',
          },
        ],
      }),
    );
    expect(await store.read(), isNull);
    await expectLater(
      store.replace([
        BilLaunchEvent(
          name: BilLaunchEventName.campaignAttributionCaptured,
          occurredAt: DateTime.utc(2026, 11, 15),
        ),
      ], isCurrent: () => true),
      throwsFormatException,
    );
    await store.replace(null, isCurrent: () => true);
    expect(await preferences.get(BilLocalLaunchQaStore.storageKey), isNull);
  });
}
