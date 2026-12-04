import 'dart:async';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../database/date_keys.dart';
import 'apple_health_weight_projection.dart';

class WeightRepository {
  final AppDatabase _database;
  final AppleHealthWeightProjection? _appleHealth;

  WeightRepository(this._database, [this._appleHealth]);

  /// This route is for a person explicitly saving a measurement in Weight.
  /// Onboarding, profile, coach and imported data keep the local repository API.
  Future<int> recordManualWeight(
    double weight, {
    DateTime? date,
    String measurementContext = 'differentConditions',
  }) => _writeManualWeight(
    () => addWeight(weight, date: date, measurementContext: measurementContext),
  );

  Future<void> editManualWeight({
    required int id,
    required double weight,
    required DateTime date,
    String? note,
    String measurementContext = 'differentConditions',
  }) async {
    await _writeManualWeight(() async {
      await updateWeight(
        id: id,
        weight: weight,
        date: date,
        note: note,
        measurementContext: measurementContext,
      );
      return id;
    });
  }

  Future<int> _writeManualWeight(Future<int> Function() save) async {
    final projection = _appleHealth;
    if (projection == null) return save();
    final admit = await projection.canAdmit();
    if (!projection.isCurrent) throw StateError('weight_owner_changed');
    if (!admit) return save();
    final id = await _database.transaction(() async {
      if (!projection.isCurrent) throw StateError('weight_owner_changed');
      final id = await save();
      final row = await _getById(id);
      if (!projection.isCurrent) throw StateError('weight_owner_changed');
      if (row != null && row.deletedAt == null) await projection.stageSave(row);
      if (!projection.isCurrent) throw StateError('weight_owner_changed');
      return id;
    });
    unawaited(projection.flush());
    return id;
  }

  Future<int> addWeight(
    double weight, {
    DateTime? date,
    String? note,
    String? progressPhotoPath,
    bool clearProgressPhoto = false,
    String measurementContext = 'differentConditions',
  }) async {
    _validateWeight(weight);
    _validateContext(measurementContext);
    final occurredAt = date ?? DateTime.now();
    final existing = await getForDay(occurredAt);
    if (existing != null) {
      await updateWeight(
        id: existing.id,
        weight: weight,
        date: occurredAt,
        note: note,
        progressPhotoPath: progressPhotoPath,
        clearProgressPhoto: clearProgressPhoto,
        measurementContext: measurementContext,
      );
      return existing.id;
    }
    return _database
        .into(_database.weightEntries)
        .insert(
          WeightEntriesCompanion.insert(
            weight: weight,
            date: Value(occurredAt),
            dayKey: Value(dayKeyFor(occurredAt)),
            note: Value(note),
            progressPhotoPath: Value(progressPhotoPath),
            measurementContext: Value(measurementContext),
          ),
        );
  }

  Future<WeightEntry?> getForDay(DateTime date) {
    return (_database.select(_database.weightEntries)..where(
          (row) => row.dayKey.equals(dayKeyFor(date)) & row.deletedAt.isNull(),
        ))
        .getSingleOrNull();
  }

  Stream<WeightEntry?> watchForDay(DateTime date) {
    return (_database.select(_database.weightEntries)..where(
          (row) => row.dayKey.equals(dayKeyFor(date)) & row.deletedAt.isNull(),
        ))
        .watchSingleOrNull();
  }

  Future<void> updateWeight({
    required int id,
    required double weight,
    required DateTime date,
    String? note,
    String? progressPhotoPath,
    bool clearProgressPhoto = false,
    String measurementContext = 'differentConditions',
  }) async {
    _validateWeight(weight);
    _validateContext(measurementContext);
    final conflict = await getForDay(date);
    if (conflict != null && conflict.id != id) {
      throw StateError('A weight entry already exists for this day');
    }
    final current = await (_database.select(
      _database.weightEntries,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (current == null) throw StateError('Weight entry $id does not exist');
    final resolvedPhotoPath = clearProgressPhoto
        ? null
        : progressPhotoPath ?? current.progressPhotoPath;
    final revision = await _nextRevision(id);
    await (_database.update(
      _database.weightEntries,
    )..where((row) => row.id.equals(id))).write(
      WeightEntriesCompanion(
        weight: Value(weight),
        date: Value(date),
        dayKey: Value(dayKeyFor(date)),
        note: Value(note),
        progressPhotoPath: Value(resolvedPhotoPath),
        measurementContext: Value(measurementContext),
        updatedAt: Value(DateTime.now()),
        revision: Value(revision),
        syncStatus: const Value('pending'),
      ),
    );
  }

  Future<void> deleteWeight(int id) async {
    final projection = _appleHealth;
    final pending = await _database.transaction(() async {
      if (projection?.isCurrent == false) {
        throw StateError('weight_owner_changed');
      }
      final row = await _getById(id);
      if (row == null) throw StateError('Weight entry $id does not exist');
      final now = DateTime.now();
      await (_database.update(
        _database.weightEntries,
      )..where((row) => row.id.equals(id))).write(
        WeightEntriesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          revision: Value(row.revision + 1),
          syncStatus: const Value('pendingDelete'),
        ),
      );
      final staged = await projection?.stageDelete(row) ?? false;
      if (projection?.isCurrent == false) {
        throw StateError('weight_owner_changed');
      }
      return staged;
    });
    if (pending) unawaited(projection!.flush());
  }

  Stream<List<WeightEntry>> watchWeights() {
    return (_database.select(_database.weightEntries)
          ..where((row) => row.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.date)]))
        .watch();
  }

  Stream<WeightEntry?> watchLatestWeight() {
    return (_database.select(_database.weightEntries)
          ..where((row) => row.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.date)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<List<WeightEntry>> getAll() {
    return (_database.select(_database.weightEntries)
          ..where((row) => row.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.date)]))
        .get();
  }

  /// Lightweight change summary; does not load every health record into memory.
  Future<({int count, DateTime? updatedAt, String? firstDay, String? lastDay})>
  revisionSummary() async {
    final table = _database.weightEntries;
    final count = table.id.count();
    final updatedAt = table.updatedAt.max();
    final firstDay = table.dayKey.min();
    final lastDay = table.dayKey.max();
    final row =
        await (_database.selectOnly(table)
              ..addColumns([count, updatedAt, firstDay, lastDay])
              ..where(table.deletedAt.isNull()))
            .getSingle();
    return (
      count: row.read(count) ?? 0,
      updatedAt: row.read(updatedAt),
      firstDay: row.read(firstDay),
      lastDay: row.read(lastDay),
    );
  }

  Future<void> deleteAll() async {
    await _database.delete(_database.weightEntries).go();
  }

  Future<int> _nextRevision(int id) async {
    final row = await _getById(id);
    if (row == null) throw StateError('Weight entry $id does not exist');
    return row.revision + 1;
  }

  Future<WeightEntry?> _getById(int id) => (_database.select(
    _database.weightEntries,
  )..where((row) => row.id.equals(id))).getSingleOrNull();

  void _validateWeight(double weight) {
    if (!weight.isFinite || weight < 20 || weight > 500) {
      throw ArgumentError.value(weight, 'weight', 'Must be 20–500 kg');
    }
  }

  void _validateContext(String value) {
    if (!const {
      'morning',
      'afterFood',
      'afterBathroom',
      'beforeFoodDrink',
      'differentConditions',
      'unspecified',
    }.contains(value)) {
      throw ArgumentError.value(value, 'measurementContext');
    }
  }
}
