part of 'cloud_restore_v2_engine.dart';

extension _ClosedDayReview on CloudRestoreV2Engine {
  Future<CloudClosedDiaryDay> _reviewedRemoteDay(
    RestoreJournalEntry row,
  ) async {
    final key = _nutritionSidecarKey;
    if (key == null || row.conflict == null) {
      throw StateError('Closed diary conflict no longer available');
    }
    return _decodeClosedDay(key, row, row.conflict!);
  }

  CloudNutritionSnapshot _closedDayReviewSnapshot(
    RestoreJournalEntry row,
    String dayKey,
    String state,
    Object? totals,
  ) => CloudNutritionSnapshot(
    scope: 'nutrition',
    type: _closedDayKind,
    id: row.id,
    deleted: false,
    data: {'dayKey': dayKey, 'lifecycleState': state, 'totals': totals},
  );

  CloudNutritionSnapshot? _localDayReviewSnapshot(
    RestoreJournalEntry row,
    DailyLog? day,
  ) => day == null
      ? null
      : _closedDayReviewSnapshot(
          row,
          day.dayKey,
          day.lifecycleState ?? 'unstarted',
          day.lifecycleState == 'closed'
              ? {
                  'calories': day.calories,
                  'protein': day.protein,
                  'carbs': day.carbs,
                  'fat': day.fats,
                  'fiber': day.finalFiber,
                }
              : null,
        );

  Future<DiaryDaySyncIntent?> _pendingDayIntent(String dayKey) async =>
      (await DiaryDaySyncIntents(
        database,
      ).pending()).where((intent) => intent.dayKey == dayKey).firstOrNull;

  Future<String> _closedDayReviewToken(RestoreJournalEntry row) async {
    final remote = await _reviewedRemoteDay(row);
    final day = await _closedDayRow(remote.dayKey);
    final local = await _pendingDayIntent(remote.dayKey);
    final roster = (await _acceptedDayRosters({remote.dayKey}))[remote.dayKey];
    _guard();
    return sha256
        .convert(
          utf8.encode(
            jsonEncode(
              _canonical({
                'remote': row.conflict,
                'local': _localDayReviewSnapshot(row, day)?.data,
                'local_uuid': day?.uuid,
                'local_closed_at': day?.closedAt?.toUtc().toIso8601String(),
                'local_frozen_net': day?.finalPrintedLabelNetJson,
                'local_vision': day?.finalVisionNutrientEvidenceJson,
                'local_transition': local?.transitionId,
                'roster': roster?..sort(),
              }),
            ),
          ),
        )
        .toString();
  }

  Future<Map<String, Object?>> _refreshClosedDayConflict(
    RestoreJournalEntry row,
  ) async {
    final endpoint = transport;
    if (endpoint is! CloudNutritionSidecarTransport) {
      throw StateError('Nutrition sidecar transport unavailable');
    }
    final sidecars = endpoint as CloudNutritionSidecarTransport;
    final sequence = row.conflict!['change_sequence'];
    var cursor = sequence is int && sequence > 0 ? sequence - 1 : 0;
    for (var page = 0; page < maximumPages; page++) {
      final response = await sidecars.exchangeNutritionSidecars(
        deviceId: deviceId,
        cursor: cursor,
        operations: const [],
        limit: pageSize,
      );
      _guard();
      final next = response['cursor'];
      final more = response['has_more'];
      final records = response['records'];
      if (response['protocol_version'] != 1 ||
          response['scope'] != 'nutrition' ||
          next is! int ||
          next < cursor ||
          more is! bool ||
          (more && next == cursor) ||
          records is! List) {
        throw const _RestoreFailure('invalid_closed_day_review_response');
      }
      for (final raw in records) {
        final record = _sidecarObject(raw);
        if (record['record_kind'] == _closedDayKind &&
            record['record_id'] == row.id) {
          return record;
        }
      }
      if (!more) break;
      cursor = next;
    }
    throw StateError('Closed diary conflict unavailable');
  }

  Future<void> _resolveClosedDayConflict(
    RestoreJournalEntry row, {
    required bool keepLocal,
    required String? expectedToken,
  }) async {
    await _authorized('nutrition');
    if (expectedToken == null ||
        await _closedDayReviewToken(row) != expectedToken) {
      throw StateError('Closed diary changed; refresh before choosing');
    }
    final refreshed = await _refreshClosedDayConflict(row);
    final revision = refreshed['server_revision'];
    final remote = await _decodeClosedDay(
      _nutritionSidecarKey!,
      row,
      refreshed,
    );
    if (revision is! int || revision < row.revision) {
      throw const _RestoreFailure('invalid_closed_day_review_revision');
    }
    await _authorized('nutrition');
    if (jsonEncode(_canonical(refreshed)) !=
        jsonEncode(_canonical(row.conflict))) {
      await database.transaction(() async {
        _guard();
        await _cacheNutritionSidecarRecord(refreshed);
        final latest = (await journal.entry(row.key))!;
        latest.conflict = refreshed;
        await journal.save(latest);
      });
      throw StateError('Cloud diary changed; refresh before choosing');
    }
    await database.transaction(() async {
      _guard();
      final latest = await journal.entry(row.key);
      if (latest == null ||
          latest.conflict == null ||
          await _closedDayReviewToken(latest) != expectedToken) {
        throw StateError('Closed diary changed; refresh before choosing');
      }
      final day = await _closedDayRow(remote.dayKey);
      final roster = (await _acceptedDayRosters({
        remote.dayKey,
      }))[remote.dayKey];
      if (roster == null || day?.finalVisionNutrientEvidenceJson != null) {
        throw StateError(
          'Review the current meals before choosing a diary version',
        );
      }
      final intents = DiaryDaySyncIntents(database);
      final local = await _pendingDayIntent(remote.dayKey);
      await journal.preserve(row.key, {
        'local': _localDayReviewSnapshot(row, day)?.data,
        'local_closed_at': day?.closedAt?.toUtc().toIso8601String(),
        'local_frozen_net': day?.finalPrintedLabelNetJson,
        'remote': refreshed,
      });
      if (keepLocal) {
        if (day?.lifecycleState == 'closed' && day?.closedAt != null) {
          await intents.recordClose(day!);
        } else if (day?.lifecycleState == 'open' &&
            remote.mutation == 'close') {
          await intents.recordReviewedReopen(
            day!,
            previousTransitionId: remote.transitionId,
            previousClosedAt: remote.occurredAt,
          );
        } else if (day?.lifecycleState == 'open' &&
            remote.mutation == 'reopen') {
          if (local != null) await intents.acknowledge(local);
        } else {
          throw StateError('The local diary has no version to keep');
        }
      } else {
        final installed = await remote.install(
          database: database,
          ownerId: ownerId,
          ownerIsCurrent: ownerIsCurrent,
          acceptedMealFingerprints: roster,
          reviewedReplacement: true,
        );
        if (!installed) {
          throw StateError('Diary meal evidence differs from cloud');
        }
        if (local != null) await intents.acknowledge(local);
        if (remote.mutation == 'close') {
          await intents.rememberRestoredClose(
            (await _closedDayRow(remote.dayKey))!,
            remote.transitionId,
          );
        }
      }
      _guard();
      latest.revision = revision;
      latest.baseline = '$revision:${_closedDayFingerprint(remote)}';
      latest.recovery = refreshed;
      latest.conflict = null;
      latest.clearPending();
      await journal.save(latest);
    });
  }
}
