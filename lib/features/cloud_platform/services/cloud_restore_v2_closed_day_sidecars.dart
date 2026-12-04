part of 'cloud_restore_v2_engine.dart';

const _closedDaySidecarScope = 'nutrition_closed_day_sidecars';
const _closedDayKind = 'closed_day';

extension _ClosedDaySidecars on CloudRestoreV2Engine {
  String _closedDayRecordId(Uint8List key, String dayKey) => Hmac(sha256, key)
      .convert(
        utf8.encode(jsonEncode([CloudClosedDiaryDay.schema, ownerId, dayKey])),
      )
      .toString();

  String _closedDayFingerprint(CloudClosedDiaryDay day) =>
      sha256.convert(utf8.encode(jsonEncode(_canonical(day.data)))).toString();

  Future<CloudClosedDiaryDay> _decodeClosedDay(
    Uint8List key,
    RestoreJournalEntry row,
    Map<String, Object?> record,
  ) async {
    final payload = _sidecarObject(record['payload']);
    if (record['owner_id'] != ownerId ||
        record['record_kind'] != _closedDayKind ||
        record['record_id'] != row.id ||
        payload['key_id'] != keyId) {
      throw const _RestoreFailure('closed_day_identity_mismatch');
    }
    final wire = await cipher.decrypt(payload);
    _guard();
    final day = CloudClosedDiaryDay.decode(
      wire,
      ownerId: ownerId,
      recordId: row.id,
      keyId: keyId,
      mutation: record['mutation']! as String,
    );
    if (_closedDayRecordId(key, day.dayKey) != row.id) {
      throw const _RestoreFailure('closed_day_identity_mismatch');
    }
    return day;
  }

  Future<Map<String, List<String>>> _acceptedDayRosters(
    Set<String> days,
  ) async {
    final localOnlyDays = await codec.daysWithLocalOnlyMeals(days);
    final rosters = {
      for (final day in days)
        if (!localOnlyDays.contains(day)) day: <String>[],
    };
    if (days.isEmpty) return rosters;
    final accepted = {
      for (final row in await journal.entries('nutrition'))
        if (row.type == 'meal' && row.pending == null && row.conflict == null)
          row.key: row.baseline,
    };
    final keys = rosters.keys.toList();
    for (var offset = 0; offset < keys.length; offset += 200) {
      final meals = await codec.capture(
        scopes: const {'nutrition'},
        mealDayKeys: keys.skip(offset).take(200).toSet(),
      );
      for (final meal in meals) {
        final day = _sidecarObject(meal.data['meal'])['dayKey']! as String;
        final fingerprint = snapshotFingerprint(meal);
        if (accepted[meal.key] == fingerprint) {
          rosters[day]?.add(fingerprint);
        } else {
          // A subset of meals is insufficient evidence for a frozen total.
          rosters.remove(day);
        }
      }
    }
    return rosters;
  }

  Future<DailyLog?> _closedDayRow(String key) => (database.select(
    database.dailyLogs,
  )..where((row) => row.dayKey.equals(key))).getSingleOrNull();

  Future<({int applied, bool queued, String? reason})>
  _reconcileClosedDaySidecars(Uint8List key) async {
    final intents = DiaryDaySyncIntents(database);
    final local = {
      for (final intent in await intents.pending())
        _closedDayRecordId(key, intent.dayKey): intent,
    };
    final entries = {
      for (final row in await journal.entries(_closedDaySidecarScope))
        row.id: row,
    };
    for (final id in local.keys) {
      entries.putIfAbsent(
        id,
        () => RestoreJournalEntry(
          scope: _closedDaySidecarScope,
          type: _closedDayKind,
          id: id,
        ),
      );
    }

    final incoming = <String, CloudClosedDiaryDay>{};
    final days = local.values.map((intent) => intent.dayKey).toSet();
    var queued = false;
    for (final row in entries.values) {
      if (row.pending != null) {
        queued = queued || row.conflict == null;
        continue;
      }
      final record = row.recovery;
      if (record == null ||
          (!local.containsKey(row.id) &&
              (row.conflict != null || _closedDayApplied(row, record)))) {
        continue;
      }
      final day = await _decodeClosedDay(key, row, record);
      incoming[row.id] = day;
      days.add(day.dayKey);
    }
    final rosters = await _acceptedDayRosters(days);

    var installed = 0;
    String? reason;
    for (final row in entries.values) {
      if (row.pending != null) continue;
      final intent = local[row.id];
      final remote = incoming[row.id];
      if (intent == null && (remote == null || row.conflict != null)) continue;
      final dayKey = intent?.dayKey ?? remote!.dayKey;
      final day = await _closedDayRow(dayKey);
      if (day?.finalVisionNutrientEvidenceJson != null) {
        // Its existing meal-attached Vision protocol remains authoritative.
        if (remote != null) {
          row.baseline = '${row.revision}:${_closedDayFingerprint(remote)}';
          await journal.save(row);
        }
        continue;
      }
      final roster = rosters[dayKey];
      if (roster == null) {
        reason ??= 'closed_day_meals_pending';
        continue;
      }
      if (intent != null) {
        if (day == null) continue;
        final outgoing = CloudClosedDiaryDay.capture(
          ownerId: ownerId,
          recordId: row.id,
          keyId: keyId,
          day: day,
          intent: intent,
          acceptedMealFingerprints: roster,
        );
        if (outgoing == null) continue;
        final fingerprint = _closedDayFingerprint(outgoing);
        if (remote != null && fingerprint == _closedDayFingerprint(remote)) {
          await intents.acknowledge(intent);
          row.baseline = '${row.revision}:$fingerprint';
          row.conflict = null;
          await journal.save(row);
          continue;
        }
        if (row.conflict != null) continue;
        final record = row.recovery;
        if (record != null &&
            row.baseline !=
                '${record['server_revision']}:${_closedDayFingerprint(remote!)}') {
          row.conflict = record;
          await journal.save(row);
          continue;
        }
        if (outgoing.mutation == 'reopen') {
          if (remote?.mutation == 'reopen') {
            // The confirmed cloud state is already open. Another local
            // close/reopen cycle cannot replace its earlier close witness.
            await intents.acknowledge(intent);
            continue;
          }
          if (remote != null &&
              (remote.transitionId != outgoing.previousId ||
                  !remote.occurredAt.isAtSameMomentAs(
                    outgoing.previousClosedAt!,
                  ))) {
            row.conflict = record;
            await journal.save(row);
            continue;
          }
        }
        final encrypted = await cipher.encrypt(outgoing.data);
        _guard();
        row.pending = {
          'operation_id': const Uuid().v4(),
          'record_kind': _closedDayKind,
          'record_id': row.id,
          'expected_revision': row.revision,
          'mutation': outgoing.mutation,
          'payload': {...encrypted, 'key_id': keyId},
        };
        row.pendingSnapshot = {
          'fingerprint': fingerprint,
          'transition_id': intent.transitionId,
          'day_key': dayKey,
          'day_uuid': intent.dayUuid,
        };
        await journal.save(row);
        queued = true;
      } else if (remote != null) {
        if (jsonEncode(roster..sort()) != jsonEncode(remote.mealFingerprints)) {
          reason ??= 'closed_day_meals_pending';
          continue;
        }
        final previous = day == null || row.baseline == null
            ? null
            : await intents.acknowledgedCloseId(day);
        final applied = await remote.install(
          database: database,
          ownerId: ownerId,
          ownerIsCurrent: ownerIsCurrent,
          acceptedMealFingerprints: roster,
          knownCloseTransitionId: previous,
        );
        if (!applied) {
          row.conflict = row.recovery;
        } else {
          if (remote.mutation == 'close') {
            await intents.rememberRestoredClose(
              (await _closedDayRow(dayKey))!,
              remote.transitionId,
            );
          }
          row.baseline = '${row.revision}:${_closedDayFingerprint(remote)}';
          installed++;
        }
        await journal.save(row);
      }
    }
    return (applied: installed, queued: queued, reason: reason);
  }

  bool _closedDayApplied(
    RestoreJournalEntry row,
    Map<String, Object?> record,
  ) => row.baseline?.startsWith("${record['server_revision']}:") ?? false;
}
