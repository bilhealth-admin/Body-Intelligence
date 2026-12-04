import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_journal.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_remote.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '00000000-0000-4000-8000-000000000001';
const _otherOwner = '00000000-0000-4000-8000-000000000002';
const _epoch = '00000000-0000-4000-8000-000000000011';
const _nextEpoch = '00000000-0000-4000-8000-000000000012';
const _first = '00000000-0000-4000-8000-000000000021';
const _second = '00000000-0000-4000-8000-000000000022';
const _put = '00000000-0000-4000-8000-000000000031';
const _otherPut = '00000000-0000-4000-8000-000000000032';
const _delete = '00000000-0000-4000-8000-000000000033';
const _thirdPut = '00000000-0000-4000-8000-000000000034';

void main() {
  final occurrence = DateTime.utc(2026, 12, 4, 0, 3, 2, 123, 456);
  final evidence = DiaryDayEvidence.capture(
    const DiaryDayPolicy.calendar().resolve(
      occurredAt: occurrence,
      selectedDate: DateTime(2026, 12, 3),
    ),
    observedZoneId: 'Asia/Amman',
    observedOffset: const Duration(hours: 3),
  );
  late _TestCipher primitive;
  late AppDatabase? database;
  late File file;
  late bool current;

  Future<AppDatabase> open() async {
    final db = AppDatabase.forTesting(
      NativeDatabase(file),
      localOwnerId: _owner,
    );
    database = db;
    await LocalDataAccountBoundary(db).bindAuthenticatedOwner(_owner);
    return db;
  }

  Future<AppDatabase> reopen() async {
    await database!.close();
    database = null;
    return open();
  }

  DiaryEventSyncJournal journal({
    DiaryEventSyncScope scope = DiaryEventSyncScope.waterEvidence,
  }) => DiaryEventSyncJournal(
    database: database!,
    ownerId: _owner,
    scope: scope,
    isCurrent: () => current,
  );

  DiaryEventSyncCodec codec({
    DiaryEventSyncScope scope = DiaryEventSyncScope.waterEvidence,
    String epoch = _epoch,
    String owner = _owner,
  }) => DiaryEventSyncCodec(
    ownerId: owner,
    scope: scope,
    epoch: epoch,
    scopeKey: Uint8List.fromList(List.filled(32, 1)),
    primitive: primitive,
  );

  Future<Map<String, Object?>> put(
    DiaryEventSyncCodec codec, {
    String eventUuid = _first,
    String operationId = _put,
    int revision = 0,
  }) => codec.put(
    eventUuid: eventUuid,
    operationId: operationId,
    expectedRevision: revision,
    evidence: evidence,
    exerciseLine: codec.scope == DiaryEventSyncScope.exerciseHistory
        ? {
            'eventUuid': eventUuid,
            'id': 'walk',
            'name': 'Brisk walk',
            'minutes': 15,
            'recordedAt': occurrence.toIso8601String(),
          }
        : null,
  );

  setUp(() async {
    current = true;
    primitive = _TestCipher();
    database = null;
    final directory = await Directory(
      '.dart_tool',
    ).createTemp('bil-d00-journal-');
    file = File('${directory.path}/owner.sqlite');
    addTearDown(() async {
      await database?.close();
      await for (final child in directory.list(followLinks: false)) {
        await child.delete();
      }
      await directory.delete();
    });
    await open();
  });

  test(
    'reopens exact pending bytes and rolls back the entire incoming page',
    () async {
      final crypto = codec();
      var j = journal();
      await j.observeConsent((revision: 1, epoch: _epoch));
      final request = await put(crypto);
      int localCommits = 0;
      await j.queue(
        codec: crypto,
        eventUuid: _first,
        operation: request,
        commitLocal: () async {
          ++localCommits;
          await PreferencesRepository(
            database!,
          ).set('fixture.local.prior', 'present');
        },
      );
      await j.queue(
        codec: crypto,
        eventUuid: _first,
        operation: request,
        commitLocal: () async => ++localCommits,
      );
      expect(localCommits, 1);
      expect(primitive.encryptions, 1);

      await reopen();
      j = journal();
      final batch = await j.beginBatch(crypto);
      expect(batch.operationJson, [jsonEncode(request)]);
      expect(jsonEncode(batch.operations.single), batch.operationJson.single);
      expect(
        () => (batch.operations.single['sealed']! as Map)['nonce'] = 'changed',
        throwsUnsupportedError,
      );
      expect(
        await PreferencesRepository(database!).get('fixture.local.prior'),
        'present',
      );
      expect(batch.cursor, 0);

      final peer = await put(
        crypto,
        eventUuid: _second,
        operationId: _otherPut,
      );
      final page = _page(
        receipts: [_receipt(request, 1, 1)],
        records: [_record(request, 1), _record(peer, 2)],
      );
      final writes = PreferencesRepository(database!);
      await expectLater(
        j.commitPage(
          codec: crypto,
          batch: batch,
          page: page,
          apply: (change) async {
            await writes.set(
              'fixture.applied.${change.eventUuid}',
              change.opened!.evidence.encode(),
            );
            if (change.eventUuid == _second) {
              throw StateError('fixture apply failure');
            }
            return DiaryEventApplyOutcome.applied;
          },
        ),
        throwsStateError,
      );
      expect(await writes.get('fixture.applied.$_first'), isNull);
      expect(await writes.get('fixture.applied.$_second'), isNull);
      expect((await j.lookup(crypto, _first))?.revision, 0);
      expect((await j.beginBatch(crypto)).cursor, 0);
      expect((await j.beginBatch(crypto)).operationJson, batch.operationJson);

      await j.commitPage(
        codec: crypto,
        batch: batch,
        page: page,
        apply: (change) async {
          await writes.set(
            'fixture.applied.${change.eventUuid}',
            change.opened!.evidence.encode(),
          );
          return DiaryEventApplyOutcome.applied;
        },
      );
      expect(await writes.get('fixture.applied.$_first'), evidence.encode());
      expect(await writes.get('fixture.applied.$_second'), evidence.encode());
      expect((await j.beginBatch(crypto)).cursor, 2);
      expect((await j.beginBatch(crypto)).operations, isEmpty);
      expect(primitive.encryptions, 2);
      await expectLater(
        j.commitPage(codec: crypto, batch: batch, page: page, apply: _applied),
        throwsStateError,
      );
    },
  );

  test(
    'persists deferred verified bytes and an unknown or known tombstone through reopening',
    () async {
      final crypto = codec();
      var j = journal();
      await j.observeConsent((revision: 1, epoch: _epoch));
      expect(await j.mayImport(crypto, _first), isFalse);
      final request = await put(crypto);
      final key = crypto.recordKeyFor(_first);
      await j.commitPage(
        codec: crypto,
        batch: await j.beginBatch(crypto),
        page: _page(records: [_record(request, 1)]),
        apply: (change) async {
          expect(change.opened?.evidence.eventInstant, occurrence);
          return DiaryEventApplyOutcome.deferred;
        },
      );
      expect(
        (await j.lookup(crypto, _first))?.outcome,
        DiaryEventApplyOutcome.deferred,
      );
      expect(await j.deferredRecordKeys(crypto), [key]);
      expect(await j.mayImport(crypto, _first), isTrue);

      await reopen();
      j = journal();
      expect((await j.beginBatch(crypto)).cursor, 1);
      expect(await j.deferredRecordKeys(crypto, limit: 1), [key]);
      expect(await j.deferredRecordKeys(crypto, afterKey: key), isEmpty);
      final result = await j.retryDeferred(
        codec: crypto,
        recordKey: key,
        apply: (change) async {
          expect(change.eventUuid, _first);
          expect(change.opened?.operationId, _put);
          expect(change.opened?.evidence.dayKey, '2026-12-03');
          return DiaryEventApplyOutcome.applied;
        },
      );
      expect(result, DiaryEventApplyOutcome.applied);
      expect(await j.deferredRecordKeys(crypto), isEmpty);
      expect(
        await j.retryDeferred(
          codec: crypto,
          recordKey: key,
          apply: _unexpected,
        ),
        isNull,
      );

      final deletion = crypto.delete(
        eventUuid: _first,
        operationId: _delete,
        expectedRevision: 1,
      );
      final firstSeenDeleted = crypto.delete(
        eventUuid: _second,
        operationId: _otherPut,
        expectedRevision: 0,
      );
      await j.commitPage(
        codec: crypto,
        batch: await j.beginBatch(crypto),
        page: _page(
          cursor: 1,
          records: [_record(deletion, 2), _record(firstSeenDeleted, 3)],
        ),
        apply: (change) async {
          expect(change.tombstone, isTrue);
          expect(change.eventUuid, change.sequence == 2 ? _first : null);
          expect(change.opened, isNull);
          return DiaryEventApplyOutcome.applied;
        },
      );
      await reopen();
      j = journal();
      expect((await j.lookup(crypto, _first))?.eventUuid, _first);
      expect((await j.lookup(crypto, _second))?.tombstone, isTrue);
      expect(await j.mayImport(crypto, _first), isFalse);
      expect(await j.mayImport(crypto, _second), isFalse);
      expect(
        await j.retryDeferred(
          codec: crypto,
          recordKey: key,
          apply: _unexpected,
        ),
        isNull,
      );
      await expectLater(
        j.queue(codec: crypto, eventUuid: _first, operation: request),
        throwsStateError,
      );

      await expectLater(
        j.commitPage(
          codec: crypto,
          batch: await j.beginBatch(crypto),
          page: _page(cursor: 3, records: [_record(request, 4)]),
          apply: _unexpected,
        ),
        throwsFormatException,
      );
      expect((await j.beginBatch(crypto)).cursor, 3);
      expect((await j.lookup(crypto, _first))?.revision, 2);
      expect(await j.mayImport(crypto, _first), isFalse);
    },
  );

  test(
    'owner retirement rolls back apply and epoch rotation purges only its scope',
    () async {
      final crypto = codec();
      final exercise = codec(scope: DiaryEventSyncScope.exerciseHistory);
      final j = journal();
      final ej = journal(scope: DiaryEventSyncScope.exerciseHistory);
      await j.observeConsent((revision: 1, epoch: _epoch));
      await ej.observeConsent((revision: 1, epoch: _epoch));
      final exerciseRequest = await put(exercise);
      await ej.queue(
        codec: exercise,
        eventUuid: _first,
        operation: exerciseRequest,
      );
      final request = await put(crypto);
      final batch = await j.beginBatch(crypto);
      final writes = PreferencesRepository(database!);
      await expectLater(
        j.commitPage(
          codec: crypto,
          batch: batch,
          page: _page(records: [_record(request, 1)]),
          apply: (change) async {
            await writes.set('fixture.retired', 'rolled back');
            current = false;
            return DiaryEventApplyOutcome.applied;
          },
        ),
        throwsStateError,
      );
      current = true;
      expect(await writes.get('fixture.retired'), isNull);
      expect((await j.beginBatch(crypto)).cursor, 0);
      expect(await j.lookup(crypto, _first), isNull);
      await expectLater(
        j.beginBatch(codec(owner: _otherOwner)),
        throwsStateError,
      );
      await expectLater(j.beginBatch(exercise), throwsStateError);

      await j.forgetLocalSyncState();
      await expectLater(
        j.commitPage(
          codec: crypto,
          batch: batch,
          page: _page(records: [_record(request, 1)]),
          apply: _unexpected,
        ),
        throwsStateError,
      );
      await expectLater(j.beginBatch(crypto), throwsStateError);
      await j.observeConsent((revision: 1, epoch: _epoch));
      final forgotten = await j.beginBatch(crypto);
      await j.queue(codec: crypto, eventUuid: _first, operation: request);
      await j.observeConsent((revision: 2, epoch: null));
      await expectLater(
        j.observeConsent((revision: 1, epoch: _epoch)),
        throwsStateError,
      );
      await j.observeConsent((revision: 3, epoch: _nextEpoch));
      final next = codec(epoch: _nextEpoch);
      expect((await j.beginBatch(next)).cursor, 0);
      expect((await j.beginBatch(next)).operations, isEmpty);
      expect(await j.lookup(next, _first), isNull);
      expect(await j.mayImport(next, _first), isFalse);
      await expectLater(
        j.commitPage(
          codec: crypto,
          batch: forgotten,
          page: _page(),
          apply: _unexpected,
        ),
        throwsStateError,
      );
      expect((await ej.beginBatch(exercise)).operationJson, [
        jsonEncode(exerciseRequest),
      ]);
    },
  );

  test(
    'preserves and upgrades unresolved peer review heads until a valid superseding record',
    () async {
      final crypto = codec();
      final j = journal();
      await j.observeConsent((revision: 1, epoch: _epoch));
      final request = await put(crypto);
      await j.commitPage(
        codec: crypto,
        batch: await j.beginBatch(crypto),
        page: _page(records: [_record(request, 1)]),
        apply: (_) async => DiaryEventApplyOutcome.review,
      );
      final prefix =
          'cloud.diaryEvents.v1.$_owner.water_evidence.epoch.$_epoch.';
      final key = crypto.recordKeyFor(_first);
      // Simulate an epoch created before the separate review index existed.
      await PreferencesRepository(database!).remove('${prefix}review.$key');
      expect(await j.hasUnresolvedReview(crypto), isTrue);
      final deletion = crypto.delete(
        eventUuid: _first,
        operationId: _delete,
        expectedRevision: 1,
      );
      await j.commitPage(
        codec: crypto,
        batch: await j.beginBatch(crypto),
        page: _page(cursor: 1, records: [_record(deletion, 2)]),
        apply: _applied,
      );
      expect(await j.hasUnresolvedReview(crypto), isFalse);
    },
  );

  test(
    'keeps exact unsuccessful CAS bytes available for explicit review',
    () async {
      final crypto = codec();
      final j = journal();
      await j.observeConsent((revision: 1, epoch: _epoch));
      final request = await put(crypto);
      await j.queue(codec: crypto, eventUuid: _first, operation: request);
      final receipt = _receipt(request, 0, 0, disposition: 'conflict');
      await j.commitPage(
        codec: crypto,
        batch: await j.beginBatch(crypto),
        page: _page(receipts: [receipt]),
        apply: _unexpected,
      );
      expect((await j.beginBatch(crypto)).operations, isEmpty);
      expect(await j.hasUnresolvedReview(crypto), isTrue);
      final conflict = await j.lookupConflict(crypto, _first);
      expect(conflict?.operationJson, jsonEncode(request));
      expect(conflict?.receipt, receipt);
      final next = await put(crypto, operationId: _thirdPut);
      await expectLater(
        j.queue(codec: crypto, eventUuid: _first, operation: next),
        throwsStateError,
      );
      await expectLater(
        j.dismissConflict(
          codec: crypto,
          eventUuid: _first,
          operationId: _otherPut,
        ),
        throwsStateError,
      );
      await j.dismissConflict(
        codec: crypto,
        eventUuid: _first,
        operationId: _put,
      );
      expect(await j.hasUnresolvedReview(crypto), isFalse);
      await j.queue(codec: crypto, eventUuid: _first, operation: next);
      expect((await j.beginBatch(crypto)).operationJson, [jsonEncode(next)]);
    },
  );
}

Future<DiaryEventApplyOutcome> _applied(DiaryEventLocalChange _) async =>
    DiaryEventApplyOutcome.applied;

Future<DiaryEventApplyOutcome> _unexpected(DiaryEventLocalChange _) async =>
    throw StateError('Unexpected local apply');

DiaryEventPage _page({
  int cursor = 0,
  List<Map<String, Object?>> receipts = const [],
  List<Map<String, Object?>> records = const [],
}) => (
  receipts: receipts,
  records: records,
  nextCursor: records.isEmpty
      ? cursor
      : records.last['change_sequence']! as int,
  hasMore: false,
);

Map<String, Object?> _record(Map<String, Object?> operation, int sequence) => {
  'record_key': operation['record_key'],
  'record_revision': (operation['expected_revision']! as int) + 1,
  'change_sequence': sequence,
  'tombstone': operation['mutation'] == 'delete',
  'sealed': operation['sealed'],
};

Map<String, Object?> _receipt(
  Map<String, Object?> operation,
  int revision,
  int sequence, {
  String disposition = 'applied',
}) => {
  'operation_id': operation['operation_id'],
  'record_key': operation['record_key'],
  'disposition': disposition,
  'record_revision': revision,
  'change_sequence': sequence,
  'replayed': false,
};

/// Only the journal is under test here. A fixture MAC makes the sealed bytes
/// differ by request and lets reopen tests detect mismatched payloads.
final class _TestCipher implements SystemAesGcmPrimitive {
  int encryptions = 0;

  @override
  bool get isSupported => true;

  @override
  Future<SystemAesGcmSealedPayload> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
  }) async {
    final nonce = Uint8List(12)..last = ++encryptions;
    return SystemAesGcmSealedPayload(
      nonce: nonce,
      protectedBytes: Uint8List.fromList([
        ...plaintext,
        ..._mac(key, nonce, plaintext),
      ]),
    );
  }

  @override
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List protectedBytes,
  }) async {
    final payload = Uint8List.sublistView(
      protectedBytes,
      0,
      protectedBytes.length - 16,
    );
    final tag = protectedBytes.sublist(protectedBytes.length - 16);
    if (base64.encode(tag) != base64.encode(_mac(key, nonce, payload))) {
      throw const FormatException('Invalid fixture seal');
    }
    return payload;
  }

  List<int> _mac(Uint8List key, Uint8List nonce, Uint8List plaintext) => Hmac(
    sha256,
    key,
  ).convert([...nonce, ...plaintext]).bytes.take(16).toList();
}
