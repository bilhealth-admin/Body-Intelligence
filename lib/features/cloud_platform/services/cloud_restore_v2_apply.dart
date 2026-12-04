part of 'cloud_restore_v2_engine.dart';

typedef _RestoreRecord = ({
  CloudNutritionSnapshot snapshot,
  CloudPrintedLabelAttachment? printedLabel,
});

extension _CloudRestoreApplication on CloudRestoreV2Engine {
  Future<_RestoreRecord> _decodeRecord(
    Map<String, Object?> record,
    String scope,
  ) async {
    if (record['owner_id'] != ownerId ||
        record['scope'] != scope ||
        record['payload_version'] != 2 ||
        record['server_revision'] is! int ||
        (record['server_revision']! as int) < 1 ||
        record['deleted'] is! bool ||
        record['payload'] is! Map) {
      throw const _RestoreFailure('unsupported_record');
    }
    final payload = Map<String, Object?>.from(record['payload']! as Map);
    if (payload['key_id'] != keyId) {
      throw const _RestoreFailure('key_version_unavailable');
    }
    final clear = await cipher.decrypt(payload);
    _guard();
    for (final field in [
      'owner_id',
      'scope',
      'record_type',
      'record_id',
      'deleted',
      'payload_version',
    ]) {
      if (clear[field] != record[field]) {
        throw const _RestoreFailure('cipher_binding_mismatch');
      }
    }
    if (clear['key_id'] != keyId || clear['snapshot'] is! Map) {
      throw const _RestoreFailure('cipher_binding_mismatch');
    }
    final snapshot = CloudNutritionSnapshot.fromJson(
      Map<String, Object?>.from(clear['snapshot']! as Map),
    );
    if (snapshot.scope != scope ||
        snapshot.type != record['record_type'] ||
        snapshot.id != record['record_id'] ||
        snapshot.deleted != record['deleted']) {
      throw const _RestoreFailure('cipher_binding_mismatch');
    }
    codec.validateIncomingSnapshot(snapshot);
    final printedLabel = CloudPrintedLabelAttachment.decode(
      clear[_printedLabelEnvelopeKey],
      snapshot: snapshot,
      ownerId: ownerId,
    );
    return (snapshot: snapshot, printedLabel: printedLabel);
  }

  /// A day attachment is shared by its meals. A newly downloaded meal must
  /// not overwrite a local reopen through a sibling whose own journal conflicts.
  /// Reuse the existing acknowledged fingerprints/pending records; no clock or
  /// second revision protocol can authorize a day transition.
  Future<List<CloudNutritionSnapshot>?> _cleanVisionDaySiblings(
    CloudNutritionSnapshot incoming, {
    bool requireAllClean = true,
  }) async {
    if (incoming.type != 'meal' ||
        incoming.data['visionDayLifecycle'] is! Map ||
        incoming.data['meal'] is! Map) {
      return const [];
    }
    final dayKey = (incoming.data['meal']! as Map)['dayKey'];
    if (dayKey is! String) {
      return const [];
    } // The codec rejects invalid civil days.
    final lifecycle = jsonEncode(
      _canonical(incoming.data['visionDayLifecycle']),
    );
    final meals = await (database.select(
      database.meals,
    )..where((row) => row.dayKey.equals(dayKey))).get();
    final clean = <CloudNutritionSnapshot>[];
    for (final meal in meals.where((row) => row.uuid != incoming.id)) {
      final snapshots = await codec.capture(
        scopes: {'nutrition'},
        recordType: 'meal',
        recordId: meal.uuid,
      );
      final sibling = snapshots.singleOrNull;
      if (sibling == null) continue;
      final sameLifecycle =
          jsonEncode(_canonical(sibling.data['visionDayLifecycle'])) ==
          lifecycle;
      final entry = await journal.entry(sibling.key);
      if (entry == null ||
          entry.pending != null ||
          entry.conflict != null ||
          entry.baseline != snapshotFingerprint(sibling)) {
        if (sameLifecycle) {
          continue;
        }
        if (requireAllClean) {
          return null;
        }
        // A reviewed explicit cloud choice may coexist with another conflict.
        // That sibling's pending/recovery authority must never be rebased.
        continue;
      }
      clean.add(sibling);
    }
    return clean;
  }

  /// A trusted day transition projects into every meal on that day. Rebase
  /// only a sibling proven clean before apply and still byte-identical in all
  /// wire content except that shared lifecycle. Keep its server revision and
  /// any pending/conflict authority unchanged. The caller owns one SQL tx.
  Future<void> _rebaseVisionDayProjection(
    CloudNutritionSnapshot incoming,
    List<CloudNutritionSnapshot> clean,
  ) async {
    Object? content(CloudNutritionSnapshot snapshot) {
      final data = Map<String, Object?>.from(snapshot.data)
        ..remove('visionDayLifecycle');
      return _canonical({...snapshot.toJson(), 'data': data});
    }

    if (clean.isEmpty) {
      return;
    }
    // Remote aggregates are not authoritative over independently accepted
    // siblings. The codec has atomically frozen the actual accepted evidence;
    // rebase only to that validated local lifecycle, never the source total.
    final current = await codec.capture(
      scopes: {incoming.scope},
      recordType: incoming.type,
      recordId: incoming.id,
    );
    if (current.length != 1) {
      return;
    }
    final lifecycle = jsonEncode(
      _canonical(current.single.data['visionDayLifecycle']),
    );
    for (final before in clean) {
      final row = await journal.entry(before.key);
      if (row == null ||
          row.pending != null ||
          row.conflict != null ||
          row.baseline != snapshotFingerprint(before)) {
        continue;
      }
      final captured = await codec.capture(
        scopes: {before.scope},
        recordType: before.type,
        recordId: before.id,
      );
      if (captured.length != 1) {
        continue;
      }
      final after = captured.single;
      if (jsonEncode(content(before)) != jsonEncode(content(after)) ||
          jsonEncode(_canonical(after.data['visionDayLifecycle'])) !=
              lifecycle) {
        continue;
      }
      final projected = snapshotFingerprint(after);
      if (projected == row.baseline) {
        continue;
      }
      _guard();
      row.baseline = projected;
      await journal.save(row);
    }
  }

  Future<bool> _installRecord(Map<String, Object?> record, String scope) async {
    final incoming = await _decodeRecord(record, scope);
    final snapshot = incoming.snapshot;
    final acceptedLabels = await _filterClearedFoodLabels(
      snapshot,
      incoming.printedLabel,
    );
    final row =
        await journal.entry(snapshot.key) ??
        RestoreJournalEntry(
          scope: snapshot.scope,
          type: snapshot.type,
          id: snapshot.id,
        );
    final revision = record['server_revision']! as int;
    if (revision < row.revision) {
      return false;
    }
    final current = await codec.capture(
      scopes: {scope},
      recordType: snapshot.type,
      recordId: snapshot.id,
    );
    final matches = current.where((value) => value.key == snapshot.key);
    final local = matches.isEmpty ? null : matches.single;
    final localFingerprint = local != null
        ? snapshotFingerprint(local)
        : row.baseline == null
        ? null
        : snapshotFingerprint(
            row.type == 'goals'
                ? codec.emptyGoalsSnapshot()
                : CloudNutritionSnapshot(
                    scope: row.scope,
                    type: row.type,
                    id: row.id,
                    deleted: true,
                    data: const {},
                  ),
          );
    final incomingFingerprint = snapshotFingerprint(snapshot);
    final localPrintedLabel = local == null
        ? null
        : (await codec.capturePrintedLabels(local))?.fingerprint;
    final remotePrintedLabel = acceptedLabels?.fingerprint;
    final samePrintedLabel =
        acceptedLabels == null || localPrintedLabel == remotePrintedLabel;
    if (row.conflict == null &&
        revision == row.revision &&
        row.baseline == incomingFingerprint &&
        (localFingerprint != incomingFingerprint ||
            (!samePrintedLabel &&
                row.printedLabelBaseline == remotePrintedLabel))) {
      // Our acknowledged upload is already the trusted base. A newer local
      // edit needs the next CAS operation, not a conflict with our own upload.
      return false;
    }
    final pendingSnapshot = row.pendingSnapshot == null
        ? null
        : CloudNutritionSnapshot.fromJson(row.pendingSnapshot!);
    if (localFingerprint == incomingFingerprint &&
        samePrintedLabel &&
        (pendingSnapshot == null ||
            (snapshotFingerprint(pendingSnapshot) == incomingFingerprint &&
                _pendingPrintedLabel(row, pendingSnapshot)?.fingerprint ==
                    remotePrintedLabel))) {
      // An aggregate may hydrate a dependency before its standalone record's
      // page arrives. Equal content is convergence, not a competing edit.
      row.clearPending();
      row.conflict = null;
    }
    final competingPrintedLabel =
        !samePrintedLabel && localPrintedLabel != row.printedLabelBaseline;
    final cleanSiblings = await _cleanVisionDaySiblings(snapshot);
    if (cleanSiblings == null ||
        row.pending != null ||
        row.conflict != null ||
        competingPrintedLabel ||
        (localFingerprint != row.baseline &&
            localFingerprint != incomingFingerprint &&
            !(local == null && row.baseline == incomingFingerprint))) {
      row.conflict = record;
      await journal.save(row);
      return false;
    }
    // An acknowledged upload may already be visible locally. Do not rewrite
    // rows or emit milestones merely to acknowledge the same snapshot again.
    if (localFingerprint != incomingFingerprint) {
      // A tombstone without a local food row must still be persisted before
      // the next page can hydrate an older diary/recipe dependency.
      await codec.apply(snapshot);
      await _rebaseVisionDayProjection(snapshot, cleanSiblings);
    }
    if (acceptedLabels case final printedLabel?) {
      await codec.applyPrintedLabels(snapshot, printedLabel);
    }
    _guard();
    final after = await codec.capture(
      scopes: {scope},
      recordType: snapshot.type,
      recordId: snapshot.id,
    );
    final restored = after
        .where((value) => value.key == snapshot.key)
        .firstOrNull;
    row.revision = revision;
    // The codec can retain a newer shared catalog dependency. Its immutable
    // historical item snapshots remain exact; baseline reflects actual rows.
    row.baseline = restored == null
        ? incomingFingerprint
        : snapshotFingerprint(restored);
    // No attachment in an older peer's record authorizes no label change.
    // Leave current compatible labels eligible to be re-published.
    row.printedLabelBaseline = restored == null || acceptedLabels == null
        ? null
        : (await codec.capturePrintedLabels(restored))?.fingerprint;
    await journal.save(row);
    return true;
  }
}

/// Explicit conflict resolution retains the local preimage for recovery. A
/// cloud tombstone can only be accepted; re-creating is a NEW user record/ID.
extension CloudRestoreConflictResolution on CloudRestoreV2Engine {
  Future<
    ({
      CloudNutritionSnapshot remote,
      CloudNutritionSnapshot? local,
      String token,
    })?
  >
  printedLabelConflictPreview(RestoreJournalEntry row) async {
    if (row.scope != _printedLabelSidecarScope) return null;
    await _authorized('nutrition');
    return database.transaction(() async {
      final latest = await journal.entry(row.key);
      _PrintedLabelReview? review;
      if (latest?.conflict != null) {
        try {
          review = await _readPrintedLabelReview(latest!);
        } on FormatException {
          // An invalid witness cannot authorize either displayed decision.
        } on _RestoreFailure catch (error) {
          if (error.code != 'printed_label_sidecar_binding_mismatch' &&
              error.code != 'invalid_printed_label_sidecar_object') {
            rethrow;
          }
        }
      }
      _guard();
      return (
        remote: _printedLabelReviewSnapshot(row, review, local: false),
        local: review == null
            ? null
            : _printedLabelReviewSnapshot(row, review, local: true),
        token: review?.token ?? '',
      );
    });
  }

  Future<
    ({
      CloudNutritionSnapshot remote,
      CloudNutritionSnapshot? local,
      String token,
    })?
  >
  customDiaryConflictPreview(RestoreJournalEntry row) async {
    if (row.scope != _customDiaryScope) return null;
    return _previewCustomDiaryConflict(row);
  }

  Future<CloudNutritionSnapshot> conflictSnapshot(
    RestoreJournalEntry row,
  ) async {
    if (row.scope == _printedLabelSidecarScope) {
      return (await printedLabelConflictPreview(row))!.remote;
    }
    if (row.scope == _closedDaySidecarScope) {
      await _authorized('nutrition');
      final remote = await _reviewedRemoteDay(row);
      return _closedDayReviewSnapshot(
        row,
        remote.dayKey,
        remote.mutation == 'close' ? 'closed' : 'open',
        remote.totals,
      );
    }
    if (row.scope == _customDiaryScope) {
      return (await _previewCustomDiaryConflict(row)).remote;
    }
    await _authorized(row.scope);
    if (row.conflict == null) {
      throw StateError('Conflict no longer exists');
    }
    return (await _decodeRecord(row.conflict!, row.scope)).snapshot;
  }

  Future<CloudNutritionSnapshot?> conflictLocalSnapshot(
    RestoreJournalEntry row,
  ) async {
    if (row.scope == _printedLabelSidecarScope) {
      return (await printedLabelConflictPreview(row))!.local;
    }
    if (row.scope == _closedDaySidecarScope) {
      await _authorized('nutrition');
      final remote = await _reviewedRemoteDay(row);
      return _localDayReviewSnapshot(row, await _closedDayRow(remote.dayKey));
    }
    if (row.scope == _customDiaryScope) {
      return (await _previewCustomDiaryConflict(row)).local;
    }
    final snapshots = await codec.capture(
      scopes: {row.scope},
      recordType: row.type,
      recordId: row.id,
    );
    return snapshots.where((value) => value.key == row.key).firstOrNull;
  }

  Future<String> conflictToken(RestoreJournalEntry row) async {
    _guard();
    if (row.scope == _printedLabelSidecarScope) {
      return (await printedLabelConflictPreview(row))!.token;
    }
    if (row.scope == _closedDaySidecarScope) {
      await _authorized('nutrition');
      return _closedDayReviewToken(row);
    }
    if (row.scope == _customDiaryScope) {
      return (await _previewCustomDiaryConflict(row)).token;
    }
    final current = await conflictLocalSnapshot(row);
    final printedLabel = current == null
        ? null
        : await codec.capturePrintedLabels(current);
    _guard();
    return sha256
        .convert(
          utf8.encode(
            jsonEncode(
              _canonical({
                'conflict': row.conflict,
                'local': [if (current != null) snapshotFingerprint(current)],
                'printed_label': printedLabel?.fingerprint,
                'pending': row.pending,
              }),
            ),
          ),
        )
        .toString();
  }

  Future<List<RestoreJournalEntry>> conflicts(Set<String> scopes) async {
    _guard();
    await journal.initialize();
    final result = <RestoreJournalEntry>[];
    for (final scope in scopes) {
      if (!allowedScopes.contains(scope)) {
        continue;
      }
      result.addAll(
        (await journal.entries(scope)).where((row) => row.conflict != null),
      );
      if (scope == 'nutrition' && _nutritionSidecarKey != null) {
        for (final sidecar in [
          _closedDaySidecarScope,
          _printedLabelSidecarScope,
          if (transport is CloudCustomDiarySlotsTransport) _customDiaryScope,
        ]) {
          result.addAll(
            (await journal.entries(
              sidecar,
            )).where((row) => row.conflict != null),
          );
        }
      }
    }
    _guard();
    return result;
  }

  Future<void> resolveConflict(
    String key, {
    required bool keepLocal,
    String? expectedToken,
  }) => _RestoreDatabaseQueue.run(
    database,
    () => _resolveConflict(
      key,
      keepLocal: keepLocal,
      expectedToken: expectedToken,
    ),
  );

  Future<void> _resolveConflict(
    String key, {
    required bool keepLocal,
    String? expectedToken,
  }) async {
    _guard();
    final row = await journal.entry(key);
    if (row == null || row.conflict == null) {
      throw StateError('Conflict no longer exists');
    }
    if (row.scope == _customDiaryScope) {
      await _resolveCustomDiaryConflict(
        row,
        keepLocal: keepLocal,
        expectedToken: expectedToken,
      );
      return;
    }
    if (row.scope == _printedLabelSidecarScope) {
      await _resolvePrintedLabelConflict(
        row,
        keepLocal: keepLocal,
        expectedToken: expectedToken,
      );
      return;
    }
    if (row.scope == _closedDaySidecarScope) {
      await _resolveClosedDayConflict(
        row,
        keepLocal: keepLocal,
        expectedToken: expectedToken,
      );
      return;
    }
    await _authorized(row.scope);
    // A choice refers to the revision actually reviewed. Refresh the current
    // server record before replacing local data; CAS protects a local upload.
    var cursor = 0;
    Map<String, Object?>? refreshed;
    for (var page = 0; page < maximumPages; page++) {
      final response = await transport.exchange(
        deviceId: deviceId,
        scope: row.scope,
        cursor: cursor,
        operations: const [],
        limit: 100,
      );
      _guard();
      for (final raw in response['records']! as List) {
        final record = Map<String, Object?>.from(raw as Map);
        if (record['record_type'] == row.type &&
            record['record_id'] == row.id) {
          await _decodeRecord(record, row.scope);
          refreshed = record;
        }
      }
      if (refreshed != null || response['has_more'] == false) {
        break;
      }
      cursor = response['cursor']! as int;
    }
    if (refreshed == null) {
      throw StateError('Conflict record unavailable');
    }
    if (refreshed['server_revision'] != row.conflict!['server_revision']) {
      row.conflict = refreshed;
      await journal.save(row);
      throw StateError('Cloud version changed; refresh before choosing');
    }
    final decoded = await _decodeRecord(row.conflict!, row.scope);
    final remote = decoded.snapshot;
    if (keepLocal && remote.deleted) {
      throw StateError('Deleted identities cannot be resurrected');
    }
    await database.transaction(() async {
      _guard();
      final latest = await journal.entry(key);
      if (latest == null ||
          latest.conflict == null ||
          latest.conflict!['server_revision'] !=
              row.conflict!['server_revision'] ||
          (expectedToken != null &&
              await conflictToken(latest) != expectedToken)) {
        throw StateError('Conflict changed; refresh before choosing');
      }
      final current = (await codec.capture(
        scopes: {latest.scope},
        recordType: latest.type,
        recordId: latest.id,
      )).where((value) => value.key == key).toList();
      final localPrintedLabel = current.isEmpty
          ? null
          : await codec.capturePrintedLabels(current.single);
      latest.recovery = {
        'local': current.map((value) => value.toJson()).toList(),
        if (localPrintedLabel != null)
          _printedLabelEnvelopeKey: localPrintedLabel.toJson(),
        'pending': latest.pending,
        'remote': latest.conflict,
      };
      await journal.preserve(key, latest.recovery!);
      latest.revision = latest.conflict!['server_revision']! as int;
      latest.clearPending();
      latest.conflict = null;
      if (!keepLocal) {
        final clean = await _cleanVisionDaySiblings(
          remote,
          requireAllClean: false,
        );
        await codec.apply(remote);
        if (decoded.printedLabel case final printedLabel?) {
          await codec.applyPrintedLabels(remote, printedLabel);
        }
        await _rebaseVisionDayProjection(remote, clean!);
      }
      _guard();
      final after =
          keepLocal ||
              remote.type != 'meal' ||
              remote.data['visionDayLifecycle'] is! Map
          ? const <CloudNutritionSnapshot>[]
          : await codec.capture(
              scopes: {latest.scope},
              recordType: latest.type,
              recordId: latest.id,
            );
      latest.baseline = snapshotFingerprint(
        after.isEmpty ? remote : after.single,
      );
      latest.printedLabelBaseline = keepLocal
          ? decoded.printedLabel?.fingerprint
          : decoded.printedLabel == null
          ? null
          : (await codec.capturePrintedLabels(
              after.isEmpty ? remote : after.single,
            ))?.fingerprint;
      await journal.save(latest);
    });
    if (keepLocal) {
      await _stage(row.scope);
    }
  }
}
