import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/preferences_repository.dart';
import 'diary_event_capture.dart';
import 'diary_event_sync_codec.dart';
import 'diary_event_sync_ports.dart';
import 'local_data_account_boundary.dart';
part 'diary_event_sync_journal_records.dart';

enum DiaryEventApplyOutcome { applied, deferred, review }

typedef DiaryEventLocalChange = ({
  String recordKey,
  String? eventUuid,
  int revision,
  int sequence,
  bool tombstone,
  OpenedDiaryEvent? opened,
});

/// The callback writes only to the journal's owner database. It runs inside
/// the transaction that advances the cursor or acknowledges a deferred row.
typedef ApplyDiaryEvent =
    Future<DiaryEventApplyOutcome> Function(DiaryEventLocalChange change);

typedef DiaryEventJournalHead = ({
  String? eventUuid,
  int revision,
  int sequence,
  bool tombstone,
  DiaryEventApplyOutcome? outcome,
});

typedef DiaryEventJournalConflict = ({
  String operationJson,
  Map<String, Object?> receipt,
});

final class DiaryEventJournalBatch {
  const DiaryEventJournalBatch._(
    this.epoch,
    this._token,
    this.cursor,
    this.operationJson,
  );

  final String epoch;
  final String _token;
  final int cursor;
  final List<String> operationJson;

  List<Map<String, Object?>> get operations =>
      List.unmodifiable(operationJson.map(_readOperation));
}

/// V1 journal lives in the event database so local mutation, restored records,
/// and cursor updates share one SQLite transaction. Each record gets its own
/// preference row. The existing local-data clear removes these rows as well.
final class DiaryEventSyncJournal {
  DiaryEventSyncJournal({
    required AppDatabase database,
    required this.ownerId,
    required this.scope,
    required this._isCurrent,
  }) : _database = database,
       _preferences = PreferencesRepository(database),
       _boundary = LocalDataAccountBoundary(database) {
    if (!_uuid.hasMatch(ownerId) || database.localOwnerId != ownerId) {
      throw ArgumentError('Invalid owner database for diary event journal');
    }
  }

  final AppDatabase _database;
  final PreferencesRepository _preferences;
  final LocalDataAccountBoundary _boundary;
  final bool Function() _isCurrent;
  final String ownerId;
  final DiaryEventSyncScope scope;

  String get _scopePrefix =>
      DiaryEventCapture.scopeStoragePrefix(ownerId, scope);
  String get _consentKey => '${_scopePrefix}consent';
  String get _dataPrefix => '${_scopePrefix}epoch.';
  String _prefix(String epoch) => '$_dataPrefix$epoch.';

  /// Observes the server's consent CAS without carrying requests or keys into
  /// another grant, even after a full local reset and a repeated server epoch.
  Future<void> observeConsent(DiaryEventConsent consent) => _atomic(() async {
    final epoch = consent.epoch;
    _sequence(consent.revision);
    if (epoch != null && (!_uuid.hasMatch(epoch) || consent.revision == 0)) {
      throw const FormatException('Invalid diary event journal consent');
    }
    final old = await _grant();
    final sameGrant =
        old != null && consent.revision == old.revision && epoch == old.epoch;
    if (sameGrant && (epoch == null || old.captureEnabled == true)) return;
    if (!sameGrant && old != null && consent.revision <= old.revision) {
      throw StateError('Diary event consent already changed');
    }
    if (!sameGrant && epoch != null && old?.epoch == epoch) {
      throw const FormatException(
        'A diary event epoch was reused across consent revisions',
      );
    }
    if (old?.epoch != epoch || epoch == null) await _clearEpochRows();
    await _preferences.set(
      _consentKey,
      jsonEncode({
        'revision': consent.revision,
        'epoch': epoch,
        'captureEnabled': epoch != null,
        'token': old?.epoch == epoch && old != null
            ? old.token
            : const Uuid().v4(),
      }),
    );
  });

  /// Reset cached sync state while keeping the latest consent revision. This
  /// can run during a current owner's sign-out cleanup or local sync reset.
  Future<void> forgetLocalSyncState() => _atomic(() async {
    final state = await _grant();
    await _clearEpochRows();
    if (state != null) {
      await _preferences.set(
        _consentKey,
        jsonEncode({
          'revision': state.revision,
          'epoch': state.epoch,
          'captureEnabled': false,
          'token': const Uuid().v4(),
        }),
      );
    }
  });

  /// The caller has already made the local change or supplies it to co-commit.
  /// One unresolved CAS per occurrence avoids resealing a possibly sent write.
  Future<void> queue({
    required DiaryEventSyncCodec codec,
    required String eventUuid,
    required Map<String, Object?> operation,
    Future<void> Function()? commitLocal,
  }) async {
    _checkCodec(codec);
    final raw = jsonEncode(operation);
    final request = _readOperation(raw);
    final key = request['record_key']! as String;
    final id = request['operation_id']! as String;
    final revision = request['expected_revision']! as int;
    if (codec.recordKeyFor(eventUuid) != key) {
      throw const FormatException('Diary event operation identity mismatch');
    }
    if (request['mutation'] == 'put') {
      final opened = await codec.open(
        recordKey: key,
        recordRevision: revision + 1,
        sealed: request['sealed']! as Map<String, Object?>,
      );
      if (opened.operationId != id || opened.eventUuid != eventUuid) {
        throw const FormatException('Diary event operation seal mismatch');
      }
    }
    await _atomic(() async {
      await _active(codec.epoch);
      final prefix = _prefix(codec.epoch);
      final byRecordKey = '${prefix}outgoing.$key';
      final pendingKey = '${prefix}pending.$id';
      final exact = await _preferences.get(pendingKey);
      final outgoingId = await _preferences.get(byRecordKey);
      if (exact == raw && outgoingId == id) return;
      if (exact != null ||
          outgoingId != null ||
          await _preferences.get('${prefix}conflict.$key') != null) {
        throw StateError('Diary event already has an unresolved operation');
      }
      final head = await _head(prefix, key);
      if (head.tombstone ||
          revision != head.revision ||
          (head.eventUuid != null && head.eventUuid != eventUuid)) {
        throw StateError(
          'Diary event revision no longer accepts this operation',
        );
      }
      await commitLocal?.call();
      head.eventUuid = eventUuid;
      await _preferences.setManyInCurrentTransaction({
        pendingKey: raw,
        byRecordKey: id,
        '${prefix}record.$key': head.encode(),
      });
    });
  }

  Future<DiaryEventJournalBatch> beginBatch(
    DiaryEventSyncCodec codec, {
    int limit = 50,
  }) => _atomic(() async {
    _checkCodec(codec);
    if (limit < 1 || limit > 50) throw ArgumentError.value(limit, 'limit');
    final state = await _active(codec.epoch);
    final prefix = _prefix(codec.epoch);
    final rows =
        await (_database.select(_database.preferences)
              ..where((row) => _withPrefix(row.key, '${prefix}pending.'))
              ..orderBy([
                (row) => OrderingTerm.asc(row.updatedAt),
                (row) => OrderingTerm.asc(row.key),
              ])
              ..limit(limit))
            .get();
    return DiaryEventJournalBatch._(
      codec.epoch,
      state.token,
      await _cursor(prefix),
      List.unmodifiable(rows.map((row) => row.value)),
    );
  });

  Future<DiaryEventJournalHead?> lookup(
    DiaryEventSyncCodec codec,
    String eventUuid,
  ) => _atomic(() async {
    _checkCodec(codec);
    await _active(codec.epoch);
    final key = codec.recordKeyFor(eventUuid);
    final head = await _head(_prefix(codec.epoch), key);
    if (head.revision == 0 && head.eventUuid == null) return null;
    return head.view;
  });

  /// A reinstall or reset has to pull through the first complete page chain
  /// before an import can rely on the absence of a tombstone in this epoch.
  Future<bool> mayImport(DiaryEventSyncCodec codec, String eventUuid) =>
      _atomic(() async {
        _checkCodec(codec);
        await _active(codec.epoch);
        final prefix = _prefix(codec.epoch);
        final key = codec.recordKeyFor(eventUuid);
        return await _preferences.get('${prefix}initialPullComplete') == '1' &&
            !(await _head(prefix, key)).tombstone;
      });

  Future<DiaryEventJournalConflict?> lookupConflict(
    DiaryEventSyncCodec codec,
    String eventUuid,
  ) => _atomic(() async {
    _checkCodec(codec);
    await _active(codec.epoch);
    return _conflict(_prefix(codec.epoch), codec.recordKeyFor(eventUuid));
  });

  /// Exposes unresolved local CAS and peer-apply review to the sync result.
  Future<bool> hasUnresolvedReview(
    DiaryEventSyncCodec codec,
  ) => _atomic(() async {
    _checkCodec(codec);
    await _active(codec.epoch);
    final prefix = _prefix(codec.epoch);
    final upgradedKey = '${prefix}reviewIndexV1';
    if (await _preferences.get(upgradedKey) == null) {
      // An owner may already have journal heads written before their review
      // index was introduced. Upgrade them entirely within this transaction.
      final records = '${prefix}record.';
      final rows = await _database
          .customSelect(
            "select key from preferences where key >= ? and key < ? and json_extract(value, '\$.outcome') = 'review'",
            variables: [
              Variable(records),
              Variable('${records.substring(0, records.length - 1)}/'),
            ],
            readsFrom: {_database.preferences},
          )
          .get();
      await _preferences.setManyInCurrentTransaction({
        upgradedKey: '1',
        for (final row in rows)
          '${prefix}review.${row.read<String>('key').substring(records.length)}':
              '1',
      });
    }
    return await (_database.select(_database.preferences)
              ..where(
                (row) =>
                    _withPrefix(row.key, '${prefix}conflict.') |
                    _withPrefix(row.key, '${prefix}review.'),
              )
              ..limit(1))
            .getSingleOrNull() !=
        null;
  });

  /// Removes a conflict only after the caller has reviewed the exact receipt.
  /// This never deletes a persisted record, tombstone or operation in flight.
  Future<void> dismissConflict({
    required DiaryEventSyncCodec codec,
    required String eventUuid,
    required String operationId,
  }) => _atomic(() async {
    _checkCodec(codec);
    await _active(codec.epoch);
    final prefix = _prefix(codec.epoch);
    final key = codec.recordKeyFor(eventUuid);
    final conflict = await _conflict(prefix, key);
    if (conflict == null || conflict.receipt['operation_id'] != operationId) {
      throw StateError('Diary event conflict already changed');
    }
    await _preferences.remove('${prefix}conflict.$key');
  });

  /// Applies an exchange only to the exact local batch and cursor that sent it.
  /// A page either commits all outcomes and acknowledgements or advances nothing.
  Future<void> commitPage({
    required DiaryEventSyncCodec codec,
    required DiaryEventJournalBatch batch,
    required DiaryEventPage page,
    required ApplyDiaryEvent apply,
  }) async {
    _checkCodec(codec);
    if (codec.epoch != batch.epoch) {
      throw StateError('Diary event batch belongs to another epoch');
    }
    if (page.records.length > 50 ||
        page.receipts.length != batch.operationJson.length) {
      throw const FormatException('Invalid diary event journal page size');
    }
    final receipts = page.receipts
        .map(Map<String, Object?>.unmodifiable)
        .toList(growable: false);
    var last = batch.cursor;
    final keys = <String>{};
    final changes = <_RemoteChange>[];
    for (final row in page.records) {
      final change = await _RemoteChange.open(codec, row);
      if (change.sequence <= last || !keys.add(change.key)) {
        throw const FormatException('Invalid diary event page ordering');
      }
      last = change.sequence;
      changes.add(change);
    }
    if (last != page.nextCursor || (page.hasMore && changes.isEmpty)) {
      throw const FormatException('Invalid diary event journal cursor');
    }
    await _atomic(() async {
      final state = await _active(codec.epoch);
      final prefix = _prefix(codec.epoch);
      if (state.token != batch._token ||
          await _cursor(prefix) != batch.cursor) {
        throw StateError('Diary event batch is stale');
      }
      await _acceptReceipts(prefix, batch, receipts);
      for (final change in changes) {
        final head = await _head(prefix, change.key);
        if (!_acceptChange(head, change)) continue;
        await _apply(prefix, head, change, apply);
      }
      await _preferences.setManyInCurrentTransaction({
        '${prefix}cursor': '$last',
        if (!page.hasMore) '${prefix}initialPullComplete': '1',
      });
    });
  }

  /// Reprocess an exact parked record, for example when the legacy hydration
  /// parent becomes available. Newer records or deletions replace old staging.
  Future<DiaryEventApplyOutcome?> retryDeferred({
    required DiaryEventSyncCodec codec,
    required String recordKey,
    required ApplyDiaryEvent apply,
  }) => _atomic(() async {
    _checkCodec(codec);
    await _active(codec.epoch);
    if (!_recordKey.hasMatch(recordKey)) {
      throw const FormatException('Invalid diary event record key');
    }
    final prefix = _prefix(codec.epoch);
    final head = await _head(prefix, recordKey);
    final raw = head.parked;
    if (raw == null || head.outcome != DiaryEventApplyOutcome.deferred) {
      return null;
    }
    final change = await _RemoteChange.open(codec, _object(jsonDecode(raw)));
    if (recordKey != change.key ||
        head.fingerprint != change.fingerprint ||
        head.revision != change.revision ||
        head.sequence != change.sequence ||
        head.tombstone != change.tombstone) {
      throw const FormatException('Parked diary event identity changed');
    }
    return _apply(prefix, head, change, apply);
  });

  /// The restore runner can resume parked rows after reopening without waiting
  /// for the legacy parent feed to emit again. Use the last returned key to
  /// page past parents that are still absent.
  Future<List<String>> deferredRecordKeys(
    DiaryEventSyncCodec codec, {
    String? afterKey,
    int limit = 50,
  }) => _atomic(() async {
    _checkCodec(codec);
    await _active(codec.epoch);
    if (limit < 1 ||
        limit > 50 ||
        (afterKey != null && !_recordKey.hasMatch(afterKey))) {
      throw ArgumentError('Invalid diary event deferred page');
    }
    final prefix = '${_prefix(codec.epoch)}deferred.';
    final rows =
        await (_database.select(_database.preferences)
              ..where(
                (row) =>
                    _withPrefix(row.key, prefix) &
                    row.key.isBiggerThanValue('$prefix${afterKey ?? ''}'),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.key)])
              ..limit(limit))
            .get();
    return List.unmodifiable(
      rows.map((row) => row.key.substring(prefix.length)),
    );
  });

  Future<void> _acceptReceipts(
    String prefix,
    DiaryEventJournalBatch batch,
    List<Map<String, Object?>> receipts,
  ) async {
    final pending = <String, String>{
      for (final raw in batch.operationJson)
        _readOperation(raw)['operation_id']! as String: raw,
    };
    if (pending.length != receipts.length) {
      throw const FormatException('Incomplete diary event receipts');
    }
    for (final receipt in receipts) {
      final id = _identifier(receipt['operation_id']);
      final raw = pending.remove(id);
      final pendingKey = '${prefix}pending.$id';
      if (raw == null || raw != await _preferences.get(pendingKey)) {
        throw StateError(
          'Diary event receipt does not match the pending request',
        );
      }
      final request = _readOperation(raw);
      final key = request['record_key']! as String;
      final outstandingKey = '${prefix}outgoing.$key';
      final status = receipt['disposition'];
      final revision = _sequence(receipt['record_revision']);
      final sequence = _sequence(receipt['change_sequence']);
      if (receipt.length != 6 ||
          receipt['record_key'] != key ||
          receipt['replayed'] is! bool ||
          !const {'applied', 'conflict', 'tombstoned'}.contains(status) ||
          (revision == 0) != (sequence == 0) ||
          (status != 'conflict' && revision == 0) ||
          (status == 'applied' &&
              revision != (request['expected_revision']! as int) + 1) ||
          await _preferences.get(outstandingKey) != id) {
        throw const FormatException('Invalid diary event journal receipt');
      }
      if (status != 'applied') {
        await _preferences.set(
          '${prefix}conflict.$key',
          jsonEncode({'operation': raw, 'receipt': receipt}),
        );
      }
      if (status != 'conflict') {
        final head = await _head(prefix, key);
        final tombstone =
            status == 'tombstoned' || request['mutation'] == 'delete';
        if (_canAdvance(head, revision, sequence, tombstone)) {
          head.advance(revision, sequence, tombstone);
          await _saveHead(prefix, key, head);
        }
      }
      await _preferences.removeManyInCurrentTransaction([
        pendingKey,
        outstandingKey,
      ]);
    }
  }

  bool _acceptChange(_DiaryEventHead head, _RemoteChange change) {
    if (_canAdvance(head, change.revision, change.sequence, change.tombstone)) {
      head.advance(change.revision, change.sequence, change.tombstone);
    } else if (head.revision != change.revision) {
      return false;
    }
    final prior = head.fingerprint;
    if (prior != null && prior != change.fingerprint) {
      throw const FormatException(
        'Diary event revision has conflicting contents',
      );
    }
    return prior == null;
  }

  static bool _canAdvance(
    _DiaryEventHead head,
    int revision,
    int sequence,
    bool tombstone,
  ) {
    if (revision < head.revision) {
      if (sequence >= head.sequence) {
        throw const FormatException(
          'Older diary event revision has a newer sequence',
        );
      }
      return false;
    }
    if (revision == head.revision) {
      if (sequence != head.sequence || tombstone != head.tombstone) {
        throw const FormatException(
          'Conflicting diary event revision identity',
        );
      }
      return false;
    }
    if (sequence <= head.sequence || head.tombstone) {
      throw const FormatException(
        'Diary event revision crossed an ordering or tombstone fence',
      );
    }
    return true;
  }

  Future<DiaryEventApplyOutcome> _apply(
    String prefix,
    _DiaryEventHead head,
    _RemoteChange change,
    ApplyDiaryEvent apply,
  ) async {
    final uuid = change.opened?.eventUuid;
    if (head.eventUuid != null && uuid != null && head.eventUuid != uuid) {
      throw const FormatException(
        'Diary event record is bound to another occurrence',
      );
    }
    head.eventUuid ??= uuid;
    _checkVisit();
    final outcome = await apply((
      recordKey: change.key,
      eventUuid: head.eventUuid,
      revision: change.revision,
      sequence: change.sequence,
      tombstone: change.tombstone,
      opened: change.opened,
    ));
    head.fingerprint = change.fingerprint;
    head.outcome = outcome;
    head.parked = outcome == DiaryEventApplyOutcome.applied
        ? null
        : change.wire;
    await _saveHead(prefix, change.key, head);
    return outcome;
  }

  Future<void> _saveHead(
    String prefix,
    String key,
    _DiaryEventHead head,
  ) async {
    final deferredKey = '${prefix}deferred.$key';
    final reviewKey = '${prefix}review.$key';
    final deferred = head.outcome == DiaryEventApplyOutcome.deferred;
    final review = head.outcome == DiaryEventApplyOutcome.review;
    await _preferences.setManyInCurrentTransaction({
      '${prefix}record.$key': head.encode(),
      if (deferred) deferredKey: '1',
      if (review) reviewKey: '1',
    });
    await _preferences.removeManyInCurrentTransaction([
      if (!deferred) deferredKey,
      if (!review) reviewKey,
    ]);
  }

  Future<_DiaryEventHead> _head(String prefix, String key) async {
    final raw = await _preferences.get('${prefix}record.$key');
    return raw == null ? _DiaryEventHead() : _DiaryEventHead.decode(raw);
  }

  Future<DiaryEventJournalConflict?> _conflict(
    String prefix,
    String key,
  ) async {
    final raw = await _preferences.get('${prefix}conflict.$key');
    if (raw == null) return null;
    final value = _object(jsonDecode(raw));
    final operationJson = value['operation']! as String;
    final operation = _readOperation(operationJson);
    final receipt = _object(value['receipt']);
    if (operation['record_key'] != key ||
        receipt['record_key'] != key ||
        operation['operation_id'] != receipt['operation_id']) {
      throw const FormatException('Diary event conflict identity changed');
    }
    return (
      operationJson: operationJson,
      receipt: Map<String, Object?>.unmodifiable(receipt),
    );
  }

  Future<({int revision, String? epoch, String token, bool? captureEnabled})?>
  _grant() async {
    final raw = await _preferences.get(_consentKey);
    if (raw == null) return null;
    final value = _object(jsonDecode(raw));
    final epoch = value['epoch'];
    final revision = _sequence(value['revision']);
    final enabled = value['captureEnabled'];
    if ((epoch != null && revision == 0) ||
        (enabled != null && enabled is! bool)) {
      throw const FormatException('Invalid saved diary event consent');
    }
    return (
      revision: revision,
      epoch: epoch == null ? null : _identifier(epoch),
      token: _identifier(value['token']),
      captureEnabled: enabled as bool?,
    );
  }

  Future<({int revision, String? epoch, String token, bool? captureEnabled})>
  _active(String epoch) async {
    final stored = await _grant();
    if (stored == null ||
        stored.epoch != epoch ||
        stored.captureEnabled == false) {
      throw StateError('Diary event epoch is not active');
    }
    return stored;
  }

  Future<int> _cursor(String prefix) async {
    final value = await _preferences.get('${prefix}cursor');
    return value == null ? 0 : _sequence(int.tryParse(value));
  }

  Future<void> _clearEpochRows() async {
    await (_database.delete(
      _database.preferences,
    )..where((row) => _withPrefix(row.key, _dataPrefix))).go();
  }

  // Prefixes end in '.' and the remaining suffix is ASCII. The half-open
  // range uses the SQLite key index without wildcard behavior for scope names.
  static Expression<bool> _withPrefix(
    GeneratedColumn<String> key,
    String prefix,
  ) =>
      key.isBiggerOrEqualValue(prefix) &
      key.isSmallerThanValue('${prefix.substring(0, prefix.length - 1)}/');

  Future<T> _atomic<T>(Future<T> Function() action) =>
      _database.transaction(() async {
        _checkVisit();
        if (await _boundary.readBoundOwnerId() != ownerId) {
          throw StateError('Diary event database owner changed');
        }
        _checkVisit();
        final result = await action();
        if (await _boundary.readBoundOwnerId() != ownerId) {
          throw StateError('Diary event database owner changed');
        }
        _checkVisit();
        return result;
      });

  void _checkVisit() {
    if (!_isCurrent()) throw StateError('Diary event owner visit retired');
  }

  void _checkCodec(DiaryEventSyncCodec codec) {
    _checkVisit();
    if (codec.ownerId != ownerId || codec.scope != scope) {
      throw StateError('Diary event codec belongs to another scope');
    }
  }
}
