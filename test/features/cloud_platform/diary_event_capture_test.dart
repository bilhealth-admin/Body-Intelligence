import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/diary_day_evidence_store.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_capture.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_journal.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '00000000-0000-4000-8000-000000000001';
const _foreign = '00000000-0000-4000-8000-000000000002';
const _epoch = '00000000-0000-4000-8000-000000000011';
const _nextEpoch = '00000000-0000-4000-8000-000000000012';
const _water = DiaryEventSyncScope.waterEvidence;
const _exercise = DiaryEventSyncScope.exerciseHistory;
const _workout = '00000000-0000-4000-8000-000000000021';
const _imported = '00000000-0000-4000-8000-000000000022';

void main() {
  final day = DateTime(2026, 12, 3);
  final at = DateTime.utc(2026, 12, 4, 3, 2, 1, 123, 456);
  final evidence = DiaryDayEvidence.capture(
    const DiaryDayPolicy.calendar().resolve(occurredAt: at, selectedDate: day),
    observedZoneId: 'Asia/Amman',
    observedOffset: const Duration(hours: 3),
  );
  late AppDatabase db;
  late File file;
  late DiaryEventCapture capture;
  void Function()? retire;

  Future<void> open() async {
    db = AppDatabase.forTesting(NativeDatabase(file), localOwnerId: _owner);
    await LocalDataAccountBoundary(db).bindAuthenticatedOwner(_owner);
    capture = DiaryEventCapture(db);
  }

  DiaryEventSyncJournal journal(DiaryEventSyncScope scope) =>
      DiaryEventSyncJournal(
        database: db,
        ownerId: _owner,
        scope: scope,
        isCurrent: () => true,
      );

  Future<List<DiaryEventCaptureIntent>> pending(
    DiaryEventSyncScope scope, {
    String owner = _owner,
    String epoch = _epoch,
    String? afterEventUuid,
  }) => capture.pending(
    ownerId: owner,
    scope: scope,
    epoch: epoch,
    afterEventUuid: afterEventUuid,
  );

  Future<int> addWater() => WaterRepository(db).addRecorded(
    occurredAt: at,
    amountMl: 250,
    diaryDate: day,
    evidence: evidence,
  );

  Future<void> addWorkout(String uuid, {bool local = true}) =>
      DailyLogRepository(db).appendRecordedExerciseNotes(
        date: day,
        encodedEntries: [
          jsonEncode({
            'id': 'brisk_walk',
            'name': 'Brisk walk',
            'minutes': 15,
            'recordedAt': at.toIso8601String(),
          }),
        ],
        evidence: evidence,
        singleEventUuid: uuid,
        isCurrent: () => true,
        captureForSync: local,
      );

  setUp(() async {
    final directory = await Directory(
      '.dart_tool',
    ).createTemp('bil-d00-capture-');
    file = File('${directory.path}/owner.sqlite');
    retire = null;
    addTearDown(() async {
      retire?.call();
      await db.close();
      await for (final child in directory.list(followLinks: false)) {
        await child.delete();
      }
      await directory.delete();
    });
    await open();
  });

  test('automatic sync only watches exact owner/scope/epoch capture keys', () {
    final prefix = DiaryEventCapture.scopeStoragePrefix(_owner, _water);
    expect(
      DiaryEventCapture.isCapturePreferenceKey(
        '${prefix}epoch.$_epoch.capture.$_workout',
      ),
      isTrue,
    );
    expect(
      DiaryEventCapture.isCapturePreferenceKey('${prefix}consent'),
      isFalse,
    );
    expect(
      DiaryEventCapture.isCapturePreferenceKey(
        '${prefix}epoch.$_epoch.admitted.$_workout',
      ),
      isFalse,
    );
    expect(
      DiaryEventCapture.isCapturePreferenceKey(
        '${prefix}epoch.fake.capture.$_workout',
      ),
      isFalse,
    );
  });

  test(
    'water persists a stable delete before first upload, with no earlier backfill',
    () async {
      retire = capture.registerVisit(() => true);
      final historical = await addWater();
      await journal(_water).observeConsent((revision: 1, epoch: _epoch));
      expect(await pending(_water), isEmpty);
      final current = await addWater();
      final put = (await pending(_water)).single;
      expect(put.evidence?.encode(), evidence.encode());
      expect(put.exerciseLine, isNull);
      expect(await pending(_water, afterEventUuid: put.eventUuid), isEmpty);
      expect(await pending(_water, owner: _foreign), isEmpty);
      expect(await pending(_exercise), isEmpty);

      retire!();
      await db.close();
      await open();
      retire = capture.registerVisit(() => true);
      expect((await pending(_water)).single.operationId, put.operationId);
      final reopened = WaterRepository(db);
      await reopened.delete(current);
      final deletion = (await pending(_water)).single;
      expect(deletion.eventUuid, put.eventUuid);
      expect(deletion.isDelete, isTrue);
      expect(deletion.operationId, isNot(put.operationId));
      expect(
        await db.transaction(() => capture.consumeInCurrentTransaction(put)),
        isFalse,
      );
      expect(
        await DiaryDayEvidenceStore(
          db,
        ).read(DiaryDayEvidenceKind.water, put.eventUuid),
        isNull,
      );
      expect(await reopened.totalForDay(day), 250);
      expect(
        await db.transaction(
          () => capture.consumeInCurrentTransaction(deletion),
        ),
        isTrue,
      );
      expect(
        await db.transaction(
          () => capture.consumeInCurrentTransaction(deletion),
        ),
        isFalse,
      );
      expect(await pending(_water), isEmpty);
      expect(historical, isNot(current));
    },
  );

  test(
    'exercise capture rolls back with the record and remote writes do not echo',
    () async {
      retire = capture.registerVisit(() => true);
      await journal(_exercise).observeConsent((revision: 1, epoch: _epoch));
      await expectLater(
        db.transaction(() async {
          await addWorkout(_workout);
          throw StateError('fixture rolls back exercise and intent');
        }),
        throwsStateError,
      );
      expect(await DailyLogRepository(db).getForDay(day), isNull);
      expect(await pending(_exercise), isEmpty);

      await addWorkout(_imported, local: false);
      await addWorkout(_workout);
      final put = (await pending(_exercise)).single;
      expect(put.eventUuid, _workout);
      expect(put.exerciseLine!['minutes'], 15);
      expect(put.evidence!.eventInstant, at);
      final repository = DailyLogRepository(db);
      final before = (await repository.getForDay(day))!;
      final imported = const LineSplitter()
          .convert(before.exerciseNotes!)
          .first;
      await repository.saveNotesAtomically(
        date: day,
        expectedNotes: before.notes,
        expectedExerciseNotes: before.exerciseNotes,
        notes: 'Unrelated note',
        exerciseNotes: imported,
      );
      expect((await pending(_exercise)).single.isDelete, isTrue);
      expect((await repository.getForDay(day))?.notes, 'Unrelated note');
      expect(
        await DiaryDayEvidenceStore(
          db,
        ).read(DiaryDayEvidenceKind.exercise, _imported),
        isNotNull,
      );
      expect(await pending(_water), isEmpty);
    },
  );

  test(
    'visit retirement blocks stale capture and grant/reset fences pending intents',
    () async {
      await journal(_water).observeConsent((revision: 1, epoch: _epoch));
      await addWater(); // The grant alone cannot create a visit.
      final oldRetire = capture.registerVisit(() => true);
      expect(await pending(_water), isEmpty);
      retire = capture.registerVisit(() => true);
      oldRetire(); // A stale callback cannot unregister the replacement.
      await addWater();
      final captured = (await pending(_water)).single;
      retire!();
      await addWater();
      retire = capture.registerVisit(() => true);
      expect((await pending(_water)).single.operationId, captured.operationId);

      await journal(_water).forgetLocalSyncState();
      await addWater();
      expect(await pending(_water), isEmpty);
      await journal(_water).observeConsent((revision: 1, epoch: _epoch));
      await addWater();
      expect(
        (await pending(_water)).single.operationId,
        isNot(captured.operationId),
      );
      expect(
        await db.transaction(
          () => capture.consumeInCurrentTransaction(captured),
        ),
        isFalse,
      );
      await journal(_water).observeConsent((revision: 2, epoch: null));
      await journal(_water).observeConsent((revision: 3, epoch: _nextEpoch));
      expect(await pending(_water, epoch: _nextEpoch), isEmpty);
      await addWater();
      expect(
        (await pending(_water, epoch: _nextEpoch)).single.epoch,
        _nextEpoch,
      );
      expect(await pending(_water), isEmpty);
    },
  );
}
