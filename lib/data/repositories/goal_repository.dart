import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'goal_history_repository.dart';

class GoalRepository {
  GoalRepository(this._database);

  final AppDatabase _database;

  Future<int> save({
    String? uuid,
    required String profileUuid,
    required String type,
    required double targetWeight,
    DateTime? targetDate,
  }) async {
    if (!const {'lose', 'maintain', 'gain'}.contains(type)) {
      throw ArgumentError.value(type, 'type', 'Unsupported goal type');
    }
    if (!targetWeight.isFinite || targetWeight < 20 || targetWeight > 500) {
      throw ArgumentError.value(
        targetWeight,
        'targetWeight',
        'Must be 20–500 kg',
      );
    }
    return _database.transaction(() async {
      final existing = uuid == null
          ? null
          : await (_database.select(
              _database.goals,
            )..where((row) => row.uuid.equals(uuid))).getSingleOrNull();
      final companion = GoalsCompanion(
        id: existing == null ? const Value.absent() : Value(existing.id),
        uuid: uuid == null ? const Value.absent() : Value(uuid),
        profileUuid: Value(profileUuid),
        type: Value(type),
        targetWeight: Value(targetWeight),
        targetDate: Value(targetDate),
        createdAt: existing == null
            ? const Value.absent()
            : Value(existing.createdAt),
        updatedAt: Value(DateTime.now()),
        revision: Value((existing?.revision ?? 0) + 1),
        syncStatus: const Value('pending'),
      );
      final id = await _database
          .into(_database.goals)
          .insertOnConflictUpdate(companion);
      if (_database.localOwnerId != null) {
        final saved =
            await (_database.select(_database.goals)..where(
                  (row) =>
                      uuid == null ? row.id.equals(id) : row.uuid.equals(uuid),
                ))
                .getSingle();
        await GoalHistoryRepository(_database).record(
          GoalChangeKind.weight,
          GoalHistoryRepository.weight(existing),
          GoalHistoryRepository.weight(saved),
          goalRevision: GoalHistoryRepository.revisionKey(saved),
        );
      }
      return id;
    });
  }

  Stream<Goal?> watchActive() {
    return (_database.select(_database.goals)
          ..where((row) => row.deletedAt.isNull())
          ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<Goal?> getActive() {
    return (_database.select(_database.goals)
          ..where((row) => row.deletedAt.isNull())
          ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<void> delete(int id) => _database.transaction(() async {
    final existing = await (_database.select(
      _database.goals,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    await (_database.update(
      _database.goals,
    )..where((row) => row.id.equals(id))).write(
      GoalsCompanion(
        deletedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
        revision: Value(existing.revision + 1),
        syncStatus: const Value('pendingDelete'),
      ),
    );
    await GoalHistoryRepository(_database).record(
      GoalChangeKind.weight,
      GoalHistoryRepository.weight(existing),
      const {},
    );
  });
}
