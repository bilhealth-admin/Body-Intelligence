import 'dart:convert';
import 'dart:typed_data';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/date_keys.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/diary_day_evidence_store.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_journal.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_exercise_history_inbox.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/daily_log/domain/daily_exercise_notes_codec.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _owner = '00000000-0000-4000-8000-000000000001';
const _epoch = '00000000-0000-4000-8000-000000000011';
const _walk = '00000000-0000-4000-8000-000000000021';
const _trusted = '00000000-0000-4000-8000-000000000022';
const _custom = '00000000-0000-4000-8000-000000000023';
const _manual = '  prior manual\r\n{malformed internal line}\r\n\tkept\r\n';
final _day = DateTime(2026, 12, 3);
final _instant = DateTime.utc(2026, 12, 4, 0, 3, 2, 123, 456);

void main() {
  late _InboxHarness fixture;

  setUp(() async {
    fixture = _InboxHarness(
      AppDatabase.forTesting(NativeDatabase.memory(), localOwnerId: _owner),
    );
    await LocalDataAccountBoundary(fixture.db).bindAuthenticatedOwner(_owner);
    await fixture.journal.observeConsent((revision: 1, epoch: _epoch));
  });
  tearDown(() => fixture.db.close());

  test(
    'journal applies three exercise forms and removes exactly one occurrence',
    () async {
      await fixture.seed(_day, _manual);
      final manual = _walkLine();
      final trusted = {
        'kind': 'trusted_workout_routine',
        'id': 'mobility',
        'title': 'Mobility routine',
        'source': 'https://fixture.invalid/mobility',
        'durationMinutes': null,
      };
      final custom = {
        'kind': 'custom_workout_routine',
        'id': 'custom-1',
        'title': 'Custom strength',
        'movementCount': 2,
        'movementIds': ['squat', 'row'],
      };
      final initial = await fixture.record(_walk, manual, sequence: 1);
      await fixture.commit([
        initial,
        await fixture.record(_trusted, trusted, sequence: 2),
        await fixture.record(_custom, custom, sequence: 3),
      ]);
      final original = (await fixture.saved()).exerciseNotes!;
      expect(original, startsWith(_manual));
      final entries = DailyExerciseNotesCodec.decode(original).entries;
      expect(entries.map((row) => row.displayName), [
        'Brisk walk',
        'Mobility routine',
        'Custom strength',
      ]);
      expect(await fixture.days.getForDay(DateTime(2026, 12, 4)), isNull);
      for (final uuid in [_walk, _trusted, _custom]) {
        expect(
          (await fixture.evidence(uuid))?.encode(),
          fixture.receipt.encode(),
        );
        expect(await fixture.outcome(uuid), DiaryEventApplyOutcome.applied);
      }

      // The journal rejects a stale transport page; a newly authenticated
      // revision with equivalent content leaves the original bytes alone.
      await expectLater(fixture.commit([initial]), throwsFormatException);
      await fixture.commit([
        await fixture.record(
          _custom,
          {for (final key in custom.keys.toList().reversed) key: custom[key]},
          sequence: 4,
          expectedRevision: 1,
        ),
      ]);
      expect(await fixture.outcome(_custom), DiaryEventApplyOutcome.applied);
      expect((await fixture.saved()).exerciseNotes, original);

      await fixture.commit([
        fixture.tombstone(_walk, sequence: 5, expectedRevision: 1),
      ]);
      final day = await fixture.saved();
      expect(
        day.exerciseNotes,
        DailyExerciseNotesCodec.removeEntry(original, entries.first),
      );
      expect(day.exerciseNotes, startsWith(_manual));
      expect(day.notes, 'existing diary note');
      expect(day.sleepHours, 7.25);
      expect(day.steps, 2345);
      expect(day.calories, 1800);
      expect(await fixture.evidence(_walk), isNull);
      expect(await fixture.evidence(_trusted), isNotNull);
      expect(await fixture.evidence(_custom), isNotNull);
      expect((await fixture.journal.beginBatch(fixture.codec)).cursor, 5);
    },
  );

  test(
    'changed payload and both mutations on a closed day park for review',
    () async {
      await fixture.seed(_day, _manual);
      await fixture.commit([
        await fixture.record(_walk, _walkLine(), sequence: 1),
      ]);
      final original = (await fixture.saved()).exerciseNotes;
      await fixture.commit([
        await fixture.record(
          _walk,
          _walkLine(minutes: 20),
          sequence: 2,
          expectedRevision: 1,
        ),
      ]);
      expect(await fixture.outcome(_walk), DiaryEventApplyOutcome.review);
      await fixture.days.closeDay(_day);
      await fixture.commit([
        fixture.tombstone(_walk, sequence: 3, expectedRevision: 2),
        await fixture.record(_custom, _walkLine(), sequence: 4),
      ]);
      expect(await fixture.outcome(_walk), DiaryEventApplyOutcome.review);
      expect(await fixture.outcome(_custom), DiaryEventApplyOutcome.review);
      expect((await fixture.saved()).exerciseNotes, original);
      expect(await fixture.evidence(_walk), isNotNull);
      expect(await fixture.evidence(_custom), isNull);
    },
  );

  test(
    'unknown identity or a missing local receipt never deletes raw notes',
    () async {
      await fixture.commit([fixture.tombstone(_custom, sequence: 1)]);
      expect(await fixture.outcome(_custom), DiaryEventApplyOutcome.applied);
      final original =
          '$_manual${jsonEncode(fixture.line(_walk, _walkLine()))}';
      await fixture.seed(_day, original);
      await fixture.commit([
        await fixture.record(_walk, _walkLine(), sequence: 2),
      ]);
      expect(await fixture.outcome(_walk), DiaryEventApplyOutcome.deferred);
      await fixture.commit([
        fixture.tombstone(_walk, sequence: 3, expectedRevision: 1),
      ]);
      expect(await fixture.outcome(_walk), DiaryEventApplyOutcome.deferred);
      expect((await fixture.saved()).exerciseNotes, original);
      expect(await fixture.evidence(_walk), isNull);
    },
  );

  test(
    'a UUID captured on another day is never appended to the assigned day',
    () async {
      final localLine = jsonEncode(fixture.line(_walk, _walkLine()));
      final otherDay = DateTime(2026, 12, 2);
      await fixture.seed(otherDay, localLine);
      await fixture.commit([
        await fixture.record(_walk, _walkLine(), sequence: 1),
      ]);
      expect(await fixture.outcome(_walk), DiaryEventApplyOutcome.review);
      expect(await fixture.days.getForDay(_day), isNull);
      expect(
        (await fixture.days.getForDay(otherDay))!.exerciseNotes,
        localLine,
      );
      expect(await fixture.evidence(_walk), isNull);
    },
  );

  test(
    'a journal callback failure rolls back occurrence, receipt and cursor',
    () async {
      await fixture.seed(_day, _manual);
      final wire = await fixture.record(_walk, _walkLine(), sequence: 1);
      await expectLater(
        fixture.commit(
          [wire],
          apply: (change) async {
            expect(
              await fixture.inbox.applyInCurrentTransaction(change),
              DiaryEventApplyOutcome.applied,
            );
            throw StateError('synthetic downstream journal checkpoint');
          },
        ),
        throwsStateError,
      );
      expect((await fixture.saved()).exerciseNotes, _manual);
      expect(await fixture.evidence(_walk), isNull);
      expect((await fixture.journal.beginBatch(fixture.codec)).cursor, 0);

      await fixture.commit([wire]);
      expect(await fixture.outcome(_walk), DiaryEventApplyOutcome.applied);
      expect(await fixture.evidence(_walk), isNotNull);
    },
  );
}

Map<String, Object?> _walkLine({int minutes = 15}) => {
  'id': 'walk',
  'name': 'Brisk walk',
  'minutes': minutes,
  'estimatedCaloriesKcal': 90,
  'calorieEstimate': 'met',
  'affectsCalorieBudget': false,
  'met': 4.5,
};

final class _InboxHarness {
  _InboxHarness(this.db)
    : days = DailyLogRepository(db),
      inbox = DiaryExerciseHistoryInbox(db),
      journal = DiaryEventSyncJournal(
        database: db,
        ownerId: _owner,
        scope: DiaryEventSyncScope.exerciseHistory,
        isCurrent: () => true,
      ),
      codec = DiaryEventSyncCodec(
        ownerId: _owner,
        scope: DiaryEventSyncScope.exerciseHistory,
        epoch: _epoch,
        scopeKey: Uint8List(32),
        primitive: _TestPrimitive(),
      );

  final AppDatabase db;
  final DailyLogRepository days;
  final DiaryExerciseHistoryInbox inbox;
  final DiaryEventSyncJournal journal;
  final DiaryEventSyncCodec codec;
  final receipt = DiaryDayEvidence.capture(
    const DiaryDayPolicy.calendar().resolve(
      occurredAt: _instant,
      selectedDate: _day,
    ),
    observedZoneId: 'Asia/Amman',
    observedOffset: const Duration(hours: 3),
  );

  Future<void> seed(DateTime date, String notes) async {
    await db
        .into(db.dailyLogs)
        .insert(
          DailyLogsCompanion.insert(
            date: date,
            dayKey: dayKeyFor(date),
            notes: const Value('existing diary note'),
            exerciseNotes: Value(notes),
            sleepHours: const Value(7.25),
            steps: const Value(2345),
            calories: const Value(1800),
          ),
        );
  }

  Future<DailyLog> saved() async => (await days.getForDay(_day))!;

  Future<DiaryDayEvidence?> evidence(String uuid) =>
      DiaryDayEvidenceStore(db).read(DiaryDayEvidenceKind.exercise, uuid);

  Future<DiaryEventApplyOutcome?> outcome(String uuid) async =>
      (await journal.lookup(codec, uuid))?.outcome;

  Map<String, Object?> line(String uuid, Map<String, Object?> payload) => {
    ...payload,
    'recordedAt': _instant.toIso8601String(),
    'eventUuid': uuid,
  };

  Future<Map<String, Object?>> record(
    String uuid,
    Map<String, Object?> payload, {
    required int sequence,
    int expectedRevision = 0,
  }) async => _wire(
    await codec.put(
      eventUuid: uuid,
      operationId: const Uuid().v4(),
      expectedRevision: expectedRevision,
      evidence: receipt,
      exerciseLine: line(uuid, payload),
    ),
    sequence,
  );

  Map<String, Object?> tombstone(
    String uuid, {
    required int sequence,
    int expectedRevision = 0,
  }) => _wire(
    codec.delete(
      eventUuid: uuid,
      operationId: const Uuid().v4(),
      expectedRevision: expectedRevision,
    ),
    sequence,
  );

  Future<void> commit(
    List<Map<String, Object?>> records, {
    ApplyDiaryEvent? apply,
  }) async {
    final batch = await journal.beginBatch(codec);
    await journal.commitPage(
      codec: codec,
      batch: batch,
      page: (
        receipts: const [],
        records: records,
        nextCursor: records.last['change_sequence']! as int,
        hasMore: false,
      ),
      apply: apply ?? inbox.applyInCurrentTransaction,
    );
  }

  static Map<String, Object?> _wire(
    Map<String, Object?> operation,
    int sequence,
  ) => {
    'record_key': operation['record_key'],
    'record_revision': (operation['expected_revision']! as int) + 1,
    'change_sequence': sequence,
    'tombstone': operation['mutation'] == 'delete',
    'sealed': operation['sealed'],
  };
}

// In-memory fixture integrity only. Real builds continue to use system AES-GCM.
final class _TestPrimitive implements SystemAesGcmPrimitive {
  int _nextNonce = 0;

  @override
  bool get isSupported => true;

  @override
  Future<SystemAesGcmSealedPayload> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
  }) async {
    final nonce = Uint8List(12)..last = ++_nextNonce;
    return SystemAesGcmSealedPayload(
      nonce: nonce,
      protectedBytes: Uint8List.fromList([
        ...plaintext,
        ..._tag(key, nonce, plaintext),
      ]),
    );
  }

  @override
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List protectedBytes,
  }) async {
    final boundary = protectedBytes.length - 16;
    final payload = Uint8List.sublistView(protectedBytes, 0, boundary);
    if (base64.encode(protectedBytes.sublist(boundary)) !=
        base64.encode(_tag(key, nonce, payload))) {
      throw const FormatException('Invalid fixture seal');
    }
    return payload;
  }

  List<int> _tag(Uint8List key, Uint8List nonce, Uint8List payload) =>
      Hmac(sha256, key).convert([...nonce, ...payload]).bytes.take(16).toList();
}
