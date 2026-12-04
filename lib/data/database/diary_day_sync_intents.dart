import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';

typedef DiaryDaySyncIntent = ({
  String dayKey,
  String dayUuid,
  String transitionId,
  String mutation,
  DateTime occurredAt,
  String? previousCloseTransitionId,
  DateTime? previousClosedAt,
});

/// The owner's explicit local action stays distinguishable from absent legacy
/// fields. Capture happens in the same transaction as the diary transition.
final class DiaryDaySyncIntents {
  const DiaryDaySyncIntents(this.database);

  final AppDatabase database;

  Future<void> _initialize() => database.customStatement('''
    CREATE TABLE IF NOT EXISTS bil_local_diary_day_sync_intents_v1 (
      owner_id TEXT NOT NULL,
      day_key TEXT NOT NULL,
      day_uuid TEXT NOT NULL REFERENCES daily_logs(uuid) ON DELETE CASCADE,
      transition_id TEXT NOT NULL,
      mutation TEXT NOT NULL CHECK(mutation IN ('close', 'reopen')),
      occurred_at_us INTEGER NOT NULL,
      previous_close_transition_id TEXT,
      previous_closed_at_us INTEGER,
      acknowledged INTEGER NOT NULL DEFAULT 0 CHECK(acknowledged IN (0, 1)),
      PRIMARY KEY (owner_id, day_key)
    )
  ''');

  Future<void> recordClose(DailyLog day) async {
    if (day.lifecycleState != 'closed' || day.closedAt == null) {
      throw StateError('A diary close requires a persisted closed day');
    }
    await _record(day, 'close', occurredAt: day.closedAt!);
  }

  Future<void> recordReopen(DailyLog previous, DateTime reopenedAt) async {
    if (previous.lifecycleState != 'closed' || previous.closedAt == null) {
      return;
    }
    await _record(previous, 'reopen', occurredAt: reopenedAt);
  }

  Future<void> recordReviewedReopen(
    DailyLog openDay, {
    required String previousTransitionId,
    required DateTime previousClosedAt,
  }) async {
    if (openDay.lifecycleState != 'open' || openDay.closedAt != null) {
      throw StateError(
        'A reviewed reopen requires an explicitly open local day',
      );
    }
    await _record(
      openDay,
      'reopen',
      occurredAt: DateTime.now(),
      reviewedPredecessor: (id: previousTransitionId, at: previousClosedAt),
    );
  }

  Future<void> _record(
    DailyLog day,
    String mutation, {
    required DateTime occurredAt,
    ({String id, DateTime at})? reviewedPredecessor,
  }) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return;
    await _initialize();
    final closedAt =
        (reviewedPredecessor?.at ?? day.closedAt!).microsecondsSinceEpoch;
    final previous = mutation == 'reopen' && reviewedPredecessor == null
        ? await database
              .customSelect(
                '''
          SELECT transition_id FROM bil_local_diary_day_sync_intents_v1
          WHERE owner_id = ? AND day_key = ? AND day_uuid = ?
            AND mutation = 'close' AND occurred_at_us = ?
        ''',
                variables: [
                  Variable(ownerId),
                  Variable(day.dayKey),
                  Variable(day.uuid),
                  Variable(closedAt),
                ],
              )
              .getSingleOrNull()
        : null;
    await database.customStatement(
      '''
      INSERT INTO bil_local_diary_day_sync_intents_v1 (
        owner_id, day_key, day_uuid, transition_id, mutation, occurred_at_us,
        previous_close_transition_id, previous_closed_at_us, acknowledged
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
      ON CONFLICT (owner_id, day_key) DO UPDATE SET
        day_uuid = excluded.day_uuid,
        transition_id = excluded.transition_id,
        mutation = excluded.mutation,
        occurred_at_us = excluded.occurred_at_us,
        previous_close_transition_id = excluded.previous_close_transition_id,
        previous_closed_at_us = excluded.previous_closed_at_us,
        acknowledged = 0
    ''',
      [
        ownerId,
        day.dayKey,
        day.uuid,
        const Uuid().v4(),
        mutation,
        occurredAt.microsecondsSinceEpoch,
        reviewedPredecessor?.id ?? previous?.read<String>('transition_id'),
        if (mutation == 'reopen') closedAt else null,
      ],
    );
  }

  Future<List<DiaryDaySyncIntent>> pending() async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return const [];
    await _initialize();
    final rows = await database
        .customSelect(
          '''
      SELECT intent.*, day.closed_at AS current_closed_at
      FROM bil_local_diary_day_sync_intents_v1 AS intent
      JOIN daily_logs AS day ON day.uuid = intent.day_uuid
        AND day.day_key = intent.day_key
      WHERE intent.owner_id = ? AND intent.acknowledged = 0
        AND ((intent.mutation = 'close' AND day.lifecycle_state = 'closed')
          OR (intent.mutation = 'reopen' AND day.lifecycle_state = 'open'
            AND day.closed_at IS NULL))
      ORDER BY intent.day_key
    ''',
          variables: [Variable(ownerId)],
        )
        .get();
    DateTime fromMicros(int value) =>
        DateTime.fromMicrosecondsSinceEpoch(value, isUtc: true);
    return [
      for (final row in rows)
        if (row.read<String>('mutation') != 'close' ||
            row
                    .readNullable<DateTime>('current_closed_at')
                    ?.microsecondsSinceEpoch ==
                row.read<int>('occurred_at_us'))
          (
            dayKey: row.read<String>('day_key'),
            dayUuid: row.read<String>('day_uuid'),
            transitionId: row.read<String>('transition_id'),
            mutation: row.read<String>('mutation'),
            occurredAt: fromMicros(row.read<int>('occurred_at_us')),
            previousCloseTransitionId: row.readNullable<String>(
              'previous_close_transition_id',
            ),
            previousClosedAt: switch (row.readNullable<int>(
              'previous_closed_at_us',
            )) {
              final value? => fromMicros(value),
              null => null,
            },
          ),
    ];
  }

  Future<void> acknowledge(DiaryDaySyncIntent intent) async {
    await acknowledgeTransition(
      dayKey: intent.dayKey,
      dayUuid: intent.dayUuid,
      transitionId: intent.transitionId,
    );
  }

  Future<void> acknowledgeTransition({
    required String dayKey,
    required String dayUuid,
    required String transitionId,
  }) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null) return;
    await _initialize();
    await database.customStatement(
      '''
      UPDATE bil_local_diary_day_sync_intents_v1 SET acknowledged = 1
      WHERE owner_id = ? AND day_key = ? AND day_uuid = ? AND transition_id = ?
    ''',
      [ownerId, dayKey, dayUuid, transitionId],
    );
  }

  /// A restored close can be the exact predecessor of a later local reopen.
  Future<void> rememberRestoredClose(DailyLog day, String transitionId) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null ||
        day.closedAt == null ||
        day.lifecycleState != 'closed') {
      throw StateError('Missing authenticated closed diary day');
    }
    await _initialize();
    await database.customStatement(
      '''
      INSERT INTO bil_local_diary_day_sync_intents_v1 (
        owner_id, day_key, day_uuid, transition_id, mutation, occurred_at_us,
        previous_close_transition_id, previous_closed_at_us, acknowledged
      ) VALUES (?, ?, ?, ?, 'close', ?, NULL, NULL, 1)
      ON CONFLICT (owner_id, day_key) DO UPDATE SET
        day_uuid = excluded.day_uuid,
        transition_id = excluded.transition_id,
        mutation = 'close',
        occurred_at_us = excluded.occurred_at_us,
        previous_close_transition_id = NULL,
        previous_closed_at_us = NULL,
        acknowledged = 1
      WHERE acknowledged = 1
      ''',
      [
        ownerId,
        day.dayKey,
        day.uuid,
        transitionId,
        day.closedAt!.microsecondsSinceEpoch,
      ],
    );
  }

  Future<String?> acknowledgedCloseId(DailyLog day) async {
    final ownerId = database.localOwnerId;
    if (ownerId == null ||
        day.closedAt == null ||
        day.lifecycleState != 'closed') {
      return null;
    }
    await _initialize();
    final row = await database
        .customSelect(
          '''
      SELECT transition_id FROM bil_local_diary_day_sync_intents_v1
      WHERE owner_id = ? AND day_key = ? AND day_uuid = ?
        AND mutation = 'close' AND occurred_at_us = ? AND acknowledged = 1
      ''',
          variables: [
            Variable(ownerId),
            Variable(day.dayKey),
            Variable(day.uuid),
            Variable(day.closedAt!.microsecondsSinceEpoch),
          ],
        )
        .getSingleOrNull();
    return row?.read<String>('transition_id');
  }
}
