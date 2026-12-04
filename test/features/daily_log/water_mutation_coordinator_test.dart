import 'dart:async';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/daily_log/water_mutation_coordinator.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final class _ControlledWaterRepository extends WaterRepository {
  _ControlledWaterRepository(super.database);

  Completer<void>? pendingDelete;
  int deleteCalls = 0;

  @override
  Future<void> delete(int id) async {
    deleteCalls += 1;
    final pending = Completer<void>();
    pendingDelete = pending;
    await pending.future;
  }
}

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() => database.close());

  test(
    'selected diary day preserves the event instant and existing stored assignments',
    () async {
      final repository = WaterRepository(database);
      final occurredAt = DateTime(2026, 3, 29, 1, 30, 45);
      final selected = DateTime(2026, 3, 28);
      await database
          .into(database.waterEntries)
          .insert(
            WaterEntriesCompanion.insert(
              occurredAt: occurredAt,
              dayKey: '2026-03-27',
              amountMl: 100,
            ),
          );
      final legacy = await database.select(database.waterEntries).getSingle();
      final coordinator = WaterMutationCoordinator(onBusyChanged: (_) {});

      expect(
        await coordinator.add(
          repository: repository,
          occurredAt: occurredAt,
          diaryDate: selected,
          amountMl: 350,
        ),
        WaterMutationOutcome.success,
      );
      final reloaded = WaterRepository(database);
      final row = (await reloaded.watchForDay(selected).first).single;
      expect(row.occurredAt.isAtSameMomentAs(occurredAt), isTrue);
      expect(row.dayKey, '2026-03-28');
      expect(await reloaded.totalForDay(selected), 350);
      expect(await reloaded.totalForDay(occurredAt), 0);
      expect(
        (await database.select(database.waterEntries).get()).singleWhere(
          (entry) => entry.id == legacy.id,
        ),
        legacy,
      );
      await reloaded.delete(row.id);
      expect(await reloaded.totalForDay(selected), 0);
      expect(await reloaded.totalForDay(DateTime(2026, 3, 27)), 100);
    },
  );

  test(
    'water without an explicit diary day retains calendar assignment',
    () async {
      final repository = WaterRepository(database);
      final occurredAt = DateTime(2026, 11, 1, 12, 14, 37);
      await repository.add(occurredAt: occurredAt, amountMl: 250);
      final row = await database.select(database.waterEntries).getSingle();
      expect(row.dayKey, '2026-11-01');
      expect(row.occurredAt.isAtSameMomentAs(occurredAt), isTrue);
      expect(await repository.totalForDay(occurredAt), 250);
    },
  );

  test(
    'the visit check holds the mutation slot and a rejected visit writes nothing',
    () async {
      final repository = WaterRepository(database);
      final date = DateTime(2026, 8, 14, 10);
      final check = Completer<bool>();
      final coordinator = WaterMutationCoordinator(onBusyChanged: (_) {});
      final first = coordinator.add(
        repository: repository,
        occurredAt: date,
        amountMl: 237,
        canWrite: () => check.future,
      );

      expect(coordinator.busy, isTrue);
      expect(
        await coordinator.add(
          repository: repository,
          occurredAt: date,
          amountMl: 237,
        ),
        WaterMutationOutcome.alreadyBusy,
      );
      check.complete(false);
      expect(await first, WaterMutationOutcome.skipped);
      expect(coordinator.busy, isFalse);
      expect(await repository.totalForDay(date), 0);
    },
  );

  test('pending mutation is single-flight and unlocks after failure', () async {
    final repository = _ControlledWaterRepository(database);
    final busyStates = <bool>[];
    final coordinator = WaterMutationCoordinator(onBusyChanged: busyStates.add);

    final first = coordinator.delete(repository: repository, id: 1);
    expect(coordinator.busy, isTrue);
    final duplicate = await coordinator.delete(repository: repository, id: 1);
    expect(duplicate, WaterMutationOutcome.alreadyBusy);
    expect(repository.deleteCalls, 1);

    repository.pendingDelete!.completeError(StateError('write failed'));
    expect(await first, WaterMutationOutcome.failure);
    expect(coordinator.busy, isFalse);
    expect(busyStates, [true, false]);
  });

  test(
    'successful delete persists when the repository is reconstructed',
    () async {
      final repository = WaterRepository(database);
      final date = DateTime(2026, 8, 14, 10);
      final id = await repository.add(occurredAt: date, amountMl: 350);
      final coordinator = WaterMutationCoordinator(onBusyChanged: (_) {});

      expect(
        await coordinator.delete(repository: repository, id: id),
        WaterMutationOutcome.success,
      );
      final reloaded = WaterRepository(database);
      expect(await reloaded.totalForDay(date), 0);
      expect(await reloaded.watchForDay(date).first, isEmpty);
    },
  );
}
