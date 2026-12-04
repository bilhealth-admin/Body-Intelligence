part of 'cloud_restore_v2_engine.dart';

const _layoutKind = CloudCustomMealSlotLayoutCodec.recordKind;
const _customMealKind = CloudCustomDiaryMeal.recordKind;
const _customDiaryNutrition = 'nutrition';
final _customDiaryDigest = RegExp(r'^[0-9a-f]{64}$');

typedef _CustomDiaryReport = ({
  int pushed,
  int pulled,
  int applied,
  String? reason,
});

/// Only hashes and the sealed payload may be retained in the sync journal.
final class _CustomDiaryValue {
  const _CustomDiaryValue({
    required this.kind,
    required this.id,
    required this.mutation,
    required this.fingerprint,
    this.layout,
    this.meal,
    this.clear,
  });

  final String kind, id, mutation, fingerprint;
  final CloudCustomMealSlotLayout? layout;
  final CloudCustomDiaryMeal? meal;
  final Map<String, Object?>? clear;
}

extension _CloudCustomDiaryExchange on CloudRestoreV2Engine {
  String get _customDiaryScope => 'nutrition_custom_diary_v1_$keyId';

  DiaryMealSlotsRepository get _customSlotRepository =>
      DiaryMealSlotsRepository(PreferencesRepository(database));

  CloudCustomMealSlotLayoutCodec _customDiaryLayoutCodec(Uint8List key) =>
      CloudCustomMealSlotLayoutCodec(
        ownerId: ownerId,
        keyId: keyId,
        accountKey: key,
        ownerIsCurrent: ownerIsCurrent,
      );

  RestoreJournalEntry _newCustomDiaryRow(String kind, String id) =>
      RestoreJournalEntry(scope: _customDiaryScope, type: kind, id: id);

  _CustomDiaryValue _layoutValue(CloudCustomMealSlotLayout layout) =>
      _CustomDiaryValue(
        kind: _layoutKind,
        id: layout.recordId,
        mutation: 'set',
        fingerprint: layout.fingerprint,
        layout: layout,
      );

  _CustomDiaryValue _mealValue(CloudCustomDiaryMeal meal, Uint8List key) {
    final clear = meal.encode(accountKey: key, keyId: keyId);
    return _CustomDiaryValue(
      kind: _customMealKind,
      id: clear['record_id']! as String,
      mutation: meal.deleted ? 'clear' : 'set',
      fingerprint: sha256
          .convert(utf8.encode(jsonEncode(_canonical(clear))))
          .toString(),
      meal: meal,
      clear: clear,
    );
  }

  Future<_CustomDiaryValue> _readCustomDiaryRecord(
    Map<String, Object?> record,
    Uint8List key,
    CloudCustomMealSlotLayoutCodec layoutCodec,
  ) async {
    final kind = record['record_kind'];
    final mutation = record['mutation'];
    final id = record['record_id'];
    final revision = record['server_revision'];
    final sequence = record['change_sequence'];
    if (record['owner_id'] != ownerId ||
        id is! String ||
        !_customDiaryDigest.hasMatch(id) ||
        revision is! int ||
        revision < 1 ||
        sequence is! int ||
        sequence < 1) {
      throw const _RestoreFailure('invalid_custom_diary_record');
    }
    final payload = _sidecarObject(record['payload']);
    if (payload['key_id'] != keyId) {
      throw const _RestoreFailure('custom_diary_key_mismatch');
    }
    if (kind == _layoutKind && mutation == 'set') {
      final layout = await layoutCodec.open(
        ownerId: ownerId,
        recordId: id,
        recordKind: _layoutKind,
        payload: payload,
      );
      return _layoutValue(layout);
    }
    if (kind == _customMealKind && (mutation == 'set' || mutation == 'clear')) {
      final clear = await cipher.decrypt(payload);
      _guard();
      return _mealValue(
        CloudCustomDiaryMeal.decode(
          clear,
          accountKey: key,
          ownerId: ownerId,
          keyId: keyId,
          recordId: id,
          mutation: mutation! as String,
        ),
        key,
      );
    }
    throw const _RestoreFailure('unsupported_custom_diary_record');
  }

  Future<Map<String, _CustomDiaryValue>> _captureCustomDiary(
    Uint8List key,
    CloudCustomMealSlotLayoutCodec layoutCodec,
  ) async {
    final layout = await layoutCodec.captureInCurrentTransaction(
      _customSlotRepository,
    );
    final records = {layout.recordId: _layoutValue(layout)};
    for (final meal in await codec.captureCustomDiaryMeals()) {
      final value = _mealValue(meal, key);
      records[value.id] = value;
    }
    return records;
  }

  Future<bool> _prepareCustomDiaryOperations(
    Map<String, _CustomDiaryValue> local,
    CloudCustomMealSlotLayoutCodec layoutCodec,
    int maximumBytes,
  ) async {
    final layout = local[layoutCodec.recordId]!;
    var oversized = false;
    for (final value in local.values) {
      final row =
          await journal.entry(_newCustomDiaryRow(value.kind, value.id).key) ??
          _newCustomDiaryRow(value.kind, value.id);
      if (row.pending != null ||
          row.conflict != null ||
          row.recovery != null ||
          row.baseline == value.fingerprint ||
          (row.revision == 0 && value.layout?.definitions.isEmpty == true)) {
        continue;
      }
      if (value.meal != null) {
        final layoutRow = await journal.entry(
          _newCustomDiaryRow(_layoutKind, layout.id).key,
        );
        if (layoutRow?.baseline != layout.fingerprint ||
            layoutRow?.conflict != null) {
          continue;
        }
      }
      final payload = value.layout != null
          ? await layoutCodec.seal(value.layout!)
          : {...await cipher.encrypt(value.clear!), 'key_id': keyId};
      _guard();
      // Server measures jsonb's spaced serialization, so retain margin.
      if (utf8.encode(jsonEncode(payload)).length > maximumBytes - 128) {
        oversized = true;
        continue;
      }
      row.pendingSnapshot = {'fingerprint': value.fingerprint};
      row.pending = {
        'operation_id': const Uuid().v4(),
        'record_kind': value.kind,
        'record_id': value.id,
        'expected_revision': row.revision,
        'mutation': value.mutation,
        'payload': payload,
      };
      await journal.save(row);
    }
    return oversized;
  }

  Future<int> _receiveCustomDiaryReceipts(
    List<Object?> receipts,
    List<RestoreJournalEntry> outgoing,
    Uint8List key,
    CloudCustomMealSlotLayoutCodec layoutCodec,
  ) async {
    final awaited = {
      for (final row in outgoing) row.pending!['operation_id']: row,
    };
    var accepted = 0;
    for (final raw in receipts) {
      final receipt = _sidecarObject(raw);
      final row = awaited.remove(receipt['operation_id']);
      final revision = receipt['server_revision'];
      if (row == null || revision is! int || revision <= row.revision) {
        throw const _RestoreFailure('invalid_custom_diary_receipt');
      }
      if (receipt['outcome'] == 'accepted' && revision == row.revision + 1) {
        final fingerprint = row.pendingSnapshot?['fingerprint'];
        if (fingerprint is! String ||
            !_customDiaryDigest.hasMatch(fingerprint)) {
          throw const _RestoreFailure('invalid_custom_diary_journal');
        }
        row.revision = revision;
        row.baseline = fingerprint;
        row.clearPending();
        accepted++;
      } else if (receipt['outcome'] == 'conflict') {
        final remote = _sidecarObject(receipt['current_record']);
        final value = await _readCustomDiaryRecord(remote, key, layoutCodec);
        if (value.kind != row.type ||
            value.id != row.id ||
            remote['server_revision'] != revision) {
          throw const _RestoreFailure('invalid_custom_diary_conflict');
        }
        row.conflict = remote;
      } else {
        throw const _RestoreFailure('invalid_custom_diary_receipt');
      }
      await journal.save(row);
    }
    if (awaited.isNotEmpty) {
      throw const _RestoreFailure('missing_custom_diary_receipt');
    }
    return accepted;
  }

  Future<bool> _acceptCustomDiaryRecord(
    RestoreJournalEntry row,
    Map<String, Object?> record,
    _CustomDiaryValue remote,
    Map<String, _CustomDiaryValue> local,
    CloudCustomMealSlotLayoutCodec layoutCodec,
  ) async {
    final revision = record['server_revision']! as int;
    if (revision <= row.revision) return false;
    final current = local[row.id];
    if (current?.fingerprint != remote.fingerprint &&
        (row.conflict != null ||
            row.pending != null ||
            (current != null &&
                current.layout?.definitions.isEmpty != true &&
                current.fingerprint != row.baseline))) {
      row.conflict = record;
      row.recovery = null;
      await journal.save(row);
      return false;
    }
    var applied = false;
    if (current?.fingerprint != remote.fingerprint) {
      if (remote.layout case final layout?) {
        // Archive is explicit. A missing definition is never a deletion.
        final prior = current!.layout!;
        final incomingIds = layout.definitions.map((slot) => slot.id).toSet();
        if (!incomingIds.containsAll(
          prior.definitions.map((slot) => slot.id),
        )) {
          row.conflict = record;
          row.recovery = null;
          await journal.save(row);
          return false;
        }
        await layoutCodec.installInCurrentTransaction(
          _customSlotRepository,
          layout,
          expectedLocal: prior.definitions,
        );
        applied = true;
      } else {
        final slot = remote.meal!.slotId;
        final definitions = local[layoutCodec.recordId]!.layout!.definitions;
        if (!definitions.any((definition) => definition.id == slot)) {
          // A later cursor page can contain the latest version of the layout.
          row.recovery = record;
          await journal.save(row);
          return false;
        }
        await codec.applyCustomDiaryMeal(remote.meal!);
        applied = true;
      }
      local[row.id] = remote;
    }
    row.revision = revision;
    row.baseline = remote.fingerprint;
    row.conflict = null;
    row.recovery = null;
    row.clearPending();
    await journal.save(row);
    return applied;
  }

  Future<int> _receiveCustomDiaryRecords(
    List<Object?> records,
    int previousCursor,
    int cursor,
    Uint8List key,
    CloudCustomMealSlotLayoutCodec layoutCodec,
  ) async {
    final inbound = <(Map<String, Object?>, _CustomDiaryValue)>[];
    var lastSequence = previousCursor;
    for (final raw in records) {
      final record = _sidecarObject(raw);
      final value = await _readCustomDiaryRecord(record, key, layoutCodec);
      final sequence = record['change_sequence']! as int;
      if (sequence <= lastSequence || sequence > cursor) {
        throw const _RestoreFailure('invalid_custom_diary_sequence');
      }
      lastSequence = sequence;
      inbound.add((record, value));
    }
    if (lastSequence != cursor) {
      throw const _RestoreFailure('invalid_custom_diary_cursor');
    }
    final existing = await journal.entries(_customDiaryScope);
    if (inbound.isEmpty && !existing.any((row) => row.recovery != null)) {
      return 0;
    }
    // A layout and its dependent meals are installed in one transaction.
    final local = await _captureCustomDiary(key, layoutCodec);
    var applied = 0;
    for (final kind in [_layoutKind, _customMealKind]) {
      for (final (record, value) in inbound.where(
        (pair) => pair.$2.kind == kind,
      )) {
        final identity = _newCustomDiaryRow(value.kind, value.id);
        final row = await journal.entry(identity.key) ?? identity;
        if (await _acceptCustomDiaryRecord(
          row,
          record,
          value,
          local,
          layoutCodec,
        )) {
          applied++;
        }
      }
    }
    for (final row in await journal.entries(_customDiaryScope)) {
      if (row.recovery case final deferred?) {
        final value = await _readCustomDiaryRecord(deferred, key, layoutCodec);
        if (await _acceptCustomDiaryRecord(
          row,
          deferred,
          value,
          local,
          layoutCodec,
        )) {
          applied++;
        }
      }
    }
    return applied;
  }

  Future<_CustomDiaryReport> _syncCustomDiary() async {
    final key = _nutritionSidecarKey;
    final target = transport;
    if (key == null || target is! CloudCustomDiarySlotsTransport) {
      return (pushed: 0, pulled: 0, applied: 0, reason: null);
    }
    final wire = target as CloudCustomDiarySlotsTransport;
    final layoutCodec = _customDiaryLayoutCodec(key);
    await _authorized(_customDiaryNutrition);
    final capabilities = await wire.customDiarySlotsCapabilities();
    _guard();
    if (capabilities.isEmpty) {
      final layout = await database.transaction(
        () => layoutCodec.captureInCurrentTransaction(_customSlotRepository),
      );
      return (
        pushed: 0,
        pulled: 0,
        applied: 0,
        reason: layout.definitions.isEmpty
            ? null
            : 'custom_diary_server_unsupported',
      );
    }
    final kinds = capabilities['record_kinds'];
    final maximumBytes = capabilities['max_record_bytes'];
    final maxBatchCount = capabilities['max_batch_size'];
    final maxBatchBytes = capabilities['max_batch_bytes'];
    final maxPageSize = capabilities['max_page_size'];
    if (capabilities['protocol_version'] != 1 ||
        capabilities['scope'] != _customDiaryNutrition ||
        kinds is! List ||
        !kinds.contains(_layoutKind) ||
        !kinds.contains(_customMealKind) ||
        maximumBytes is! int ||
        maximumBytes < 1024 ||
        maxBatchCount is! int ||
        maxBatchCount < 1 ||
        maxBatchBytes is! int ||
        maxBatchBytes < 2048 ||
        maxPageSize is! int ||
        maxPageSize < 1) {
      throw const _RestoreFailure('invalid_custom_diary_capabilities');
    }
    final pageLimit = pageSize.clamp(1, maxPageSize).clamp(1, 50).toInt();
    final recordLimit = maximumBytes.clamp(1024, maxBatchBytes - 512).toInt();
    final batchLimit = maxBatchCount.clamp(1, pageLimit).toInt();
    var pushed = 0, pulled = 0, applied = 0;
    int? generation;
    String? reason;
    for (var page = 0; page < maximumPages; page++) {
      final oversized = await database.transaction(() async {
        _guard();
        return _prepareCustomDiaryOperations(
          await _captureCustomDiary(key, layoutCodec),
          layoutCodec,
          recordLimit,
        );
      });
      final rows = await journal.entries(_customDiaryScope);
      final layouts = rows.where((row) => row.type == _layoutKind);
      final layoutBlocked = layouts.any(
        (row) => row.conflict != null || row.pending != null,
      );
      final outgoing = <RestoreJournalEntry>[];
      var batchBytes = 2;
      for (final row in rows) {
        final operation = row.pending;
        if (operation == null ||
            row.conflict != null ||
            (layoutBlocked && row.type != _layoutKind)) {
          continue;
        }
        final operationBytes = utf8.encode(jsonEncode(operation)).length + 144;
        if (outgoing.length >= batchLimit ||
            batchBytes + operationBytes > maxBatchBytes) {
          break;
        }
        outgoing.add(row);
        batchBytes += operationBytes;
      }
      final before = await journal.cursor(_customDiaryScope);
      await _authorized(_customDiaryNutrition);
      final response = await wire.syncCustomDiarySlots(
        deviceId: deviceId,
        cursor: before,
        operations: outgoing.map((row) => row.pending!).toList(),
        limit: pageLimit,
        keyId: keyId,
      );
      final version = response['key_version'];
      final cursor = response['cursor'];
      final receipts = response['receipts'];
      final records = response['records'];
      final hasMore = response['has_more'];
      if (response['protocol_version'] != 1 ||
          response['scope'] != _customDiaryNutrition ||
          version is! int ||
          version < 1 ||
          (generation != null && generation != version) ||
          cursor is! int ||
          cursor < before ||
          receipts is! List ||
          receipts.length != outgoing.length ||
          records is! List ||
          records.length > pageLimit ||
          hasMore is! bool ||
          (hasMore && cursor == before)) {
        throw const _RestoreFailure('invalid_custom_diary_page');
      }
      generation = version;
      await _authorized(_customDiaryNutrition);
      final counts = await database.transaction(() async {
        _guard();
        final stored = await _receiveCustomDiaryReceipts(
          receipts,
          outgoing,
          key,
          layoutCodec,
        );
        final installed = await _receiveCustomDiaryRecords(
          records,
          before,
          cursor,
          key,
          layoutCodec,
        );
        _guard();
        await journal.advance(_customDiaryScope, cursor);
        return (stored, installed);
      });
      pushed += counts.$1;
      applied += counts.$2;
      pulled += records.length;
      if (!hasMore && outgoing.isEmpty && records.isEmpty) {
        if (oversized) reason = 'custom_diary_record_too_large';
        final journalRows = await journal.entries(_customDiaryScope);
        if (journalRows.any((row) => row.recovery != null)) {
          reason ??= 'custom_diary_layout_pending';
        }
        break;
      }
      if (page == maximumPages - 1) reason = 'custom_diary_page_limit';
    }
    return (pushed: pushed, pulled: pulled, applied: applied, reason: reason);
  }
}
