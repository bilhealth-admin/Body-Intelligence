part of 'cloud_restore_v2_engine.dart';

const _printedLabelReviewType = 'printed_label';
const _printedLabelReviewRequired = '_reviewed_label_requires_choice';

typedef _PrintedLabelReview = ({
  CloudNutritionSnapshot snapshot,
  CloudPrintedLabelAttachment local,
  CloudPrintedLabelAttachment remote,
  RestoreJournalEntry baseRow,
  String itemId,
  String token,
});

extension _PrintedLabelReviewActions on CloudRestoreV2Engine {
  Future<CloudNutritionSnapshot?> _acceptedPrintedLabelTarget(
    RestoreJournalEntry sidecar,
    String snapshotId,
  ) async {
    final type = sidecar.type == 'food_label' ? 'food' : 'meal';
    final snapshots = await codec.capture(
      scopes: {'nutrition'},
      recordType: type,
      recordId: snapshotId,
    );
    final snapshot = snapshots.singleOrNull;
    if (snapshot == null || snapshot.deleted) return null;
    final base = await journal.entry(snapshot.key);
    _guard();
    return base == null ||
            base.revision < 1 ||
            base.pending != null ||
            base.conflict != null ||
            base.baseline != snapshotFingerprint(snapshot)
        ? null
        : snapshot;
  }

  Future<CloudPrintedLabelAttachment?> _currentSinglePrintedLabel(
    RestoreJournalEntry row,
    CloudNutritionSnapshot snapshot,
    String itemId,
  ) async {
    final isFood = row.type == 'food_label';
    if (isFood &&
        (await PrintedLabelClearIntents(
          database,
        ).pending()).any((intent) => intent.foodUuid == itemId)) {
      return null;
    }
    final labels = await codec.capturePrintedLabels(snapshot);
    final label = isFood ? labels?.foods[itemId] : labels?.mealItems[itemId];
    _guard();
    return label == null
        ? null
        : CloudPrintedLabelAttachment.build(
            snapshot: snapshot,
            ownerId: ownerId,
            foods: isFood ? {itemId: label} : const {},
            mealItems: isFood ? const {} : {itemId: label},
          );
  }

  Future<_PrintedLabelReview?> _readPrintedLabelReview(
    RestoreJournalEntry row,
  ) async {
    final key = _nutritionSidecarKey;
    final record = row.conflict;
    if (key == null || record == null || row.pending != null) return null;
    final payload = await _openPrintedLabelPeer(key, row, record);
    // Missing or cleared values are not interchangeable with a confirmed set.
    if (payload.mutation != 'set') return null;
    final snapshot = await _acceptedPrintedLabelTarget(row, payload.snapshotId);
    if (snapshot == null) return null;
    final baseRow = (await journal.entry(snapshot.key))!;
    final remote = _bindPrintedLabelPeer(
      row,
      payload,
      snapshot,
      baseRow.baseline,
    );
    if (remote == null) return null;
    final local = await _currentSinglePrintedLabel(
      row,
      snapshot,
      payload.itemId,
    );
    if (local == null) return null;
    _guard();
    return (
      snapshot: snapshot,
      local: local,
      remote: remote,
      baseRow: baseRow,
      itemId: payload.itemId,
      token: sha256
          .convert(
            utf8.encode(
              jsonEncode(
                _canonical({
                  'remote': record,
                  'local': local.fingerprint,
                  'base': baseRow.baseline,
                  'base_revision': baseRow.revision,
                }),
              ),
            ),
          )
          .toString(),
    );
  }

  CloudNutritionSnapshot _printedLabelReviewSnapshot(
    RestoreJournalEntry row,
    _PrintedLabelReview? review, {
    required bool local,
  }) {
    final snapshot = review?.snapshot;
    final attachment = local ? review?.local : review?.remote;
    final label = row.type == 'food_label'
        ? attachment?.foods[review?.itemId]
        : attachment?.mealItems[review?.itemId];
    Map<String, Object?>? food;
    if (snapshot?.data['food'] case final Map registered) {
      food = _sidecarObject(registered);
    } else if (snapshot != null && review != null) {
      final item = (snapshot.data['items']! as List)
          .map(_sidecarObject)
          .where((item) => item['uuid'] == review.itemId)
          .firstOrNull;
      food = (snapshot.data['foods']! as List)
          .map(_sidecarObject)
          .where((food) => food['uuid'] == item?['foodUuid'])
          .firstOrNull;
    }
    final meal = snapshot?.data['meal'] as Map?;
    return CloudNutritionSnapshot(
      scope: 'nutrition',
      type: _printedLabelReviewType,
      id: row.id,
      deleted: false,
      data: {
        'label': label?.toJson(),
        'name': food?['name'] ?? meal?['name'],
        'dayKey': meal?['dayKey'],
      },
    );
  }

  Future<Map<String, Object?>> _refreshPrintedLabelConflict(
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
        throw const _RestoreFailure('invalid_printed_label_review_response');
      }
      for (final raw in records) {
        final record = _sidecarObject(raw);
        if (record['record_kind'] == row.type &&
            record['record_id'] == row.id) {
          await _openPrintedLabelPeer(_nutritionSidecarKey!, row, record);
          if ((record['server_revision']! as int) < row.revision) {
            throw const _RestoreFailure(
              'invalid_printed_label_review_revision',
            );
          }
          return record;
        }
      }
      if (!more) break;
      cursor = next;
    }
    throw StateError('Printed label conflict unavailable');
  }

  Future<void> _verifyPrintedLabelBase(_PrintedLabelReview reviewed) async {
    var cursor = await journal.cursor('nutrition');
    for (var page = 0; page < maximumPages; page++) {
      final response = await transport.exchange(
        deviceId: deviceId,
        scope: 'nutrition',
        cursor: cursor,
        operations: const [],
        limit: pageSize,
      );
      _guard();
      final next = response['cursor'];
      final more = response['has_more'];
      final records = response['records'];
      if (response['protocol_version'] != 2 ||
          response['scope'] != 'nutrition' ||
          next is! int ||
          next < cursor ||
          more is! bool ||
          (more && next == cursor) ||
          records is! List) {
        throw const _RestoreFailure(
          'invalid_printed_label_review_base_response',
        );
      }
      for (final raw in records) {
        final record = _sidecarObject(raw);
        if (record['record_type'] == reviewed.snapshot.type &&
            record['record_id'] == reviewed.snapshot.id) {
          final latest = await _decodeRecord(record, 'nutrition');
          if (record['server_revision'] != reviewed.baseRow.revision ||
              snapshotFingerprint(latest.snapshot) !=
                  reviewed.baseRow.baseline) {
            throw StateError(
              'Cloud food or meal changed; sync before reviewing',
            );
          }
        }
      }
      if (!more) return;
      cursor = next;
    }
    throw StateError(
      'Sync nutrition backup before reviewing the printed label',
    );
  }

  Map<String, Object?> _markPrintedLabelReview(Map<String, Object?> record) => {
    ...record,
    _printedLabelReviewRequired: true,
  };

  Future<void> _resolvePrintedLabelConflict(
    RestoreJournalEntry row, {
    required bool keepLocal,
    required String? expectedToken,
  }) async {
    await _authorized('nutrition');
    final reviewed = await database.transaction(
      () => _readPrintedLabelReview(row),
    );
    if (reviewed == null || reviewed.token != expectedToken) {
      throw StateError('Printed label changed; refresh before choosing');
    }
    await _verifyPrintedLabelBase(reviewed);
    final refreshed = await _refreshPrintedLabelConflict(row);
    final reviewedRemote = {...row.conflict!}
      ..remove(_printedLabelReviewRequired);
    await _authorized('nutrition');
    if (jsonEncode(_canonical(refreshed)) !=
        jsonEncode(_canonical(reviewedRemote))) {
      await database.transaction(() async {
        _guard();
        await _cacheNutritionSidecarRecord(refreshed);
        final latest = (await journal.entry(row.key))!;
        latest.conflict = _markPrintedLabelReview(refreshed);
        await journal.save(latest);
      });
      throw StateError('Cloud printed label changed; refresh before choosing');
    }
    await database.transaction(() async {
      _guard();
      final latest = await journal.entry(row.key);
      final current = latest == null
          ? null
          : await _readPrintedLabelReview(latest);
      if (latest == null || current == null || current.token != expectedToken) {
        throw StateError('Printed label changed; refresh before choosing');
      }
      await journal.preserve(row.key, {
        'base': current.snapshot.toJson(),
        'local': current.local.toJson(),
        'remote': refreshed,
      });
      latest.revision = refreshed['server_revision']! as int;
      latest.baseline = current.remote.fingerprint;
      latest.recovery = refreshed;
      latest.conflict = null;
      if (keepLocal &&
          current.local.fingerprint != current.remote.fingerprint) {
        await _stagePrintedLabelSidecar(
          latest,
          (
            snapshot: current.snapshot,
            itemId: current.itemId,
            kind: latest.type,
            attachment: current.local,
            clearIntent: null,
          ),
          base: current.baseRow.baseline!,
          reviewed: true,
        );
      } else if (!keepLocal) {
        final result = await codec.applyPrintedLabels(
          current.snapshot,
          current.remote,
        );
        final matched = latest.type == 'food_label'
            ? result.matchedFoods
            : result.matchedMealItems;
        if (!matched.contains(current.itemId)) {
          throw StateError('The printed-label target no longer matches');
        }
      }
      _guard();
      await journal.save(latest);
    });
  }

  Future<Set<String>> _heldPrintedLabelSidecars() async =>
      _nutritionSidecarKey == null
      ? const {}
      : {
          for (final row in await journal.entries(_printedLabelSidecarScope))
            if (row.conflict != null ||
                row.pendingSnapshot?['reviewed_target'] != null)
              row.id,
        };

  CloudPrintedLabelAttachment? _holdReviewedPrintedLabels(
    CloudNutritionSnapshot snapshot,
    CloudPrintedLabelAttachment? labels,
    Set<String> held,
  ) {
    final key = _nutritionSidecarKey;
    if (key == null || labels == null || held.isEmpty) return labels;
    final foods = {...labels.foods};
    final items = {...labels.mealItems};
    final kind = snapshot.type == 'food' ? 'food_label' : 'meal_item_label';
    final values = kind == 'food_label' ? foods : items;
    values.removeWhere(
      (id, _) => held.contains(_printedLabelId(key, kind, snapshot.id, id)),
    );
    return CloudPrintedLabelAttachment.build(
      snapshot: snapshot,
      ownerId: ownerId,
      foods: foods,
      mealItems: items,
    );
  }

  Future<bool> _isPendingPrintedLabelReviewCurrent(
    RestoreJournalEntry row,
  ) async {
    final target = _sidecarObject(row.pendingSnapshot?['reviewed_target']);
    final snapshotId = target['snapshot_id'];
    final itemId = target['item_id'];
    final expected = row.pending?['expected_revision'];
    final cachedRevision = row.recovery?['server_revision'];
    final key = _nutritionSidecarKey;
    if (key == null ||
        snapshotId is! String ||
        itemId is! String ||
        _printedLabelId(key, row.type, snapshotId, itemId) != row.id ||
        expected is! int ||
        cachedRevision is! int ||
        cachedRevision < expected) {
      return false;
    }
    // Leave a possibly accepted request available to the existing idempotent
    // receipt path when its exact ciphertext is already today's cloud value.
    if (cachedRevision > expected &&
        (cachedRevision != expected + 1 ||
            jsonEncode(_canonical(row.pending?['payload'])) !=
                jsonEncode(_canonical(row.recovery?['payload'])))) {
      return false;
    }
    final snapshot = await _acceptedPrintedLabelTarget(row, snapshotId);
    if (snapshot == null || snapshotFingerprint(snapshot) != target['base']) {
      return false;
    }
    final current = await _currentSinglePrintedLabel(row, snapshot, itemId);
    return current?.fingerprint == row.pendingSnapshot?['fingerprint'];
  }

  Future<void> _returnChangedPrintedLabelReview(RestoreJournalEntry row) async {
    final latest = row.recovery;
    if (latest == null) {
      throw const _RestoreFailure('printed_label_review_record_unavailable');
    }
    await database.transaction(() async {
      _guard();
      await journal.preserve(row.key, {
        'pending': row.pending,
        'remote': latest,
      });
      row.revision = latest['server_revision']! as int;
      row.conflict = _markPrintedLabelReview(latest);
      row.clearPending();
      await journal.save(row);
    });
  }
}
