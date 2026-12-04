import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/diary_day_sync_intents.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_closed_diary_day.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final date = DateTime(2026, 12, 3);

  test(
    'an empty calendar day retains the exact explicit close and reopen witness',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'owner',
      );
      addTearDown(db.close);
      final repo = DailyLogRepository(db);
      final intents = DiaryDaySyncIntents(db);

      await repo.startDay(date);
      expect(await intents.pending(), isEmpty);
      await repo.closeDay(date);
      final day = (await repo.getForDay(date))!;
      final close = (await intents.pending()).single;
      expect(close.mutation, 'close');
      expect(close.dayUuid, day.uuid);
      expect(close.dayKey, day.dayKey);
      expect(close.occurredAt.isAtSameMomentAs(day.closedAt!), isTrue);
      expect(close.previousCloseTransitionId, isNull);

      await intents.acknowledge(close);
      expect(await intents.pending(), isEmpty);
      await repo.reopenDay(date);
      final reopen = (await intents.pending()).single;
      expect(reopen.mutation, 'reopen');
      expect(reopen.previousCloseTransitionId, close.transitionId);
      expect(
        reopen.previousClosedAt!.isAtSameMomentAs(close.occurredAt),
        isTrue,
      );
      expect(reopen.transitionId, isNot(close.transitionId));
      await intents.acknowledge(close);
      expect(await intents.pending(), [reopen]);
    },
  );

  test(
    'existing closed history stays untouched until an actual explicit reopen',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'owner',
      );
      addTearDown(db.close);
      final repo = DailyLogRepository(db);
      final intents = DiaryDaySyncIntents(db);

      await repo.startDay(date);
      await db
          .update(db.dailyLogs)
          .write(
            DailyLogsCompanion(
              lifecycleState: const Value('closed'),
              closedAt: Value(date.add(const Duration(hours: 6))),
              notes: const Value('Keep this older note'),
            ),
          );
      expect(await intents.pending(), isEmpty);
      await repo.reopenDay(date);
      final reopen = (await intents.pending()).single;
      expect(reopen.mutation, 'reopen');
      expect(reopen.previousCloseTransitionId, isNull);
      expect(reopen.previousClosedAt, isNotNull);
      expect((await repo.getForDay(date))?.notes, 'Keep this older note');
      await repo.reopenDay(date);
      expect(await intents.pending(), [reopen]);
    },
  );

  test('guest diary transitions stay local', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DailyLogRepository(db);
    final intents = DiaryDaySyncIntents(db);

    await repo.startDay(date);
    await repo.closeDay(date);
    expect((await repo.readLedger(date)).state, DayLifecycleState.closed);
    await repo.reopenDay(date);
    expect((await repo.readLedger(date)).state, DayLifecycleState.open);
    expect(await intents.pending(), isEmpty);
  });

  test(
    'closed-day wire preserves empty membership, known zero and unknown totals',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'owner',
      );
      addTearDown(db.close);
      final repo = DailyLogRepository(db);
      final intents = DiaryDaySyncIntents(db);
      await repo.startDay(date);
      await repo.closeDay(date);
      await db
          .update(db.dailyLogs)
          .write(
            const DailyLogsCompanion(
              calories: Value(0),
              notes: Value('Device-local note'),
            ),
          );
      final intent = (await intents.pending()).single;
      final wire = CloudClosedDiaryDay.capture(
        ownerId: 'owner',
        recordId: 'a' * 64,
        keyId: 'key',
        day: (await repo.getForDay(date))!,
        intent: intent,
        acceptedMealFingerprints: const [],
      )!;
      expect(wire.mealFingerprints, isEmpty);
      expect(wire.totals?['calories'], 0);
      expect(wire.totals?['carbs'], isNull);
      expect(wire.data.toString(), isNot(contains('Device-local note')));
      expect(
        () => CloudClosedDiaryDay.decode(
          wire.data,
          ownerId: 'other',
          recordId: 'a' * 64,
          keyId: 'key',
          mutation: 'close',
        ),
        throwsFormatException,
      );
      expect(
        () => CloudClosedDiaryDay.decode(
          {
            ...wire.data,
            'meal_fingerprints': ['b' * 64, 'b' * 64],
          },
          ownerId: 'owner',
          recordId: 'a' * 64,
          keyId: 'key',
          mutation: 'close',
        ),
        throwsFormatException,
      );

      await repo.reopenDay(date);
      final reopen = CloudClosedDiaryDay.capture(
        ownerId: 'owner',
        recordId: 'a' * 64,
        keyId: 'key',
        day: (await repo.getForDay(date))!,
        intent: (await intents.pending()).single,
        acceptedMealFingerprints: const [],
      )!;
      expect(reopen.mutation, 'reopen');
      expect(reopen.previousId, intent.transitionId);
      expect(
        reopen.previousClosedAt?.isAtSameMomentAs(wire.occurredAt),
        isTrue,
      );
      expect(reopen.totals, isNull);

      final peer = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'owner',
      );
      addTearDown(peer.close);
      final peerRepo = DailyLogRepository(peer);
      await peerRepo.save(
        date: date,
        notes: 'Peer note',
        sleepHours: 7,
        steps: 1234,
        exerciseNotes: 'Peer workout',
      );
      expect(
        await wire.install(
          database: peer,
          ownerId: 'owner',
          ownerIsCurrent: () => true,
          acceptedMealFingerprints: ['b' * 64],
        ),
        isFalse,
      );
      expect((await peerRepo.getForDay(date))?.closedAt, isNull);
      expect(
        await wire.install(
          database: peer,
          ownerId: 'owner',
          ownerIsCurrent: () => true,
          acceptedMealFingerprints: const [],
        ),
        isTrue,
      );
      final closed = (await peerRepo.getForDay(date))!;
      expect(closed.calories, 0);
      expect(closed.carbs, isNull);
      expect(closed.notes, 'Peer note');
      expect(closed.sleepHours, 7);
      expect(closed.steps, 1234);
      expect(closed.exerciseNotes, 'Peer workout');
      expect(
        await reopen.install(
          database: peer,
          ownerId: 'owner',
          ownerIsCurrent: () => true,
          acceptedMealFingerprints: const [],
          knownCloseTransitionId: 'other',
        ),
        isFalse,
      );
      expect(
        await reopen.install(
          database: peer,
          ownerId: 'owner',
          ownerIsCurrent: () => true,
          acceptedMealFingerprints: const [],
          knownCloseTransitionId: intent.transitionId,
        ),
        isTrue,
      );
      final reopened = (await peerRepo.getForDay(date))!;
      expect(reopened.closedAt, isNull);
      expect(reopened.notes, 'Peer note');
      expect(await DiaryDaySyncIntents(peer).pending(), isEmpty);
    },
  );
}
