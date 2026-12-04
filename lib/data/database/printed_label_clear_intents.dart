import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';

typedef PrintedLabelClearIntent = ({
  String foodUuid,
  int foodRevision,
  String token,
});

/// Records explicit clears separately from an absent or incompatible label.
/// Call the writers inside the transaction that updates the corresponding food.
final class PrintedLabelClearIntents {
  const PrintedLabelClearIntents(this.database);

  final AppDatabase database;

  Future<void> _initialize() => database.customStatement('''
    CREATE TABLE IF NOT EXISTS bil_local_printed_label_clears_v1 (
      owner_id TEXT NOT NULL,
      food_uuid TEXT NOT NULL REFERENCES foods(uuid) ON DELETE CASCADE,
      food_revision INTEGER NOT NULL,
      token TEXT NOT NULL,
      PRIMARY KEY (owner_id, food_uuid)
    )
  ''');

  Future<List<PrintedLabelClearIntent>> pending() async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return const [];
    await _initialize();
    final rows = await database
        .customSelect(
          '''
      SELECT intent.food_uuid, intent.food_revision, intent.token
      FROM bil_local_printed_label_clears_v1 AS intent
      JOIN foods AS food ON food.uuid = intent.food_uuid
        AND food.revision = intent.food_revision
      WHERE intent.owner_id = ? AND food.is_custom = 1
        AND food.deleted_at IS NULL
      ORDER BY intent.food_uuid
      ''',
          variables: [Variable(ownerId)],
        )
        .get();
    return [
      for (final row in rows)
        (
          foodUuid: row.read<String>('food_uuid'),
          foodRevision: row.read<int>('food_revision'),
          token: row.read<String>('token'),
        ),
    ];
  }

  Future<void> record(String foodUuid, int foodRevision) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return;
    await _initialize();
    await database.customStatement(
      '''
      INSERT INTO bil_local_printed_label_clears_v1
        (owner_id, food_uuid, food_revision, token) VALUES (?, ?, ?, ?)
      ON CONFLICT (owner_id, food_uuid) DO UPDATE SET
        food_revision = excluded.food_revision,
        token = excluded.token
      ''',
      [ownerId, foodUuid, foodRevision, const Uuid().v4()],
    );
  }

  Future<void> advance(
    String foodUuid,
    int fromRevision,
    int toRevision,
  ) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return;
    await _initialize();
    await database.customStatement(
      '''
      UPDATE bil_local_printed_label_clears_v1 SET food_revision = ?
      WHERE owner_id = ? AND food_uuid = ? AND food_revision = ?
      ''',
      [toRevision, ownerId, foodUuid, fromRevision],
    );
  }

  Future<void> cancel(String foodUuid) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return;
    await _initialize();
    await database.customStatement(
      '''
      DELETE FROM bil_local_printed_label_clears_v1
      WHERE owner_id = ? AND food_uuid = ?
      ''',
      [ownerId, foodUuid],
    );
  }

  Future<void> acknowledge(PrintedLabelClearIntent intent) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return;
    await _initialize();
    await database.customStatement(
      '''
      DELETE FROM bil_local_printed_label_clears_v1
      WHERE owner_id = ? AND food_uuid = ? AND food_revision = ? AND token = ?
      ''',
      [ownerId, intent.foodUuid, intent.foodRevision, intent.token],
    );
  }
}
