import '../database/final_vision_nutrition.dart';
import '../../features/nutrition/domain/unified_food.dart';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../features/cloud_platform/services/diary_event_capture.dart';
import '../../features/cloud_platform/services/diary_event_sync_codec.dart';
import '../../features/daily_log/domain/diary_day_evidence.dart';
import '../database/app_database.dart';
import '../database/date_keys.dart';
import '../database/database_scope.dart';
import '../database/diary_day_sync_intents.dart';
import '../database/nutrient_evidence.dart';
import '../database/meal_food_evidence.dart';
import '../database/stored_printed_label_nutrition.dart';
import 'diary_day_evidence_store.dart';

part 'daily_log_vision_nutrition.dart';
part 'daily_log_exercise_history.dart';

enum DayLifecycleState { notStarted, open, closed }

final class AuthoritativeDailyLedger {
  const AuthoritativeDailyLedger({
    required this.date,
    required this.state,
    required this.weightKg,
    required this.calories,
    required this.protein,
    required this.carbohydrates,
    required this.fat,
    required this.fiber,
    required this.netCarbohydrates,
    required this.evidenceCompleteness,
    this.hasMealEntries = false,
  });

  final DateTime date;
  final DayLifecycleState state;
  final double? weightKg;
  final double? calories;
  final double? protein;
  final double? carbohydrates;
  final double? fat;
  final double? fiber;
  final double? netCarbohydrates;
  final double evidenceCompleteness;
  final bool hasMealEntries;
}

class DailyLogRepository {
  final AppDatabase _database;

  DailyLogRepository(this._database);

  Future<void> save({
    required DateTime date,
    String? notes,
    double? sleepHours,
    int? steps,
    String? exerciseNotes,
  }) async {
    final key = dayKeyFor(date);
    final existing = await (_database.select(
      _database.dailyLogs,
    )..where((row) => row.dayKey.equals(key))).getSingleOrNull();
    final companion = DailyLogsCompanion(
      id: existing == null ? const Value.absent() : Value(existing.id),
      uuid: existing == null ? const Value.absent() : Value(existing.uuid),
      date: Value(date),
      dayKey: Value(key),
      notes: Value(notes),
      sleepHours: Value(sleepHours),
      steps: Value(steps),
      exerciseNotes: Value(exerciseNotes),
      createdAt: existing == null
          ? const Value.absent()
          : Value(existing.createdAt),
      updatedAt: Value(DateTime.now()),
    );
    await _database.into(_database.dailyLogs).insertOnConflictUpdate(companion);
  }

  /// Narrow compare-and-set used by Today. Never wipes concurrently synced
  /// sleep, steps, structured workouts, lifecycle or final nutrition snapshots.
  Future<void> saveNotesAtomically({
    required DateTime date,
    required String? expectedNotes,
    required String? expectedExerciseNotes,
    required String? notes,
    required String? exerciseNotes,
    String? expectedRecordUuid,
    bool Function()? isCurrent,
    bool captureForSync = true,
  }) => _database.transaction(() async {
    void checkCurrent() {
      if (isCurrent?.call() == false) throw StateError('diary_owner_changed');
    }

    checkCurrent();
    final key = dayKeyFor(date);
    final existing = await getForDay(date);
    checkCurrent();
    if (expectedRecordUuid != null && existing?.uuid != expectedRecordUuid) {
      throw StateError('diary_record_changed');
    }
    if (existing?.lifecycleState == 'closed') throw StateError('diary_closed');
    if (existing?.notes != expectedNotes ||
        existing?.exerciseNotes != expectedExerciseNotes) {
      throw StateError('diary_notes_changed_concurrently');
    }
    if (existing == null) {
      await _database
          .into(_database.dailyLogs)
          .insert(
            DailyLogsCompanion.insert(
              date: date,
              dayKey: key,
              notes: Value(notes),
              exerciseNotes: Value(exerciseNotes),
            ),
          );
    } else {
      await (_database.update(
        _database.dailyLogs,
      )..where((row) => row.id.equals(existing.id))).write(
        DailyLogsCompanion(
          notes: Value(notes),
          exerciseNotes: Value(exerciseNotes),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
    if (expectedExerciseNotes != exerciseNotes &&
        expectedExerciseNotes?.contains('"eventUuid"') == true) {
      final removedEvents = _recordedExerciseUuids(
        expectedExerciseNotes,
      ).difference(_recordedExerciseUuids(exerciseNotes));
      await _retireExerciseReceiptsInCurrentTransaction(
        removedEvents,
        captureForSync: captureForSync,
      );
    }
    checkCurrent();
  });

  /// Atomically records only the sleep duration for [date]. Existing notes,
  /// steps, and exercise entries are preserved even when another feature
  /// updates the same daily ledger concurrently.
  Future<void> updateSleepHours({
    required DateTime date,
    required double sleepHours,
  }) async {
    if (!sleepHours.isFinite || sleepHours < 0 || sleepHours > 14) {
      throw ArgumentError.value(sleepHours, 'sleepHours');
    }
    final key = dayKeyFor(date);
    await _database.transaction(() async {
      final existing = await (_database.select(
        _database.dailyLogs,
      )..where((row) => row.dayKey.equals(key))).getSingleOrNull();
      if (existing == null) {
        await _database
            .into(_database.dailyLogs)
            .insert(
              DailyLogsCompanion.insert(
                date: date,
                dayKey: key,
                sleepHours: Value(sleepHours),
              ),
            );
        return;
      }
      await (_database.update(
        _database.dailyLogs,
      )..where((row) => row.id.equals(existing.id))).write(
        DailyLogsCompanion(
          sleepHours: Value(sleepHours),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

  /// Atomically appends structured exercise entries without overwriting a
  /// concurrent update to the other daily-log fields.
  Future<void> appendExerciseNotes({
    required DateTime date,
    required List<String> encodedEntries,
  }) async {
    if (encodedEntries.isEmpty ||
        encodedEntries.any((entry) => !_validExerciseEntry(entry))) {
      throw ArgumentError.value(encodedEntries, 'encodedEntries');
    }
    final key = dayKeyFor(date);
    await _database.transaction(() async {
      final existing = await (_database.select(
        _database.dailyLogs,
      )..where((row) => row.dayKey.equals(key))).getSingleOrNull();
      final addition = encodedEntries.join('\n');
      if (existing == null) {
        await _database
            .into(_database.dailyLogs)
            .insert(
              DailyLogsCompanion.insert(
                date: date,
                dayKey: key,
                exerciseNotes: Value(addition),
              ),
            );
        return;
      }
      final previous = existing.exerciseNotes ?? '';
      final separator =
          previous.isEmpty || previous.endsWith('\n') || previous.endsWith('\r')
          ? ''
          : '\n';
      await (_database.update(
        _database.dailyLogs,
      )..where((row) => row.id.equals(existing.id))).write(
        DailyLogsCompanion(
          exerciseNotes: Value('$previous$separator$addition'),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

  /// The review day, actual recording time and unique event reference commit
  /// with the exercise lines. Legacy and imported lines keep their old shape.
  Future<void> appendRecordedExerciseNotes({
    required DateTime date,
    required List<String> encodedEntries,
    required DiaryDayEvidence evidence,
    required bool Function() isCurrent,
    String? singleEventUuid,
    bool captureForSync = true,
  }) => _database.transaction(() async {
    void checkCurrent() {
      if (!isCurrent()) throw StateError('diary_workout_visit_retired');
    }

    checkCurrent();
    final dayKey = dayKeyFor(date);
    if (dayKey != evidence.dayKey) {
      throw StateError('Diary day evidence does not match the exercise day');
    }
    if (singleEventUuid != null &&
        (encodedEntries.length != 1 ||
            !_localExerciseEventUuid.hasMatch(singleEventUuid))) {
      throw ArgumentError.value(singleEventUuid, 'singleEventUuid');
    }
    final events = <({String id, Map<String, Object?> fields})>[];
    for (final entry in encodedEntries) {
      if (entry.trim() != entry ||
          entry.contains('\n') ||
          entry.contains('\r')) {
        throw ArgumentError.value(entry, 'encodedEntries');
      }
      final value = jsonDecode(entry);
      if (value is! Map<String, dynamic> || value.containsKey('eventUuid')) {
        throw ArgumentError.value(entry, 'encodedEntries');
      }
      final recordedAt = value['recordedAt'];
      if (recordedAt is! String ||
          DateTime.tryParse(recordedAt)?.toUtc() != evidence.eventInstant) {
        throw StateError(
          'Diary day evidence does not match the exercise event',
        );
      }
      final id = singleEventUuid ?? const Uuid().v4();
      events.add((id: id, fields: {...value, 'eventUuid': id}));
    }
    await appendExerciseNotes(
      date: date,
      encodedEntries: events
          .map((event) => jsonEncode(event.fields))
          .toList(growable: false),
    );
    checkCurrent();
    final store = DiaryDayEvidenceStore(_database);
    final capture = DiaryEventCapture(_database);
    for (final event in events) {
      await store.insertInCurrentTransaction(
        kind: DiaryDayEvidenceKind.exercise,
        eventUuid: event.id,
        storedDayKey: dayKey,
        evidence: evidence,
      );
      if (captureForSync) {
        await capture.recordPutInCurrentTransaction(
          scope: DiaryEventSyncScope.exerciseHistory,
          eventUuid: event.id,
          evidence: evidence,
          exerciseLine: event.fields,
        );
      }
    }
    checkCurrent();
  });

  /// Updates only the private body-context note for [date].
  ///
  /// This deliberately avoids [save], whose full-day contract writes the
  /// optional sleep, steps, and exercise fields supplied by its caller.
  Future<void> saveBodyContext({
    required DateTime date,
    String? notes,
    DailyLog? expectedRecord,
    bool expectAbsent = false,
    bool Function()? isCurrent,
  }) => _database.transaction(() async {
    void checkCurrent() {
      if (isCurrent?.call() == false) {
        throw StateError('body_context_owner_changed');
      }
    }

    final key = dayKeyFor(date);
    if (expectedRecord != null &&
        (expectAbsent || expectedRecord.dayKey != key)) {
      throw ArgumentError('Body context expected record does not match date');
    }
    checkCurrent();
    final existing = await getForDay(date);
    checkCurrent();
    if ((expectAbsent && existing != null) ||
        (expectedRecord != null &&
            (existing?.uuid != expectedRecord.uuid ||
                existing?.notes != expectedRecord.notes))) {
      throw StateError('body_context_changed_concurrently');
    }
    if (existing == null) {
      // Stay narrow on first creation too; never re-enter broad save(), which
      // could overwrite sleep/steps/exercise written by a competing creator.
      await _database
          .into(_database.dailyLogs)
          .insert(
            DailyLogsCompanion.insert(
              date: date,
              dayKey: key,
              notes: Value(notes),
            ),
          );
    } else {
      final count =
          await (_database.update(_database.dailyLogs)..where(
                (row) =>
                    row.id.equals(existing.id) & row.uuid.equals(existing.uuid),
              ))
              .write(
                DailyLogsCompanion(
                  notes: Value(notes),
                  updatedAt: Value(DateTime.now()),
                ),
              );
      if (count != 1) throw StateError('body_context_record_changed');
    }
    // Retiring during real SQL must abort and roll back the transaction.
    checkCurrent();
  });

  Future<void> startDay(DateTime date) => save(date: date);

  Future<void> closeDay(DateTime date) => _database.transaction(() async {
    final ledger = await readLedger(date);
    if (ledger.state == DayLifecycleState.notStarted) {
      throw StateError('Start the day before closing it.');
    }
    final key = dayKeyFor(date);
    final existing = await (_database.select(
      _database.dailyLogs,
    )..where((row) => row.dayKey.equals(key))).getSingle();
    await (_database.update(
      _database.dailyLogs,
    )..where((row) => row.id.equals(existing.id))).write(
      DailyLogsCompanion(
        lifecycleState: const Value('closed'),
        finalVisionNutrientEvidenceJson: const Value(null),
        finalPrintedLabelNetJson: const Value(null),
        closedAt: Value(DateTime.now()),
        calories: Value(ledger.calories?.round()),
        protein: Value(ledger.protein?.round()),
        carbs: Value(ledger.carbohydrates?.round()),
        fats: Value(ledger.fat?.round()),
        finalFiber: Value(ledger.fiber),
        finalNutrientEvidenceMask: Value(
          ledger.fiber == null
              ? 0
              : NutrientEvidenceMask.bit(TrackedNutrient.fiber),
        ),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final rows = await _visionDayRows(key);
    if (rows.any((row) => row.usesPrintedLabelNetSnapshot) ||
        (ledger.state == DayLifecycleState.closed &&
            existing.finalPrintedLabelNetJson != null)) {
      final closed = await getForDay(date);
      if (closed == null) throw StateError('Missing closed nutrition day.');
      final net = StoredPrintedLabelNutrition.freezeDayNet(
        closed,
        LocalDatabaseScope.keyForOwner(_database.localOwnerId),
        ledger.netCarbohydrates,
      );
      await (_database.update(_database.dailyLogs)
            ..where((row) => row.id.equals(closed.id)))
          .write(DailyLogsCompanion(finalPrintedLabelNetJson: Value(net)));
    }
    await _freezeVisionNutrition(
      date,
      rows: rows,
      previousRaw: existing.finalVisionNutrientEvidenceJson,
    );
    if (_database.localOwnerId != null) {
      final closed = await getForDay(date);
      if (closed == null) throw StateError('Missing closed nutrition day.');
      await DiaryDaySyncIntents(_database).recordClose(closed);
    }
  });

  Future<void> reopenDay(DateTime date) => _database.transaction(() async {
    final key = dayKeyFor(date);
    final previous = await getForDay(date);
    final now = DateTime.now();
    await (_database.update(
      _database.dailyLogs,
    )..where((row) => row.dayKey.equals(key))).write(
      DailyLogsCompanion(
        lifecycleState: const Value('open'),
        closedAt: const Value(null),
        finalPrintedLabelNetJson: const Value(null),
        updatedAt: Value(now),
      ),
    );
    if (previous != null) {
      await DiaryDaySyncIntents(_database).recordReopen(previous, now);
    }
  });

  /// Closed snapshots remain stable until an explicit [reopenDay].
  Future<AuthoritativeDailyLedger> readLedger(DateTime date) async {
    final key = dayKeyFor(date);
    final log = await (_database.select(
      _database.dailyLogs,
    )..where((row) => row.dayKey.equals(key))).getSingleOrNull();
    final weight =
        await (_database.select(_database.weightEntries)
              ..where((row) => row.dayKey.equals(key) & row.deletedAt.isNull()))
            .getSingleOrNull();
    if (log?.lifecycleState == 'closed') {
      final hasVisionSnapshot = log!.finalVisionNutrientEvidenceJson != null;
      final hasPrintedSnapshot = log.finalPrintedLabelNetJson != null;
      final vision = _finalVisionNutrition(log);
      // A lost new envelope is unavailable; source metadata only detects that
      // fact. It never reconstructs closed values from today's meal rows.
      final rows = !hasVisionSnapshot || !hasPrintedSnapshot
          ? await _visionDayRows(key)
          : const <MealFoodEvidence>[];
      final missingVisionSnapshot =
          !hasVisionSnapshot && FinalVisionNutrition.containsVision(rows);
      final missingPrintedSnapshot =
          !hasPrintedSnapshot &&
          rows.any((row) => row.usesPrintedLabelNetSnapshot);
      final printedNet = hasPrintedSnapshot
          ? StoredPrintedLabelNutrition.readClosedDayNet(
              log,
              LocalDatabaseScope.keyForOwner(_database.localOwnerId),
            )
          : null;
      double? frozen(FoodNutrient n, double? legacy) =>
          hasVisionSnapshot ? vision?.nutrients[n] : legacy;
      final fiberKnown = NutrientEvidenceMask.contains(
        log.finalNutrientEvidenceMask ?? 0,
        TrackedNutrient.fiber,
      );
      final carbs = log.carbs?.toDouble();
      final fiber = fiberKnown ? log.finalFiber : null;
      return AuthoritativeDailyLedger(
        date: date,
        state: DayLifecycleState.closed,
        weightKg: weight?.weight,
        calories: frozen(FoodNutrient.calories, log.calories?.toDouble()),
        protein: frozen(FoodNutrient.protein, log.protein?.toDouble()),
        carbohydrates: frozen(FoodNutrient.carbohydrates, carbs),
        fat: frozen(FoodNutrient.fat, log.fats?.toDouble()),
        fiber: frozen(FoodNutrient.fiber, fiber),
        netCarbohydrates: hasPrintedSnapshot
            ? printedNet
            : missingPrintedSnapshot
            ? null
            : hasVisionSnapshot
            ? vision?.directNetCarbohydrates
            : missingVisionSnapshot
            ? null
            : carbs != null && fiber != null
            ? (carbs - fiber).clamp(0, double.infinity)
            : null,
        evidenceCompleteness: hasVisionSnapshot && vision == null
            ? 0
            : log.calories == null
            ? 0
            : 1,
      );
    }
    final meals = await (_database.select(
      _database.meals,
    )..where((row) => row.dayKey.equals(key) & row.deletedAt.isNull())).get();
    final ids = meals.map((meal) => meal.id).toSet();
    final items = ids.isEmpty
        ? <MealItem>[]
        : await (_database.select(_database.mealItems)
                ..where((row) => row.mealId.isIn(ids) & row.deletedAt.isNull()))
              .get();
    final ownerKey = LocalDatabaseScope.keyForOwner(_database.localOwnerId);
    final evidence = items
        .map((item) => MealFoodEvidence.read(item, ownerKey: ownerKey))
        .toList(growable: false);
    double? total(TrackedNutrient nutrient) {
      if (evidence.isEmpty) return null;
      var result = 0.0;
      for (final row in evidence) {
        final value = row.value(nutrient);
        if (value == null) return null;
        result += value;
      }
      return result;
    }

    final carbs = total(TrackedNutrient.carbohydrates);
    final fiber = total(TrackedNutrient.fiber);
    return AuthoritativeDailyLedger(
      date: date,
      state: log == null
          ? DayLifecycleState.notStarted
          : DayLifecycleState.open,
      hasMealEntries: items.isNotEmpty,
      weightKg: weight?.weight,
      calories: total(TrackedNutrient.calories),
      protein: total(TrackedNutrient.protein),
      carbohydrates: carbs,
      fat: total(TrackedNutrient.fat),
      fiber: fiber,
      netCarbohydrates:
          FinalVisionNutrition.containsVision(evidence) ||
              evidence.any((row) => row.usesPrintedLabelNetSnapshot)
          ? FinalVisionNutrition.netForRows(evidence)
          : carbs != null && fiber != null
          ? (carbs - fiber).clamp(0, double.infinity)
          : null,
      evidenceCompleteness: items.isEmpty
          ? 0
          : evidence
                    .where(
                      (row) => row.values.values.any((value) => value != null),
                    )
                    .length /
                items.length,
    );
  }

  Future<List<DailyLog>> getAll() {
    return _database.select(_database.dailyLogs).get();
  }

  /// Matches getAll's revision scope without loading every daily log.
  Future<({int count, DateTime? updatedAt})> revisionSummary() async {
    final table = _database.dailyLogs;
    final count = table.id.count();
    final updatedAt = table.updatedAt.max();
    final row = await (_database.selectOnly(
      table,
    )..addColumns([count, updatedAt])).getSingle();
    return (count: row.read(count) ?? 0, updatedAt: row.read(updatedAt));
  }

  Future<DailyLog?> getForDay(DateTime date) {
    return (_database.select(_database.dailyLogs)
          ..where((row) => row.dayKey.equals(dayKeyFor(date)))
          ..limit(1))
        .getSingleOrNull();
  }

  Stream<List<DailyLog>> watchAll() {
    return (_database.select(
      _database.dailyLogs,
    )..orderBy([(t) => OrderingTerm.desc(t.date)])).watch();
  }

  Stream<DailyLog?> watchLatest() {
    return (_database.select(_database.dailyLogs)
          ..orderBy([(t) => OrderingTerm.desc(t.date)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Stream<DailyLog?> watchForDay(DateTime date) {
    return (_database.select(_database.dailyLogs)
          ..where((row) => row.dayKey.equals(dayKeyFor(date)))
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<void> deleteAll() async {
    await _database.delete(_database.dailyLogs).go();
  }

  /// Lossless compensation for a confirmed native Coach operation. The caller
  /// owns the transaction and has compared the complete saved after-snapshot.
  /// Ordinary editors must use their existing field-specific methods.
  Future<void> restoreCoachRecord({
    required DateTime date,
    required DailyLog? prior,
  }) async {
    final key = dayKeyFor(date);
    if (prior != null && prior.dayKey != key) {
      throw ArgumentError('Daily compensation date does not match');
    }
    final day = await (_database.select(
      _database.dailyLogs,
    )..where((row) => row.dayKey.equals(key))).getSingleOrNull();
    final count = prior == null
        ? await (_database.delete(
            _database.dailyLogs,
          )..where((row) => row.dayKey.equals(key))).go()
        : await (_database.update(_database.dailyLogs)..where(
                (row) => row.dayKey.equals(key) & row.id.equals(prior.id),
              ))
              .write(prior.toCompanion(false));
    if (count != 1) {
      throw StateError('Daily record changed during compensation');
    }
    final removedEvents = _recordedExerciseUuids(
      day?.exerciseNotes,
    ).difference(_recordedExerciseUuids(prior?.exerciseNotes));
    await _retireExerciseReceiptsInCurrentTransaction(
      removedEvents,
      requireAdmission: true,
    );
  }
}
