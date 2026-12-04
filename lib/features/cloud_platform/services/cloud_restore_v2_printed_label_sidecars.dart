part of 'cloud_restore_v2_engine.dart';

const _printedLabelSidecarScope = 'nutrition_printed_label_sidecars';
const _printedLabelKinds = {'food_label', 'meal_item_label'};

typedef _PrintedLabelPeerPayload = ({
  String snapshotId,
  String itemId,
  String base,
  String mutation,
  String? binding,
  Object? rawAttachment,
});

extension _PrintedLabelSidecars on CloudRestoreV2Engine {
  Future<_PrintedLabelPeerPayload> _openPrintedLabelPeer(
    Uint8List key,
    RestoreJournalEntry row,
    Map<String, Object?> record,
  ) async {
    final mutation = record['mutation'];
    final revision = record['server_revision'];
    final envelope = _sidecarObject(record['payload']);
    if (record['owner_id'] != ownerId ||
        record['record_kind'] != row.type ||
        record['record_id'] != row.id ||
        !_printedLabelKinds.contains(row.type) ||
        revision is! int ||
        revision < 1 ||
        envelope['key_id'] != keyId ||
        mutation is! String ||
        (mutation != 'set' && mutation != 'clear')) {
      throw const _RestoreFailure('printed_label_sidecar_binding_mismatch');
    }
    final payload = await cipher.decrypt(envelope);
    _guard();
    final snapshotId = payload['snapshot_id'];
    final itemId = payload['item_id'];
    final base = payload['base_fingerprint'];
    final binding = payload['immutable_binding'];
    if (payload['format'] != 'bil.printed-label-sidecar.v1' ||
        payload['owner_id'] != ownerId ||
        payload['key_id'] != keyId ||
        payload['mutation'] != mutation ||
        payload['kind'] != row.type ||
        payload['id'] != row.id ||
        snapshotId is! String ||
        itemId is! String ||
        base is! String ||
        !_sidecarDigest.hasMatch(base) ||
        (binding != null &&
            (row.type != 'meal_item_label' ||
                binding is! String ||
                !_sidecarDigest.hasMatch(binding))) ||
        (row.type == 'food_label' && snapshotId != itemId) ||
        _printedLabelId(key, row.type, snapshotId, itemId) != row.id) {
      throw const _RestoreFailure('printed_label_sidecar_binding_mismatch');
    }
    return (
      snapshotId: snapshotId,
      itemId: itemId,
      base: base,
      mutation: mutation,
      binding: binding as String?,
      rawAttachment: payload['attachment'],
    );
  }

  CloudPrintedLabelAttachment? _bindPrintedLabelPeer(
    RestoreJournalEntry row,
    _PrintedLabelPeerPayload payload,
    CloudNutritionSnapshot snapshot,
    String? acceptedBase,
  ) {
    CloudPrintedLabelAttachment? attachment;
    try {
      // Bind the exact local food/item; unrelated siblings are independent.
      attachment = CloudPrintedLabelAttachment.decode(
        payload.rawAttachment,
        snapshot: snapshot,
        ownerId: ownerId,
      );
    } on FormatException {
      if (acceptedBase == payload.base) rethrow;
      final binding = payload.binding;
      if (binding == null) return null;
      attachment = CloudPrintedLabelAttachment.rebindMealItemSidecar(
        payload.rawAttachment,
        binding: binding,
        snapshot: snapshot,
        ownerId: ownerId,
        itemId: payload.itemId,
      );
      if (attachment == null) return null;
    }
    final food = row.type == 'food_label';
    final values = food ? attachment?.foods : attachment?.mealItems;
    final other = food ? attachment?.mealItems : attachment?.foods;
    if (attachment == null ||
        values == null ||
        values.length != 1 ||
        !values.containsKey(payload.itemId) ||
        other!.isNotEmpty ||
        (values[payload.itemId] == null) != (payload.mutation == 'clear')) {
      throw const _RestoreFailure('printed_label_sidecar_binding_mismatch');
    }
    return attachment;
  }

  Future<CloudPrintedLabelAttachment?> _filterClearedFoodLabels(
    CloudNutritionSnapshot snapshot,
    CloudPrintedLabelAttachment? attachment,
  ) async {
    final key = _nutritionSidecarKey;
    if (key == null || attachment == null || attachment.foods.isEmpty) {
      return attachment;
    }
    final clearIntents = {
      for (final intent in await PrintedLabelClearIntents(database).pending())
        intent.foodUuid: intent.foodRevision,
    };
    final foods = {...attachment.foods};
    final projectedFoods = snapshot.type == 'food'
        ? [_sidecarObject(snapshot.data['food'])]
        : (snapshot.data['foods']! as List).map(_sidecarObject);
    for (final projection in projectedFoods) {
      final id = projection['uuid']! as String;
      if (foods[id] == null) continue;
      if (projection['revision'] == clearIntents[id]) {
        foods.remove(id);
        continue;
      }
      final recordId = _printedLabelId(key, 'food_label', id, id);
      final stored = await journal.entry(
        '$_printedLabelSidecarScope:food_label:$recordId',
      );
      final clear = stored?.recovery;
      if (clear == null ||
          clear['mutation'] != 'clear' ||
          clear['record_id'] != recordId ||
          clear['owner_id'] != ownerId) {
        continue;
      }
      final sealed = _sidecarObject(clear['payload']);
      if (sealed['key_id'] != keyId) continue;
      final body = await cipher.decrypt(sealed);
      _guard();
      if (body['format'] != 'bil.printed-label-sidecar.v1' ||
          body['owner_id'] != ownerId ||
          body['key_id'] != keyId ||
          body['mutation'] != 'clear' ||
          body['kind'] != 'food_label' ||
          body['id'] != recordId ||
          body['snapshot_id'] != id ||
          body['item_id'] != id) {
        throw const _RestoreFailure('printed_label_sidecar_binding_mismatch');
      }
      final standalone = CloudNutritionSnapshot(
        scope: 'nutrition',
        type: 'food',
        id: id,
        deleted: false,
        data: {
          'schema': CloudNutritionSnapshotCodec.schema,
          'ownerId': ownerId,
          'food': projection,
        },
      );
      try {
        final clearAttachment = CloudPrintedLabelAttachment.decode(
          body['attachment'],
          snapshot: standalone,
          ownerId: ownerId,
        );
        if (clearAttachment != null &&
            clearAttachment.foods.length == 1 &&
            clearAttachment.foods.containsKey(id) &&
            clearAttachment.foods[id] == null) {
          foods.remove(id);
        }
      } on FormatException {
        // The durable clear belongs to another accepted projection.
      }
    }
    _guard();
    if (foods.length == attachment.foods.length) return attachment;
    return CloudPrintedLabelAttachment.build(
      snapshot: snapshot,
      ownerId: ownerId,
      foods: foods,
      mealItems: attachment.mealItems,
    );
  }

  Future<CloudRestoreV2Report> _syncNutritionSidecars() async {
    final endpoint = transport;
    final key = _nutritionSidecarKey;
    if (endpoint is! CloudNutritionSidecarTransport || key == null) {
      return const CloudRestoreV2Report();
    }
    final sidecars = endpoint as CloudNutritionSidecarTransport;
    await _authorized('nutrition');
    final kinds = await sidecars.nutritionSidecarKinds();
    _guard();
    final supportsDays = kinds.contains(_closedDayKind);
    if (kinds.isEmpty) {
      return CloudRestoreV2Report(
        reason: await _localClosedDayLimitation(supportsDays),
      );
    }

    var pushed = 0, pulled = 0, applied = 0;
    var serverDrained = false;
    for (var page = 0; page < maximumPages * 2; page++) {
      _guard();
      final outgoing = serverDrained
          ? await _nutritionSidecarBatch(supportsDays)
          : <RestoreJournalEntry>[];
      final cursor = await journal.cursor(_printedLabelSidecarScope);
      await _authorized('nutrition');
      final response = await sidecars.exchangeNutritionSidecars(
        deviceId: deviceId,
        cursor: cursor,
        operations: outgoing.map((row) => row.pending!).toList(),
        limit: pageSize,
      );
      final nextCursor = response['cursor'];
      final more = response['has_more'];
      final receipts = response['receipts'];
      final records = response['records'];
      if (response['protocol_version'] != 1 ||
          response['scope'] != 'nutrition' ||
          nextCursor is! int ||
          nextCursor < cursor ||
          more is! bool ||
          (more && nextCursor == cursor) ||
          receipts is! List ||
          records is! List) {
        throw const _RestoreFailure('invalid_printed_label_sidecar_response');
      }
      await _authorized('nutrition');
      final counts = await database.transaction(() async {
        _guard();
        final accepted = await _recordNutritionSidecarReceipts(
          outgoing,
          receipts,
        );
        for (final raw in records) {
          final record = _sidecarObject(raw);
          await _cacheNutritionSidecarRecord(record);
        }
        var installed = 0;
        var queued = false;
        String? reason;
        if (!more) {
          final result = await _reconcilePrintedLabelSidecars(key);
          installed = result.$1;
          queued = result.$2;
          if (supportsDays) {
            final days = await _reconcileClosedDaySidecars(key);
            installed += days.applied;
            queued = queued || days.queued;
            reason = days.reason;
          }
        }
        _guard();
        await journal.advance(_printedLabelSidecarScope, nextCursor);
        return (accepted, installed, queued, reason);
      });
      pushed += counts.$1;
      applied += counts.$2;
      pulled += records.length;
      if (!more && !counts.$3) {
        return CloudRestoreV2Report(
          pushed: pushed,
          pulled: pulled,
          applied: applied,
          reason: counts.$4 ?? await _localClosedDayLimitation(supportsDays),
        );
      }
      serverDrained = !more;
    }
    return CloudRestoreV2Report(
      pushed: pushed,
      pulled: pulled,
      applied: applied,
      reason: 'printed_label_sidecar_page_limit',
    );
  }

  Future<String?> _localClosedDayLimitation(bool supportsDays) async {
    if (supportsDays || database.localOwnerId != ownerId) return null;
    final pending = await DiaryDaySyncIntents(database).pending();
    _guard();
    if (pending.isEmpty) return null;
    await _authorized('nutrition');
    if (database.localOwnerId != ownerId) {
      throw const _RestoreFailure('context_changed');
    }
    return CloudRestoreV2Report.closedDayServerUnsupported;
  }

  Future<List<RestoreJournalEntry>> _nutritionSidecarBatch(
    bool supportsDays,
  ) async {
    final entries = [
      if (supportsDays) ...await journal.entries(_closedDaySidecarScope),
      ...await journal.entries(_printedLabelSidecarScope),
    ];
    final batch = <RestoreJournalEntry>[];
    // The RPC also bounds the whole JSON array to 4 MiB. Leave room for
    // PostgreSQL JSONB overhead below that protocol limit.
    var remaining = 3 * 1024 * 1024;
    for (final row in entries) {
      final operation = row.pending;
      if (operation == null || row.conflict != null) continue;
      if (row.pendingSnapshot?['reviewed_target'] != null &&
          !await _isPendingPrintedLabelReviewCurrent(row)) {
        await _returnChangedPrintedLabelReview(row);
        continue;
      }
      final bytes = utf8.encode(jsonEncode(operation)).length + 128;
      if (bytes > remaining || batch.length == 100) break;
      batch.add(row);
      remaining -= bytes;
    }
    return batch;
  }

  Future<int> _recordNutritionSidecarReceipts(
    List<RestoreJournalEntry> outgoing,
    List<Object?> receipts,
  ) async {
    var accepted = 0;
    final awaiting = {
      for (final row in outgoing) row.pending!['operation_id']: row,
    };
    for (final raw in receipts) {
      final receipt = _sidecarObject(raw);
      final row = awaiting.remove(receipt['operation_id']);
      final revision = receipt['server_revision'];
      if (row == null || revision is! int || revision <= row.revision) {
        throw const _RestoreFailure('invalid_printed_label_sidecar_receipt');
      }
      if (receipt['outcome'] == 'accepted') {
        if (revision != (row.pending!['expected_revision']! as int) + 1) {
          throw const _RestoreFailure('invalid_sidecar_receipt_revision');
        }
        row.revision = revision;
        final sent = row.pendingSnapshot!;
        if (row.scope == _closedDaySidecarScope) {
          row.baseline = '$revision:${sent['fingerprint']}';
          await DiaryDaySyncIntents(database).acknowledgeTransition(
            dayKey: sent['day_key']! as String,
            dayUuid: sent['day_uuid']! as String,
            transitionId: sent['transition_id']! as String,
          );
        } else {
          row.baseline = sent['fingerprint']! as String;
        }
        final clearIntent = sent['clear_intent'];
        if (clearIntent != null) {
          final stored = _sidecarObject(clearIntent);
          await PrintedLabelClearIntents(database).acknowledge((
            foodUuid: stored['food_uuid']! as String,
            foodRevision: stored['food_revision']! as int,
            token: stored['token']! as String,
          ));
        }
        row.clearPending();
        await journal.save(row);
        accepted++;
      } else if (receipt['outcome'] == 'conflict') {
        final current = _sidecarObject(receipt['current_record']);
        if (current['record_kind'] != row.type ||
            current['record_id'] != row.id ||
            current['server_revision'] != revision) {
          throw const _RestoreFailure('invalid_printed_label_sidecar_conflict');
        }
        row.conflict = row.pendingSnapshot?['reviewed_target'] == null
            ? current
            : _markPrintedLabelReview(current);
        row.clearPending();
        await journal.save(row);
        await _cacheNutritionSidecarRecord(current);
      } else {
        throw const _RestoreFailure('invalid_printed_label_sidecar_receipt');
      }
    }
    if (awaiting.isNotEmpty) {
      throw const _RestoreFailure('missing_printed_label_sidecar_receipt');
    }
    return accepted;
  }

  Future<void> _cacheNutritionSidecarRecord(Map<String, Object?> record) async {
    final kind = record['record_kind'];
    final id = record['record_id'];
    final revision = record['server_revision'];
    final isDay = kind == 'closed_day';
    if (record['owner_id'] != ownerId ||
        kind is! String ||
        (!isDay && !_printedLabelKinds.contains(kind)) ||
        id is! String ||
        !_sidecarDigest.hasMatch(id) ||
        revision is! int ||
        revision < 1 ||
        !(isDay ? const {'close', 'reopen'} : const {'set', 'clear'}).contains(
          record['mutation'],
        ) ||
        _sidecarObject(record['payload'])['key_id'] != keyId) {
      throw const _RestoreFailure('invalid_printed_label_sidecar_record');
    }
    final empty = RestoreJournalEntry(
      scope: isDay ? _closedDaySidecarScope : _printedLabelSidecarScope,
      type: kind,
      id: id,
    );
    final row = await journal.entry(empty.key) ?? empty;
    final cached = row.recovery?['server_revision'] as int? ?? 0;
    if (revision >= row.revision && revision > cached) {
      // An unsent frozen operation retains its expected revision until its
      // receipt is observed. This also supports retry after process loss.
      if (row.pending == null) row.revision = revision;
      row.recovery = record;
      await journal.save(row);
    }
  }

  Future<(int, bool)> _reconcilePrintedLabelSidecars(Uint8List key) async {
    final entries = await journal.entries(_printedLabelSidecarScope);
    final labelledKeys = await codec.printedLabelSnapshotKeys();
    final clearIntents = {
      for (final intent in await PrintedLabelClearIntents(database).pending())
        intent.foodUuid: intent,
    };
    if (labelledKeys.isEmpty && entries.isEmpty && clearIntents.isEmpty) {
      return (0, false);
    }
    final acceptedRows = {
      for (final row in await journal.entries('nutrition'))
        if (row.pending == null && row.conflict == null) row.key: row,
    };
    final snapshots = {
      for (final snapshot in await codec.capture(scopes: const {'nutrition'}))
        if (!snapshot.deleted &&
            const {'food', 'meal'}.contains(snapshot.type) &&
            acceptedRows[snapshot.key]?.baseline ==
                snapshotFingerprint(snapshot))
          snapshot.key: snapshot,
    };
    final local = <String, _PrintedLabelSidecarValue>{};
    final primaryAcknowledgedLabels = <String>{};
    for (final snapshot in snapshots.values) {
      final intent = snapshot.type == 'food' ? clearIntents[snapshot.id] : null;
      if (intent != null &&
          _sidecarObject(snapshot.data['food'])['revision'] ==
              intent.foodRevision) {
        final attachment = CloudPrintedLabelAttachment.build(
          snapshot: snapshot,
          ownerId: ownerId,
          foods: {snapshot.id: null},
        )!;
        final id = _printedLabelId(key, 'food_label', snapshot.id, snapshot.id);
        local[id] = (
          snapshot: snapshot,
          itemId: snapshot.id,
          kind: 'food_label',
          attachment: attachment,
          clearIntent: intent,
        );
        if (labelledKeys.contains(snapshot.key)) {
          await codec.applyPrintedLabels(snapshot, attachment);
        }
        continue;
      }
      if (labelledKeys.contains(snapshot.key)) {
        final labels = await codec.capturePrintedLabels(snapshot);
        if (labels == null) continue;
        final parts = snapshot.type == 'food' ? labels.foods : labels.mealItems;
        for (final part in parts.entries) {
          final label = part.value;
          if (label == null) continue;
          final kind = snapshot.type == 'food'
              ? 'food_label'
              : 'meal_item_label';
          final id = _printedLabelId(key, kind, snapshot.id, part.key);
          if (acceptedRows[snapshot.key]?.printedLabelBaseline ==
              labels.fingerprint) {
            primaryAcknowledgedLabels.add(id);
          }
          final attachment = CloudPrintedLabelAttachment.build(
            snapshot: snapshot,
            ownerId: ownerId,
            foods: kind == 'food_label' ? {part.key: label} : const {},
            mealItems: kind == 'meal_item_label' ? {part.key: label} : const {},
          )!;
          local[id] = (
            snapshot: snapshot,
            itemId: part.key,
            kind: kind,
            attachment: attachment,
            clearIntent: null,
          );
        }
      }
    }

    var installed = 0;
    var queued = false;
    final byId = {for (final row in entries) row.id: row};
    for (final row in entries) {
      if (row.conflict != null) {
        // An accepted attachment in the existing v2 restore protocol is the
        // primary decision. The extra backup must not create a second choice
        // when that acknowledged value or a new explicit clear settles it.
        if (local[row.id]?.clearIntent == null &&
            (row.conflict?[_printedLabelReviewRequired] == true ||
                !primaryAcknowledgedLabels.contains(row.id))) {
          continue;
        }
        row.conflict = null;
        await journal.save(row);
      }
      if (row.pending != null) {
        queued = true;
        continue;
      }
      if (local[row.id]?.clearIntent != null) continue;
      final record = row.recovery;
      if (record == null) continue;
      final payload = await _openPrintedLabelPeer(key, row, record);
      final type = row.type == 'food_label' ? 'food' : 'meal';
      final snapshot = snapshots['nutrition:$type:${payload.snapshotId}'];
      if (snapshot == null) continue;
      final attachment = _bindPrintedLabelPeer(
        row,
        payload,
        snapshot,
        acceptedRows[snapshot.key]?.baseline,
      );
      if (attachment == null) continue;
      final current = local[row.id]?.attachment.fingerprint;
      final explicitFoodClear =
          row.type == 'food_label' && payload.mutation == 'clear';
      if (current != null &&
          current != attachment.fingerprint &&
          !explicitFoodClear) {
        if (row.baseline == attachment.fingerprint ||
            primaryAcknowledgedLabels.contains(row.id)) {
          continue;
        }
        if (row.baseline != current) {
          row.conflict = record;
          await journal.save(row);
          continue;
        }
      }
      if (current != attachment.fingerprint) {
        final result = await codec.applyPrintedLabels(snapshot, attachment);
        if (result.matchedFoods.isEmpty && result.matchedMealItems.isEmpty) {
          continue;
        }
        installed++;
      }
      local.remove(row.id);
      if (row.baseline != attachment.fingerprint) {
        row.baseline = attachment.fingerprint;
        await journal.save(row);
      }
    }

    for (final entry in local.entries) {
      final value = entry.value;
      final row =
          byId[entry.key] ??
          RestoreJournalEntry(
            scope: _printedLabelSidecarScope,
            type: value.kind,
            id: entry.key,
          );
      if (row.conflict != null ||
          row.pending != null ||
          (value.clearIntent == null &&
              row.baseline == value.attachment.fingerprint)) {
        continue;
      }
      await _stagePrintedLabelSidecar(
        row,
        value,
        base: acceptedRows[value.snapshot.key]!.baseline!,
      );
      await journal.save(row);
      queued = true;
    }
    return (installed, queued);
  }

  Future<void> _stagePrintedLabelSidecar(
    RestoreJournalEntry row,
    _PrintedLabelSidecarValue value, {
    required String base,
    bool reviewed = false,
  }) async {
    final mutation = value.clearIntent == null ? 'set' : 'clear';
    final binding = value.kind == 'meal_item_label'
        ? CloudPrintedLabelAttachment.mealItemSidecarBinding(
            snapshot: value.snapshot,
            ownerId: ownerId,
            itemId: value.itemId,
            label: value.attachment.mealItems[value.itemId],
          )
        : null;
    final encrypted = await cipher.encrypt({
      'format': 'bil.printed-label-sidecar.v1',
      'owner_id': ownerId,
      'key_id': keyId,
      'mutation': mutation,
      'kind': row.type,
      'id': row.id,
      'snapshot_id': value.snapshot.id,
      'item_id': value.itemId,
      'base_fingerprint': base,
      'immutable_binding': ?binding,
      'attachment': value.attachment.toJson(),
    });
    _guard();
    row.pending = {
      'operation_id': const Uuid().v4(),
      'record_kind': row.type,
      'record_id': row.id,
      'expected_revision': row.revision,
      'mutation': mutation,
      'payload': {...encrypted, 'key_id': keyId},
    };
    row.pendingSnapshot = {
      'fingerprint': value.attachment.fingerprint,
      if (value.clearIntent case final intent?)
        'clear_intent': {
          'food_uuid': intent.foodUuid,
          'food_revision': intent.foodRevision,
          'token': intent.token,
        },
      if (reviewed)
        'reviewed_target': {
          'snapshot_id': value.snapshot.id,
          'item_id': value.itemId,
          'base': base,
        },
    };
  }

  String _printedLabelId(
    Uint8List key,
    String kind,
    String snapshot,
    String item,
  ) => Hmac(sha256, key)
      .convert(
        utf8.encode(
          jsonEncode([
            'bil.printed-label-sidecar.id.v1',
            ownerId,
            kind,
            snapshot,
            item,
          ]),
        ),
      )
      .toString();
}

typedef _PrintedLabelSidecarValue = ({
  CloudNutritionSnapshot snapshot,
  String itemId,
  String kind,
  CloudPrintedLabelAttachment attachment,
  PrintedLabelClearIntent? clearIntent,
});

final _sidecarDigest = RegExp(r'^[0-9a-f]{64}$');

Map<String, Object?> _sidecarObject(Object? raw) {
  if (raw is! Map || raw.keys.any((key) => key is! String)) {
    throw const _RestoreFailure('invalid_printed_label_sidecar_object');
  }
  return Map<String, Object?>.from(raw);
}
