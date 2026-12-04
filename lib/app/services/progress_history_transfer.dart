import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../data/database/app_database.dart';
import '../../data/database/database_scope.dart';
import '../../data/database/date_keys.dart';
import '../../data/database/meal_food_evidence.dart';
import '../../data/database/nutrient_evidence.dart';
import '../../data/database/unit_food_evidence.dart';
import '../../data/repositories/meal_repository.dart';
import '../../features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import '../../features/wellness/data/fasting_history_repository.dart';
import '../../features/wellness/domain/fasting_session.dart';
import '../../data/repositories/preferences_repository.dart';
import 'local_data_lifecycle_service.dart';
import 'progress_history_csv.dart';
import 'portable_workout_record.dart';

part 'progress_history_fasting_transfer.dart';
part 'progress_history_meal_import.dart';
part 'progress_history_workout_import.dart';
part 'progress_history_portable_workout_import.dart';

enum ProgressHistoryOutcome {
  insert,
  duplicate,
  conflict,
  invalid,
  unsupported,
}

final class ProgressHistoryOwnerChanged implements Exception {
  const ProgressHistoryOwnerChanged();
}

final class ProgressHistoryPreviewChanged implements Exception {
  const ProgressHistoryPreviewChanged();
}

typedef ProgressHistoryPreviewRow = ({
  ProgressHistoryInput input,
  ProgressHistoryOutcome outcome,
});

final class ProgressHistoryPreview {
  const ProgressHistoryPreview._(this.document, this.rows, this._visit);

  final ProgressHistoryDocument document;
  final List<ProgressHistoryPreviewRow> rows;
  final Object _visit;

  int count(ProgressHistoryOutcome match) =>
      rows.where((row) => row.outcome == match).length;
}

typedef ProgressHistoryImportResult = ({
  int imported,
  int duplicate,
  int conflict,
  int invalid,
  int unsupported,
});

typedef ProgressHistoryUndoResult = ({int removed, int kept});
typedef _UndoRow = ({
  ProgressHistoryKind kind,
  String uuid,
  int revision,
  String digest,
  int? updatedAtMicros,
});

final class ProgressHistoryPendingUndo {
  const ProgressHistoryPendingUndo(
    this.id,
    this.createdAt,
    this.count, {
    this.includesFasting = false,
  });

  final String id;
  final DateTime createdAt;
  final int count;
  final bool includesFasting;
}

/// A transfer instance is scoped to a single signed-in or local account visit.
/// Preview never writes. Commit recomputes collisions inside the same
/// transaction as new records and its durable target-specific undo receipt.
final class ProgressHistoryTransfer {
  ProgressHistoryTransfer(
    this.database, {
    required this.isCurrent,
    this.readConnectedWorkoutDays,
  }) : _preferences = PreferencesRepository(database);

  final AppDatabase database;
  final bool Function() isCurrent;
  final Future<Set<String>> Function(Set<String> days)?
  readConnectedWorkoutDays;
  final PreferencesRepository _preferences;
  final Object _visit = Object();
  static const _undoPreference = 'progress.history.csv.latestUndo.v1';

  void _guard() {
    if (!isCurrent()) throw const ProgressHistoryOwnerChanged();
  }

  Future<ProgressHistoryPreview> preview(ProgressHistoryDocument document) =>
      database.transaction(() => _preview(document));

  Future<ProgressHistoryPreview> _preview(
    ProgressHistoryDocument document,
  ) async {
    _guard();
    final grouped = <String, Set<String>>{};
    final weightDays = <String>{};
    final measurementDays = <String>{};
    final exerciseDays = <String>{};
    final mealSummaries = <ProgressHistoryRecord>[];
    final workouts = <ProgressHistoryRecord>[];
    final fasts = <ProgressHistoryRecord>[];
    final now = DateTime.now();
    bool invalidFast(ProgressHistoryRecord? row) =>
        row != null &&
        row.kind == ProgressHistoryKind.fasting &&
        !ProgressHistoryCsv.isValidFasting(row, now);
    for (final input in document.rows) {
      final row = input.value;
      if (row == null || invalidFast(row)) continue;
      (grouped[row.key] ??= {}).add(row.content);
      switch (row.kind) {
        case ProgressHistoryKind.weight:
          weightDays.add(row.dayKey);
        case ProgressHistoryKind.bodyMeasurement:
          measurementDays.add(row.dayKey);
        case ProgressHistoryKind.exerciseNotes:
          exerciseDays.add(row.dayKey);
        case ProgressHistoryKind.mealSummary:
          mealSummaries.add(row);
        case ProgressHistoryKind.workout:
          workouts.add(row);
        case ProgressHistoryKind.fasting:
          fasts.add(row);
      }
    }
    final existing = <String, List<String?>>{};
    for (final chunk in _chunks(weightDays)) {
      final rows = await (database.select(
        database.weightEntries,
      )..where((row) => row.dayKey.isIn(chunk))).get();
      _guard();
      for (final row in rows) {
        final current = _weight(row);
        (existing[current.key] ??= []).add(
          row.deletedAt == null ? current.content : null,
        );
      }
    }
    for (final chunk in _chunks(measurementDays)) {
      final rows = await (database.select(
        database.bodyMeasurementEntries,
      )..where((row) => row.dayKey.isIn(chunk))).get();
      _guard();
      for (final row in rows) {
        final current = _measurements(row);
        (existing[current.key] ??= []).add(
          row.deletedAt == null ? current.content : null,
        );
      }
    }
    for (final chunk in _chunks(exerciseDays)) {
      final rows = await (database.select(
        database.dailyLogs,
      )..where((row) => row.dayKey.isIn(chunk))).get();
      _guard();
      for (final row in rows) {
        if (row.exerciseNotes != null || row.lifecycleState == 'closed') {
          final notes = _exerciseNotes(row);
          (existing[notes.key] ??= []).add(
            row.exerciseNotes == null ? null : notes.content,
          );
        }
      }
    }
    if (weightDays.isNotEmpty) {
      final legacy = await (database.select(
        database.weightEntries,
      )..where((row) => row.dayKey.isNull())).get();
      _guard();
      for (final row in legacy) {
        final current = _weight(row);
        if (!weightDays.contains(current.dayKey)) continue;
        (existing[current.key] ??= []).add(
          row.deletedAt == null ? current.content : null,
        );
      }
    }
    await _readImportedMealConflicts(mealSummaries, existing);
    await _readImportedWorkoutConflicts(workouts, existing);
    var availableFastingSlots = await _readFastingConflicts(fasts, existing);
    _guard();
    final seen = <String>{};
    final preview = <ProgressHistoryPreviewRow>[];
    for (final input in document.rows) {
      final record = input.value;
      var outcome = invalidFast(record)
          ? ProgressHistoryOutcome.invalid
          : _classify(input, grouped, existing, seen);
      if (record?.kind == ProgressHistoryKind.fasting &&
          outcome == ProgressHistoryOutcome.insert) {
        if (availableFastingSlots == 0) {
          existing[record!.key] = [null];
          outcome = ProgressHistoryOutcome.conflict;
        } else {
          availableFastingSlots--;
        }
      }
      preview.add((input: input, outcome: outcome));
    }
    return ProgressHistoryPreview._(
      document,
      List.unmodifiable(preview),
      _visit,
    );
  }

  static ProgressHistoryOutcome _classify(
    ProgressHistoryInput input,
    Map<String, Set<String>> grouped,
    Map<String, List<String?>> existing,
    Set<String> seen,
  ) {
    final record = input.value;
    if (record == null) {
      return input.issue == ProgressHistoryRowIssue.unsupported
          ? ProgressHistoryOutcome.unsupported
          : ProgressHistoryOutcome.invalid;
    }
    final key = record.key;
    if (grouped[key]!.length > 1) return ProgressHistoryOutcome.conflict;
    if (existing[key] case final List<String?> current) {
      final active = current.whereType<String>().toList(growable: false);
      return active.length == 1 && active.single == record.content
          ? ProgressHistoryOutcome.duplicate
          : ProgressHistoryOutcome.conflict;
    }
    return seen.add(key)
        ? ProgressHistoryOutcome.insert
        : ProgressHistoryOutcome.duplicate;
  }

  Future<ProgressHistoryImportResult> commit(ProgressHistoryPreview approved) =>
      database.transaction(() async {
        _guard();
        if (!identical(approved._visit, _visit)) {
          throw const ProgressHistoryOwnerChanged();
        }
        final fresh = await _preview(approved.document);
        for (var index = 0; index < fresh.rows.length; index++) {
          if (fresh.rows[index].outcome != approved.rows[index].outcome) {
            throw const ProgressHistoryPreviewChanged();
          }
        }
        final inserted = <_UndoRow>[];
        for (final item in fresh.rows) {
          if (item.outcome != ProgressHistoryOutcome.insert) continue;
          _guard();
          inserted.add(await _insert(item.input.value!));
        }
        _guard();
        if (inserted.isNotEmpty) {
          await _preferences.set(
            _undoPreference,
            jsonEncode({
              'id': const Uuid().v4(),
              'createdAt': DateTime.now().toUtc().toIso8601String(),
              'rows': [
                for (final row in inserted)
                  {
                    'kind': row.kind.name,
                    'uuid': row.uuid,
                    'revision': row.revision,
                    'digest': row.digest,
                    if (row.updatedAtMicros != null)
                      'updatedAtMicros': row.updatedAtMicros,
                  },
              ],
            }),
          );
        }
        _guard();
        return (
          imported: inserted.length,
          duplicate: fresh.count(ProgressHistoryOutcome.duplicate),
          conflict: fresh.count(ProgressHistoryOutcome.conflict),
          invalid: fresh.count(ProgressHistoryOutcome.invalid),
          unsupported: fresh.count(ProgressHistoryOutcome.unsupported),
        );
      });

  Future<_UndoRow> _insert(ProgressHistoryRecord row) async {
    final uuid = const Uuid().v4();
    switch (row.kind) {
      case ProgressHistoryKind.weight:
        await database
            .into(database.weightEntries)
            .insert(
              WeightEntriesCompanion.insert(
                uuid: Value(uuid),
                date: Value(row.date),
                dayKey: Value(row.dayKey),
                weight: row.values['weightKg']!,
                note: Value(row.note),
                measurementContext: Value(row.measurementContext),
              ),
            );
      case ProgressHistoryKind.bodyMeasurement:
        await database
            .into(database.bodyMeasurementEntries)
            .insert(
              BodyMeasurementEntriesCompanion.insert(
                uuid: Value(uuid),
                date: Value(row.date),
                dayKey: row.dayKey,
                neckCm: Value(row.values['neckCm']),
                waistCm: Value(row.values['waistCm']),
                hipsCm: Value(row.values['hipsCm']),
                chestCm: Value(row.values['chestCm']),
                armCm: Value(row.values['armCm']),
                thighCm: Value(row.values['thighCm']),
              ),
            );
      case ProgressHistoryKind.exerciseNotes:
        return _insertExerciseNotes(row, uuid);
      case ProgressHistoryKind.mealSummary:
        return _insertImportedMeal(row, uuid);
      case ProgressHistoryKind.workout:
        return _insertImportedWorkout(row, uuid);
      case ProgressHistoryKind.fasting:
        return _insertImportedFast(row.completedFast!, uuid);
    }
    return (
      kind: row.kind,
      uuid: uuid,
      revision: 1,
      digest: _digest(row),
      updatedAtMicros: null,
    );
  }

  Future<_UndoRow> _insertExerciseNotes(
    ProgressHistoryRecord row,
    String newUuid,
  ) async {
    final table = database.dailyLogs;
    final query = database.select(table)
      ..where((entry) => entry.dayKey.equals(row.dayKey));
    final current = await query.getSingleOrNull();
    _guard();
    final updatedAt = DateTime.now();
    if (current == null) {
      await database
          .into(table)
          .insert(
            DailyLogsCompanion.insert(
              uuid: Value(newUuid),
              date: row.date,
              dayKey: row.dayKey,
              exerciseNotes: Value(row.note),
              updatedAt: Value(updatedAt),
            ),
          );
    } else {
      if (current.exerciseNotes != null || current.lifecycleState == 'closed') {
        throw const ProgressHistoryPreviewChanged();
      }
      await (database.update(
        table,
      )..where((entry) => entry.id.equals(current.id))).write(
        DailyLogsCompanion(
          exerciseNotes: Value(row.note),
          updatedAt: Value(updatedAt),
        ),
      );
    }
    final saved = await query.getSingle();
    _guard();
    return (
      kind: row.kind,
      uuid: saved.uuid,
      revision: 0,
      digest: _digest(_exerciseNotes(saved)),
      updatedAtMicros: saved.updatedAt.microsecondsSinceEpoch,
    );
  }

  Future<ProgressHistoryPendingUndo?> pendingUndo() async {
    _guard();
    final receipt = await _readUndo();
    _guard();
    return receipt?.summary;
  }

  Future<ProgressHistoryUndoResult> undo(String id) =>
      database.transaction(() async {
        _guard();
        final receipt = await _readUndo();
        if (receipt == null || receipt.summary.id != id) {
          throw const ProgressHistoryPreviewChanged();
        }
        var removed = 0;
        final now = DateTime.now();
        for (final row in receipt.rows.reversed) {
          _guard();
          // Progress tables retain their tombstones. Exercise notes clear
          // only the imported field and keep the rest of the daily record.
          // Edited records are not changed by an earlier import's undo.
          removed += await _undoRow(row, now);
        }
        _guard();
        await _preferences.remove(_undoPreference);
        _guard();
        return (removed: removed, kept: receipt.rows.length - removed);
      });

  Future<({ProgressHistoryPendingUndo summary, List<_UndoRow> rows})?>
  _readUndo() async {
    final raw = await _preferences.get(_undoPreference);
    if (raw == null) return null;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final rows = [
      for (final row in data['rows'] as List)
        (
          kind: ProgressHistoryKind.values.byName(row['kind'] as String),
          uuid: row['uuid'] as String,
          revision: row['revision'] as int,
          digest: row['digest'] as String,
          updatedAtMicros: row['updatedAtMicros'] as int?,
        ),
    ];
    return (
      summary: ProgressHistoryPendingUndo(
        data['id'] as String,
        DateTime.parse(data['createdAt'] as String),
        rows.length,
        includesFasting: rows.any(
          (row) => row.kind == ProgressHistoryKind.fasting,
        ),
      ),
      rows: rows,
    );
  }

  Future<int> _undoRow(_UndoRow row, DateTime now) async {
    switch (row.kind) {
      case ProgressHistoryKind.mealSummary:
        return _undoImportedMeal(row, now);
      case ProgressHistoryKind.workout:
        return _undoImportedWorkout(row, now);
      case ProgressHistoryKind.fasting:
        return _undoImportedFast(row);
      case ProgressHistoryKind.weight:
        final table = database.weightEntries;
        final current =
            await (database.select(table)..where(
                  (entry) =>
                      entry.uuid.equals(row.uuid) &
                      entry.revision.equals(row.revision) &
                      entry.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        _guard();
        if (current == null || _digest(_weight(current)) != row.digest) {
          return 0;
        }
        return (database.update(
          table,
        )..where((entry) => entry.uuid.equals(row.uuid))).write(
          WeightEntriesCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            revision: Value(row.revision + 1),
            syncStatus: const Value('pendingDelete'),
          ),
        );
      case ProgressHistoryKind.exerciseNotes:
        final table = database.dailyLogs;
        final current = await (database.select(
          table,
        )..where((entry) => entry.uuid.equals(row.uuid))).getSingleOrNull();
        _guard();
        if (current == null ||
            current.lifecycleState == 'closed' ||
            current.updatedAt.microsecondsSinceEpoch != row.updatedAtMicros ||
            _digest(_exerciseNotes(current)) != row.digest) {
          return 0;
        }
        return (database.update(
          table,
        )..where((entry) => entry.uuid.equals(current.uuid))).write(
          DailyLogsCompanion(
            exerciseNotes: const Value(null),
            updatedAt: Value(now),
          ),
        );
      case ProgressHistoryKind.bodyMeasurement:
        final table = database.bodyMeasurementEntries;
        final current =
            await (database.select(table)..where(
                  (entry) =>
                      entry.uuid.equals(row.uuid) &
                      entry.revision.equals(row.revision) &
                      entry.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        _guard();
        if (current == null || _digest(_measurements(current)) != row.digest) {
          return 0;
        }
        return (database.update(
          table,
        )..where((entry) => entry.uuid.equals(row.uuid))).write(
          BodyMeasurementEntriesCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            revision: Value(row.revision + 1),
            syncStatus: const Value('pendingDelete'),
          ),
        );
    }
  }

  static String _digest(ProgressHistoryRecord row) =>
      sha256.convert(utf8.encode('${row.key}|${row.content}')).toString();

  Future<List<ProgressHistoryRecord>> export({DateTime? from, DateTime? to}) =>
      database.transaction(() async {
        _guard();
        final range = LocalExportDateRange(from: from, to: to);
        final first = range.from == null ? null : dayKeyFor(range.from!);
        final last = range.to == null ? null : dayKeyFor(range.to!);
        bool contains(String day) =>
            (first == null || day.compareTo(first) >= 0) &&
            (last == null || day.compareTo(last) <= 0);
        final weights = await (database.select(
          database.weightEntries,
        )..where((row) => row.deletedAt.isNull())).get();
        _guard();
        final measurements = await (database.select(
          database.bodyMeasurementEntries,
        )..where((row) => row.deletedAt.isNull())).get();
        _guard();
        final fasts = await _exportFasting();
        _guard();
        final rows =
            [
              ...weights.map(_weight),
              ...measurements.map(_measurements),
              ...fasts,
            ].where((row) => contains(row.dayKey)).toList()..sort((a, b) {
              final date = a.dayKey.compareTo(b.dayKey);
              return date != 0 ? date : a.kind.index.compareTo(b.kind.index);
            });
        return List.unmodifiable(rows);
      });

  static Iterable<List<String>> _chunks(Set<String> days) sync* {
    var chunk = <String>[];
    for (final day in days) {
      chunk.add(day);
      if (chunk.length < 400) continue;
      yield chunk;
      chunk = [];
    }
    if (chunk.isNotEmpty) yield chunk;
  }

  static ProgressHistoryRecord _exerciseNotes(DailyLog row) =>
      ProgressHistoryRecord(
        kind: ProgressHistoryKind.exerciseNotes,
        date: row.date,
        dayKey: row.dayKey,
        values: const {},
        note: row.exerciseNotes,
      );

  static ProgressHistoryRecord _weight(WeightEntry row) =>
      ProgressHistoryRecord(
        kind: ProgressHistoryKind.weight,
        date: row.date,
        dayKey: row.dayKey ?? dayKeyFor(row.date),
        values: {'weightKg': row.weight},
        measurementContext: row.measurementContext,
        note: row.note,
      );

  static ProgressHistoryRecord _measurements(BodyMeasurementEntry row) =>
      ProgressHistoryRecord(
        kind: ProgressHistoryKind.bodyMeasurement,
        date: row.date,
        dayKey: row.dayKey,
        values: {
          'neckCm': ?row.neckCm,
          'waistCm': ?row.waistCm,
          'hipsCm': ?row.hipsCm,
          'chestCm': ?row.chestCm,
          'armCm': ?row.armCm,
          'thighCm': ?row.thighCm,
        },
      );
}
