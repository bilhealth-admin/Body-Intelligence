import 'dart:async';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../database/date_keys.dart';
import '../../features/daily_log/domain/diary_day_evidence.dart';
import '../../features/cloud_platform/services/diary_event_capture.dart';
import '../../features/cloud_platform/services/diary_event_sync_codec.dart';
import 'diary_day_evidence_store.dart';
import 'apple_health_water_projection.dart';

class WaterRepository {
  WaterRepository(this._database, [this._appleHealth]);

  final AppDatabase _database;
  final AppleHealthWaterProjection? _appleHealth;

  /// Only the ordinary current-day Water UI opts into Apple Health export.
  /// Older dates and the watch, Coach and restore paths use the local methods.
  Future<int> recordManualWater({
    required DateTime occurredAt,
    required int amountMl,
    required DateTime? diaryDate,
    required DiaryDayEvidence? evidence,
    required bool exportCurrentEvent,
    bool Function()? isCurrent,
  }) async {
    final projection = _appleHealth;
    final epoch = exportCurrentEvent ? await projection?.activeEpoch() : null;
    void requireCurrent() {
      if (isCurrent?.call() == false || projection?.isCurrent() == false) {
        throw StateError('Water diary visit changed');
      }
    }

    Future<int> write() => evidence == null
        ? add(occurredAt: occurredAt, amountMl: amountMl, diaryDate: diaryDate)
        : addRecorded(
            occurredAt: occurredAt,
            amountMl: amountMl,
            diaryDate: diaryDate,
            evidence: evidence,
          );

    requireCurrent();
    if (projection == null || epoch == null) return write();
    final id = await _database.transaction(() async {
      requireCurrent();
      final id = await write();
      final row = await (_database.select(
        _database.waterEntries,
      )..where((row) => row.id.equals(id))).getSingle();
      requireCurrent();
      await projection.stageSave(row, epoch);
      requireCurrent();
      return id;
    });
    unawaited(projection.flush());
    return id;
  }

  /// Keeps the event instant separate from an explicitly selected diary day.
  /// Existing callers retain calendar-day assignment when [diaryDate] is absent.
  Future<int> add({
    required DateTime occurredAt,
    required int amountMl,
    DateTime? diaryDate,
  }) {
    _validateAmount(amountMl);
    return _database
        .into(_database.waterEntries)
        .insert(
          WaterEntriesCompanion.insert(
            occurredAt: occurredAt,
            dayKey: dayKeyFor(diaryDate ?? occurredAt),
            amountMl: amountMl,
          ),
        );
  }

  /// Corrects the quantity of the same event and preserves its day evidence.
  Future<void> updateAmount({
    required WaterEntry entry,
    required int amountMl,
    bool Function()? isCurrent,
  }) async {
    _validateAmount(amountMl);
    final projection = _appleHealth;
    final epoch = await projection?.activeEpoch();
    void requireCurrent() {
      if (isCurrent?.call() == false || projection?.isCurrent() == false) {
        throw StateError('Water diary visit changed');
      }
    }

    final pending = await _database.transaction(() async {
      requireCurrent();
      final existing =
          await (_database.select(_database.waterEntries)..where(
                (row) =>
                    row.id.equals(entry.id) &
                    row.uuid.equals(entry.uuid) &
                    row.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (existing == null ||
          existing.revision != entry.revision ||
          existing.amountMl != entry.amountMl ||
          existing.dayKey != entry.dayKey ||
          !existing.occurredAt.isAtSameMomentAs(entry.occurredAt) ||
          !existing.updatedAt.isAtSameMomentAs(entry.updatedAt)) {
        throw StateError('Water entry changed during editing');
      }
      if (existing.amountMl == amountMl) return false;
      final logs = _database.dailyLogs;
      final closed =
          await (_database.selectOnly(logs)
                ..addColumns([logs.id])
                ..where(
                  logs.dayKey.equals(existing.dayKey) &
                      logs.lifecycleState.equals('closed'),
                ))
              .getSingleOrNull();
      if (closed != null) throw StateError('The water entry day is closed');
      requireCurrent();
      final revision = existing.revision + 1;
      await (_database.update(
        _database.waterEntries,
      )..where((row) => row.id.equals(existing.id))).write(
        WaterEntriesCompanion(
          amountMl: Value(amountMl),
          updatedAt: Value(DateTime.now()),
          revision: Value(revision),
          syncStatus: const Value('local'),
        ),
      );
      final staged =
          projection != null &&
          epoch != null &&
          await projection.stageEdit(
            existing.copyWith(revision: revision),
            epoch,
          );
      requireCurrent();
      return staged;
    });
    if (pending) unawaited(projection!.flush());
  }

  static void _validateAmount(int amountMl) {
    if (amountMl <= 0 || amountMl > 5000) {
      throw ArgumentError.value(
        amountMl,
        'amountMl',
        'Must be between 1 and 5000',
      );
    }
  }

  Future<int> totalForDay(DateTime date) async {
    final amount = _database.waterEntries.amountMl.sum();
    final query = _database.selectOnly(_database.waterEntries)
      ..addColumns([amount])
      ..where(
        _database.waterEntries.dayKey.equals(dayKeyFor(date)) &
            _database.waterEntries.deletedAt.isNull(),
      );
    return (await query.getSingle()).read(amount) ?? 0;
  }

  /// The evidence and water entry commit or roll back together.
  Future<int> addRecorded({
    required DateTime occurredAt,
    required int amountMl,
    DateTime? diaryDate,
    required DiaryDayEvidence evidence,
  }) => _database.transaction(() async {
    if (occurredAt.toUtc() != evidence.eventInstant) {
      throw StateError('Diary day evidence does not match the water event');
    }
    final id = await add(
      occurredAt: occurredAt,
      amountMl: amountMl,
      diaryDate: diaryDate,
    );
    final row = await (_database.select(
      _database.waterEntries,
    )..where((row) => row.id.equals(id))).getSingle();
    await DiaryDayEvidenceStore(_database).insertInCurrentTransaction(
      kind: DiaryDayEvidenceKind.water,
      eventUuid: row.uuid,
      storedDayKey: row.dayKey,
      evidence: evidence,
    );
    await DiaryEventCapture(_database).recordPutInCurrentTransaction(
      scope: DiaryEventSyncScope.waterEvidence,
      eventUuid: row.uuid,
      evidence: evidence,
    );
    return id;
  });

  Stream<List<WaterEntry>> watchForDay(DateTime date) {
    return (_database.select(_database.waterEntries)
          ..where(
            (row) =>
                row.dayKey.equals(dayKeyFor(date)) & row.deletedAt.isNull(),
          )
          ..orderBy([(row) => OrderingTerm.asc(row.occurredAt)]))
        .watch();
  }

  Stream<List<WaterEntry>> watchAll() {
    return (_database.select(_database.waterEntries)
          ..where((row) => row.deletedAt.isNull())
          ..orderBy([(row) => OrderingTerm.asc(row.occurredAt)]))
        .watch();
  }

  Future<void> delete(int id) async {
    final projection = _appleHealth;
    final pending = await _database.transaction(() async {
      if (projection?.isCurrent() == false) {
        throw StateError('Water owner changed');
      }
      final existing = await (_database.select(
        _database.waterEntries,
      )..where((row) => row.id.equals(id))).getSingleOrNull();
      if (existing == null) throw StateError('Water entry $id does not exist');
      await (_database.update(
        _database.waterEntries,
      )..where((row) => row.id.equals(id))).write(
        WaterEntriesCompanion(
          deletedAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
          revision: Value(existing.revision + 1),
          syncStatus: const Value('pendingDelete'),
        ),
      );
      if (existing.deletedAt == null) {
        await retireEvidenceInCurrentTransaction(existing.uuid);
      }
      final staged = await projection?.stageDelete(existing) ?? false;
      if (projection?.isCurrent() == false) {
        throw StateError('Water owner changed');
      }
      return staged;
    });
    if (pending) unawaited(projection!.flush());
  }

  /// The Coach compensation path retains its existing CAS write and shares
  /// the corresponding evidence retirement in that same transaction.
  Future<void> retireEvidenceInCurrentTransaction(
    String uuid, {
    bool requireAdmission = false,
  }) async {
    final store = DiaryDayEvidenceStore(_database);
    var hasEvidence = false;
    if (!requireAdmission) {
      try {
        hasEvidence =
            await store.read(DiaryDayEvidenceKind.water, uuid) != null;
      } on FormatException {
        // The user can still delete a local row with malformed old evidence.
      }
    }
    await DiaryEventCapture(_database).recordDeleteInCurrentTransaction(
      scope: DiaryEventSyncScope.waterEvidence,
      eventUuid: uuid,
      hasEvidence: hasEvidence,
      requireAdmission: requireAdmission,
    );
    await store.removeInCurrentTransaction(
      kind: DiaryDayEvidenceKind.water,
      eventUuids: [uuid],
    );
  }
}
