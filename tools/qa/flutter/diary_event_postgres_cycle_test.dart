import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/diary_day_evidence_store.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/domain/cloud_identity_models.dart';
import 'package:body_intelligence_log/features/cloud_platform/domain/cloud_platform_policy.dart';
import 'package:body_intelligence_log/features/cloud_platform/domain/cloud_sync_models.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/app_database_cloud_inbox_applier.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/app_database_cloud_outbox_producer.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_manual_sync_service.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_platform_composition_root.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_platform_ports.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_session_sync_coordinator.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_capture.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_engine.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_journal.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_remote.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_runtime.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_exercise_history_inbox.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_water_evidence_inbox.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/daily_log/domain/daily_exercise_notes_codec.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../test/features/community/support/community_rewards_rpc_fixture.dart';

const _owner = '51000000-0000-4000-8000-000000000001';
const _otherFixtureOwner = '51000000-0000-4000-8000-000000000002';
const _deviceA = '51000000-0000-4000-8000-000000000011';
const _deviceB = '51000000-0000-4000-8000-000000000012';
final _day = DateTime(2026, 12, 3, 12);
final _instant = DateTime.utc(2026, 12, 4, 0, 3, 2, 123, 456);
const _manual = 'Local manual exercise text\r\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'same owner restores deferred hydration evidence and sticky exercise delete',
    () async {
      final configPath = Platform.environment['BIL_LOCAL_RESTORE_CONFIG'];
      if (configPath == null) throw StateError('Use the opt-in cycle runner');
      final config = File(configPath);
      final url = _trustedFixtureUrl(config);
      await HttpOverrides.runWithHttpOverrides(
        () => _cycle(config.parent, url),
        _FixtureNetwork(),
      );
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

Uri _trustedFixtureUrl(File config) {
  final data = jsonDecode(config.readAsStringSync()) as Map;
  final url = Uri.parse(data['url']! as String);
  if (url.scheme != 'http' ||
      url.host != '127.0.0.1' ||
      !url.hasPort ||
      url.port < 1024 ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment ||
      url.path.isNotEmpty ||
      data['diary_events'] != true ||
      data['nutrition_sidecars'] != false ||
      data['owner_a'] != _owner ||
      data['owner_b'] != _otherFixtureOwner ||
      data['postgres_host'] != '127.0.0.1' ||
      !RegExp(
        r'^bil_qa_restore_[0-9]+$',
      ).hasMatch(data['database'] as String)) {
    throw StateError('Diary events accept only the managed loopback fixture');
  }
  return url;
}

Future<void> _cycle(Directory directory, Uri url) async {
  final aes = _FixtureGcm();
  final clientA = _fixtureClient(url);
  final clientB = _fixtureClient(url);
  final aFile = File('${directory.path}/diary-device-a.sqlite');
  final bFile = File('${directory.path}/diary-device-b.sqlite');
  final aDb = _open(aFile);
  AppDatabase? bDb = _open(bFile);
  try {
    await _signIn(clientA);
    await _signIn(clientB);
    await LocalDataAccountBoundary(aDb).bindAuthenticatedOwner(_owner);
    await LocalDataAccountBoundary(bDb).bindAuthenticatedOwner(_owner);
    final receipt = DiaryDayEvidence.capture(
      const DiaryDayPolicy.calendar().resolve(
        occurredAt: _instant,
        selectedDate: _day,
      ),
      observedZoneId: 'Asia/Amman',
      observedOffset: const Duration(hours: 3),
    );
    final aWater = _DeviceEvents(aDb, clientA, _deviceA, aes, water: true);
    var bWater = _DeviceEvents(bDb, clientB, _deviceB, aes, water: true);
    final waterCodec = await aWater.grantAndPrepare();
    final waterId = await WaterRepository(aDb).addRecorded(
      occurredAt: _instant,
      amountMl: 325,
      diaryDate: _day,
      evidence: receipt,
    );
    final water = await (aDb.select(
      aDb.waterEntries,
    )..where((row) => row.id.equals(waterId))).getSingle();
    await aWater.journal.queue(
      codec: waterCodec,
      eventUuid: water.uuid,
      operation: await waterCodec.put(
        eventUuid: water.uuid,
        operationId: const Uuid().v4(),
        expectedRevision: 0,
        evidence: receipt,
      ),
    );
    expect((await aWater.engine.run()).uploaded, 1);
    expect((await bWater.engine.run()).downloaded, 1);

    final waterRecordKey = waterCodec.recordKeyFor(water.uuid);
    final bWaterCodec = await bWater.remote.resolveCodec(waterCodec.epoch);
    expect(bWaterCodec.recordKeyFor(water.uuid), waterRecordKey);
    expect(await bWater.journal.deferredRecordKeys(bWaterCodec), [
      waterRecordKey,
    ]);
    expect(await bDb.select(bDb.waterEntries).get(), isEmpty);

    // Existing encrypted account progress sync delivers the hydration parent.
    final legacyMaterial = await clientA.rpc<String>(
      'bil_get_existing_cloud_key',
    );
    final legacyKey = base64.decode(legacyMaterial);
    try {
      await _legacyWater(aDb, clientA, directory, _deviceA, aes, legacyKey);
      final applied = await _legacyWater(
        bDb,
        clientB,
        directory,
        _deviceB,
        aes,
        legacyKey,
      );
      expect(applied.applied, 1);
    } finally {
      legacyKey.fillRange(0, legacyKey.length, 0);
    }
    final received = (await bDb.select(bDb.waterEntries).get()).single;
    expect(received.uuid, water.uuid);
    expect(received.amountMl, 325);
    expect(received.dayKey, receipt.dayKey);
    expect(
      await DiaryDayEvidenceStore(
        bDb,
      ).read(DiaryDayEvidenceKind.water, water.uuid),
      isNull,
    );

    await bDb.close();
    bDb = null;
    bDb = _open(bFile);
    bWater = _DeviceEvents(bDb, clientB, _deviceB, aes, water: true);
    final reopenedCodec = await bWater.remote.resolveCodec(waterCodec.epoch);
    expect(await bWater.journal.deferredRecordKeys(reopenedCodec), [
      waterRecordKey,
    ]);
    expect(
      await bWater.journal.retryDeferred(
        codec: reopenedCodec,
        recordKey: waterRecordKey,
        apply: bWater.apply,
      ),
      DiaryEventApplyOutcome.applied,
    );
    expect(await bWater.journal.deferredRecordKeys(reopenedCodec), isEmpty);
    final restored = await DiaryDayEvidenceStore(
      bDb,
    ).read(DiaryDayEvidenceKind.water, water.uuid);
    expect(restored?.encode(), receipt.encode());
    expect(await WaterRepository(bDb).totalForDay(_day), 325);
    expect(await WaterRepository(bDb).totalForDay(DateTime(2026, 12, 4)), 0);

    final aExercise = _DeviceEvents(aDb, clientA, _deviceA, aes);
    final bExercise = _DeviceEvents(bDb, clientB, _deviceB, aes);
    final exerciseCodec = await aExercise.grantAndPrepare();
    final exerciseUuid = const Uuid().v4();
    expect(exerciseCodec.recordKeyFor(water.uuid), isNot(waterRecordKey));
    final line = <String, Object?>{
      'id': 'brisk-walk',
      'name': 'Synthetic brisk walk',
      'minutes': 15,
      'recordedAt': _instant.toIso8601String(),
    };
    await DailyLogRepository(bDb).save(date: _day, exerciseNotes: _manual);
    await DailyLogRepository(aDb).appendRecordedExerciseNotes(
      date: _day,
      encodedEntries: [jsonEncode(line)],
      evidence: receipt,
      isCurrent: () => clientA.auth.currentUser?.id == _owner,
      singleEventUuid: exerciseUuid,
    );
    final put = await exerciseCodec.put(
      eventUuid: exerciseUuid,
      operationId: const Uuid().v4(),
      expectedRevision: 0,
      evidence: receipt,
      exerciseLine: {...line, 'eventUuid': exerciseUuid},
    );
    await aExercise.journal.queue(
      codec: exerciseCodec,
      eventUuid: exerciseUuid,
      operation: put,
    );
    expect((await aExercise.engine.run()).uploaded, 1);
    expect((await bExercise.engine.run()).downloaded, 1);
    expect((await bExercise.engine.run()).downloaded, 0);
    final bDays = DailyLogRepository(bDb);
    final bLog = (await bDays.getForDay(_day))!;
    expect(bLog.exerciseNotes, startsWith(_manual));
    final entry = DailyExerciseNotesCodec.decode(
      bLog.exerciseNotes,
    ).entries.single;
    expect(entry.displayName, 'Synthetic brisk walk');
    expect(entry.recordedAt, _instant);
    final evidence = DiaryDayEvidenceStore(bDb);
    expect(
      (await evidence.read(
        DiaryDayEvidenceKind.exercise,
        exerciseUuid,
      ))?.encode(),
      receipt.encode(),
    );

    final delete = exerciseCodec.delete(
      eventUuid: exerciseUuid,
      operationId: const Uuid().v4(),
      expectedRevision: 1,
    );
    final aDays = DailyLogRepository(aDb);
    final aLog = (await aDays.getForDay(_day))!;
    final aEntry = DailyExerciseNotesCodec.decode(
      aLog.exerciseNotes,
    ).entries.single;
    await aExercise.journal.queue(
      codec: exerciseCodec,
      eventUuid: exerciseUuid,
      operation: delete,
      commitLocal: () => aDays.saveNotesAtomically(
        date: _day,
        expectedRecordUuid: aLog.uuid,
        expectedNotes: aLog.notes,
        expectedExerciseNotes: aLog.exerciseNotes,
        notes: aLog.notes,
        exerciseNotes: DailyExerciseNotesCodec.removeEntry(
          aLog.exerciseNotes!,
          aEntry,
        ),
      ),
    );
    expect((await aExercise.engine.run()).uploaded, 1);
    expect((await bExercise.engine.run()).downloaded, 1);
    expect((await bDays.getForDay(_day))!.exerciseNotes, _manual);
    expect(
      await evidence.read(DiaryDayEvidenceKind.exercise, exerciseUuid),
      isNull,
    );

    final receiverExerciseCodec = await bExercise.remote.resolveCodec(
      exerciseCodec.epoch,
    );
    expect(
      await bExercise.journal.mayImport(receiverExerciseCodec, exerciseUuid),
      isFalse,
    );
    final current = (await bExercise.journal.lookup(
      receiverExerciseCodec,
      exerciseUuid,
    ))!;
    expect(current.tombstone, isTrue);
    final retry = await exerciseCodec.put(
      eventUuid: exerciseUuid,
      operationId: const Uuid().v4(),
      expectedRevision: current.revision,
      evidence: receipt,
      exerciseLine: {...line, 'eventUuid': exerciseUuid},
    );
    final refused = await bExercise.remote.exchange(
      epoch: exerciseCodec.epoch,
      deviceId: _deviceB,
      cursor: (await bExercise.journal.beginBatch(
        receiverExerciseCodec,
      )).cursor,
      sealedOperations: [retry],
    );
    expect(refused.receipts.single['disposition'], 'tombstoned');
    expect(refused.records, isEmpty);
    expect((await bDays.getForDay(_day))!.exerciseNotes, _manual);
    expect(await WaterRepository(bDb).totalForDay(_day), 325);

    await bDb.close();
    bDb = null;
    await _publicRuntimeExercise(
      directory: directory,
      aDb: aDb,
      clientA: clientA,
      clientB: clientB,
      aes: aes,
      receipt: receipt,
      exerciseRemote: aExercise.remote,
      waterEpoch: waterCodec.epoch,
    );

    await File('${directory.path}/diary-event-cycle-proof.json').writeAsString(
      jsonEncode({
        'managed_loopback': true,
        'distinct_file_backed_device_databases_same_owner': true,
        'verified_receipt_deferred_until_original_hydration_parent': true,
        'original_encrypted_hydration_transport_and_inbox': true,
        'same_deferred_record_restored_after_sqlite_reopen': true,
        'water_total_ml_on_assigned_day': 325,
        'exercise_saved_once_then_exact_deletion': true,
        'server_tombstone_rejects_recreation': true,
        'unrelated_exercise_text_preserved': true,
        'app_runtime_consent_fences_capture_independently_of_water': true,
        'app_repository_capture_drained_without_manual_queue': true,
        'app_runtime_restored_exercise_on_fresh_device': true,
        'app_repository_delete_synced_to_fresh_device': true,
        'app_water_runtime_capture_drained_without_manual_queue': true,
        'app_water_runtime_receipt_paired_with_legacy_hydration': true,
        'app_water_repository_delete_clears_receiver_receipt_and_total': true,
        'app_water_earlier_logical_day_preserved': true,
        'native_aes_gcm_through_stdin': true,
        'scope':
            'Dart SDK, local PostgreSQL functions and two SQLite clients; synthetic auth and Vault fixtures',
      }),
    );
  } finally {
    await bDb?.close();
    await aDb.close();
    await clientB.dispose();
    await clientA.dispose();
  }
}

/// Runs the application entry points after the independent wire contract.
Future<void> _publicRuntimeExercise({
  required Directory directory,
  required AppDatabase aDb,
  required SupabaseClient clientA,
  required SupabaseClient clientB,
  required _FixtureGcm aes,
  required DiaryDayEvidence receipt,
  required DiaryEventSyncRemote exerciseRemote,
  required String waterEpoch,
}) async {
  const scope = DiaryEventSyncScope.exerciseHistory;
  const waterScope = DiaryEventSyncScope.waterEvidence;
  final bDb = _open(File('${directory.path}/runtime-fresh-device-b.sqlite'));
  const freshDeviceB = '51000000-0000-4000-8000-000000000013';

  bool activeA() => clientA.auth.currentUser?.id == _owner;
  bool activeB() => clientB.auth.currentUser?.id == _owner;
  final captureA = DiaryEventCapture(aDb);
  final captureB = DiaryEventCapture(bDb);
  final unregisterA = captureA.registerVisit(activeA);
  final unregisterB = captureB.registerVisit(activeB);

  final runtimeA = SupabaseDiaryEventSyncRuntime(
    client: clientA,
    database: aDb,
    ownerId: _owner,
    crypto: aes,
    resolveDeviceId: () async => _deviceA,
    ownerIsCurrent: activeA,
  );
  final runtimeB = SupabaseDiaryEventSyncRuntime(
    client: clientB,
    database: bDb,
    ownerId: _owner,
    crypto: aes,
    resolveDeviceId: () async => freshDeviceB,
    ownerIsCurrent: activeB,
  );

  Future<List<DiaryEventCaptureIntent>> pending(
    DiaryEventCapture capture,
    String epoch,
  ) => capture.pending(ownerId: _owner, scope: scope, epoch: epoch);

  Future<void> addExercise(
    DailyLogRepository days, {
    required String name,
    required String uuid,
  }) => days.appendRecordedExerciseNotes(
    date: _day,
    encodedEntries: [
      jsonEncode({
        'id': 'runtime-brisk-walk',
        'name': name,
        'minutes': 15,
        'recordedAt': receipt.eventInstant.toIso8601String(),
      }),
    ],
    evidence: receipt,
    isCurrent: activeA,
    singleEventUuid: uuid,
  );

  try {
    await LocalDataAccountBoundary(bDb).bindAuthenticatedOwner(_owner);
    final aDays = DailyLogRepository(aDb);
    final bDays = DailyLogRepository(bDb);
    await bDays.save(date: _day, exerciseNotes: _manual);

    final water = await runtimeA.readStatus(waterScope);
    expect(water?.granted, isTrue);
    final previous = (await runtimeA.readStatus(scope))!;
    expect(previous.granted, isTrue);
    final retired = await runtimeA.setConsent(
      scope,
      granted: false,
      expectedRevision: previous.revision,
    );
    final disabledB = (await runtimeB.readStatus(scope))!;
    expect(disabledB.granted, isFalse);
    expect(disabledB.canGrant, isTrue);
    expect(disabledB.revision, retired.revision);

    final localOnlyUuid = const Uuid().v4();
    await addExercise(aDays, name: 'Local before consent', uuid: localOnlyUuid);
    final disabledSync = (await runtimeA.syncScope(scope))!;
    expect(disabledSync.consented, isFalse);
    expect(disabledSync.uploaded, 0);

    final optedIn = await runtimeA.setConsent(
      scope,
      granted: true,
      expectedRevision: retired.revision,
    );
    expect(optedIn.granted, isTrue);
    expect(await runtimeA.readStatus(waterScope), water);
    expect(await runtimeB.readStatus(scope), optedIn);
    final epoch = (await exerciseRemote.readConsent()).epoch!;
    expect(await pending(captureA, epoch), isEmpty);

    final uuid = const Uuid().v4();
    await addExercise(aDays, name: 'Runtime synced walk', uuid: uuid);
    final captured = (await pending(captureA, epoch)).single;
    expect(captured.eventUuid, uuid);
    expect(captured.isDelete, isFalse);
    expect(captured.evidence?.encode(), receipt.encode());
    expect(await pending(captureB, epoch), isEmpty);

    final uploaded = (await runtimeA.syncScope(scope))!;
    expect(uploaded.caughtUp, isTrue);
    expect(uploaded.uploaded, 1);
    expect(await pending(captureA, epoch), isEmpty);
    final downloaded = (await runtimeB.syncScope(scope))!;
    expect(downloaded.caughtUp, isTrue);
    expect(downloaded.downloaded, 1);
    final restored = (await bDays.getForDay(_day))!;
    expect(restored.exerciseNotes, startsWith(_manual));
    final bEntry = DailyExerciseNotesCodec.decode(
      restored.exerciseNotes,
    ).entries.single;
    expect(bEntry.displayName, 'Runtime synced walk');
    expect((jsonDecode(bEntry.encodedLine) as Map)['eventUuid'], uuid);
    final bEvidence = DiaryDayEvidenceStore(bDb);
    expect(
      (await bEvidence.read(DiaryDayEvidenceKind.exercise, uuid))?.encode(),
      receipt.encode(),
    );
    expect(await pending(captureB, epoch), isEmpty);

    final saved = (await aDays.getForDay(_day))!;
    final aEntry = DailyExerciseNotesCodec.decode(saved.exerciseNotes).entries
        .singleWhere((entry) => entry.displayName == 'Runtime synced walk');
    await aDays.saveNotesAtomically(
      date: _day,
      expectedRecordUuid: saved.uuid,
      expectedNotes: saved.notes,
      expectedExerciseNotes: saved.exerciseNotes,
      notes: saved.notes,
      exerciseNotes: DailyExerciseNotesCodec.removeEntry(
        saved.exerciseNotes!,
        aEntry,
      ),
    );
    final deletion = (await pending(captureA, epoch)).single;
    expect(deletion.eventUuid, uuid);
    expect(deletion.isDelete, isTrue);
    final deleted = (await runtimeA.syncScope(scope))!;
    expect(deleted.caughtUp, isTrue);
    expect(deleted.uploaded, 1);
    expect(await pending(captureA, epoch), isEmpty);

    final removal = (await runtimeB.syncScope(scope))!;
    expect(removal.caughtUp, isTrue);
    expect(removal.downloaded, 1);
    expect((await bDays.getForDay(_day))!.exerciseNotes, _manual);
    expect(await bEvidence.read(DiaryDayEvidenceKind.exercise, uuid), isNull);
    expect(await pending(captureB, epoch), isEmpty);
    expect(
      DailyExerciseNotesCodec.decode(
        (await aDays.getForDay(_day))!.exerciseNotes,
      ).entries.single.displayName,
      'Local before consent',
    );

    final legacyKey = base64.decode(
      await clientA.rpc<String>('bil_get_existing_cloud_key'),
    );
    try {
      await _publicRuntimeWater(
        aDb: aDb,
        bDb: bDb,
        runtimeA: runtimeA,
        runtimeB: runtimeB,
        waterEpoch: waterEpoch,
        syncLegacy: () async {
          await _legacyWater(aDb, clientA, directory, _deviceA, aes, legacyKey);
          await _legacyWater(
            bDb,
            clientB,
            directory,
            freshDeviceB,
            aes,
            legacyKey,
          );
        },
      );
    } finally {
      legacyKey.fillRange(0, legacyKey.length, 0);
    }
  } finally {
    unregisterB();
    unregisterA();
    await bDb.close();
  }
}

/// The real scoped runtime restores only timing; the original legacy path
/// delivers the parent hydration amount and its normal deletion.
Future<void> _publicRuntimeWater({
  required AppDatabase aDb,
  required AppDatabase bDb,
  required DiaryEventSyncRuntime runtimeA,
  required DiaryEventSyncRuntime runtimeB,
  required String waterEpoch,
  required Future<void> Function() syncLegacy,
}) async {
  const scope = DiaryEventSyncScope.waterEvidence;
  const waterKind = DiaryDayEvidenceKind.water;
  const amount = 480;
  final day = DateTime(2026, 11, 30, 12);
  final instant = DateTime.utc(2026, 12, 1, 0, 17, 23, 123, 456);
  final receipt = DiaryDayEvidence.capture(
    const DiaryDayPolicy.calendar().resolve(
      occurredAt: instant,
      selectedDate: day,
    ),
    observedZoneId: 'Asia/Amman',
    observedOffset: const Duration(hours: 3),
  );
  final source = WaterRepository(aDb);
  final receiver = WaterRepository(bDb);
  final receiverEvidence = DiaryDayEvidenceStore(bDb);
  Future<List<DiaryEventCaptureIntent>> pending(AppDatabase database) =>
      DiaryEventCapture(
        database,
      ).pending(ownerId: _owner, scope: scope, epoch: waterEpoch);

  expect((await runtimeA.readStatus(scope))?.granted, isTrue);
  expect((await runtimeB.readStatus(scope))?.granted, isTrue);
  final id = await source.addRecorded(
    occurredAt: instant,
    amountMl: amount,
    diaryDate: day,
    evidence: receipt,
  );
  final row = await (aDb.select(
    aDb.waterEntries,
  )..where((entry) => entry.id.equals(id))).getSingle();
  final captured = (await pending(aDb)).single;
  expect(captured.eventUuid, row.uuid);
  expect(captured.evidence?.encode(), receipt.encode());
  expect(captured.exerciseLine, isNull);
  expect(await source.totalForDay(day), amount);

  final uploaded = (await runtimeA.syncScope(scope))!;
  expect(uploaded.caughtUp, isTrue);
  expect(uploaded.uploaded, 1);
  expect(await pending(aDb), isEmpty);

  final parentMissing = (await runtimeB.syncScope(scope))!;
  expect(parentMissing.downloaded, greaterThanOrEqualTo(1));
  expect(parentMissing.caughtUp, isFalse);
  expect(await receiver.totalForDay(day), 0);
  expect(await receiverEvidence.read(waterKind, row.uuid), isNull);

  await syncLegacy();
  final parent = await (bDb.select(
    bDb.waterEntries,
  )..where((entry) => entry.uuid.equals(row.uuid))).getSingle();
  expect(parent.dayKey, receipt.dayKey);
  expect(parent.amountMl, amount);
  expect(await receiverEvidence.read(waterKind, row.uuid), isNull);
  expect((await runtimeB.syncScope(scope))?.caughtUp, isTrue);
  expect(
    (await receiverEvidence.read(waterKind, row.uuid))?.encode(),
    receipt.encode(),
  );
  expect(await receiver.totalForDay(day), amount);
  expect(await receiver.totalForDay(DateTime(2026, 12, 1)), 0);
  expect(await pending(bDb), isEmpty);

  await source.delete(id);
  final deletion = (await pending(aDb)).single;
  expect(deletion.eventUuid, row.uuid);
  expect(deletion.isDelete, isTrue);
  expect(await source.totalForDay(day), 0);

  final tombstone = (await runtimeA.syncScope(scope))!;
  expect(tombstone.caughtUp, isTrue);
  expect(tombstone.uploaded, 1);
  expect(await pending(aDb), isEmpty);
  await syncLegacy();
  final removed = (await runtimeB.syncScope(scope))!;
  expect(removed.caughtUp, isTrue);
  expect(removed.downloaded, 1);
  expect(await receiver.totalForDay(day), 0);
  expect(await receiverEvidence.read(waterKind, row.uuid), isNull);
  expect(await pending(bDb), isEmpty);
  expect(await receiver.totalForDay(_day), 325);
}

AppDatabase _open(File file) =>
    AppDatabase.forTesting(NativeDatabase(file), localOwnerId: _owner);

final class _DeviceEvents {
  _DeviceEvents(
    AppDatabase database,
    SupabaseClient client,
    String deviceId,
    _FixtureGcm aes, {
    bool water = false,
  }) {
    final scope = water
        ? DiaryEventSyncScope.waterEvidence
        : DiaryEventSyncScope.exerciseHistory;
    bool activeOwner() => client.auth.currentUser?.id == _owner;
    apply = water
        ? DiaryWaterEvidenceInbox(database).applyInCurrentTransaction
        : DiaryExerciseHistoryInbox(database).applyInCurrentTransaction;
    remote = DiaryEventSyncRemote(
      client: client,
      ownerId: _owner,
      scope: scope,
      isCurrent: activeOwner,
      primitive: aes,
    );
    journal = DiaryEventSyncJournal(
      database: database,
      ownerId: _owner,
      scope: scope,
      isCurrent: activeOwner,
    );
    engine = DiaryEventSyncEngine(
      remote: remote,
      journal: journal,
      deviceId: deviceId,
      apply: apply,
    );
  }

  late final DiaryEventSyncRemote remote;
  late final DiaryEventSyncJournal journal;
  late final DiaryEventSyncEngine engine;
  late final ApplyDiaryEvent apply;

  Future<DiaryEventSyncCodec> grantAndPrepare() async {
    final state = await remote.readConsent();
    expect(state.epoch, isNull);
    final granted = await remote.setConsent(
      granted: true,
      currentRevision: state.revision,
    );
    await journal.observeConsent(granted);
    return remote.resolveCodec(granted.epoch!);
  }
}

Future<CloudInboxApplyReport> _legacyWater(
  AppDatabase database,
  SupabaseClient client,
  Directory directory,
  String deviceId,
  _FixtureGcm aes,
  Uint8List key,
) async {
  final now = DateTime.now().toUtc();
  final runtime = await CloudPlatformCompositionRoot.createSupabase(
    databasePath: '${directory.path}/legacy-$deviceId.sqlite',
    client: client,
    cipher: AesGcmCloudPayloadCipher(key, primitive: aes),
    connectivity: const _FixtureOnline(),
  );
  try {
    final boundary = LocalDataAccountBoundary(database);
    final coordinator = CloudSessionSyncCoordinator(
      runtime: runtime,
      client: client,
      device: CloudDeviceRegistration(
        deviceId: deviceId,
        ownerId: _owner,
        displayName: 'Synthetic loopback device',
        registeredAt: now,
      ),
      consent: CloudPrivacyConsent(
        ownerId: _owner,
        grantedAt: now,
        policy: CloudSelectiveSyncPolicy(
          enabledKinds: [CloudEntityKind.hydration],
        ),
      ),
    );
    await AppDatabaseCloudOutboxProducer(
      database: database,
      accountBoundary: boundary,
      sink: coordinator,
    ).produce();
    final report = await drainCloudSyncPages(coordinator.synchronize);
    expect(report.failureCode, isNull);
    expect(report.pending, 0);
    return await AppDatabaseCloudInboxApplier(
      database: database,
      accountBoundary: boundary,
    ).apply(
      ownerId: _owner,
      localDeviceId: deviceId,
      records: await coordinator.readConsumedRecords(),
    );
  } finally {
    await runtime.store.close();
  }
}

final class _FixtureOnline implements CloudConnectivity {
  const _FixtureOnline();
  @override
  bool get isOnline => true;
}

SupabaseClient _fixtureClient(Uri url) => SupabaseClient(
  url.toString(),
  'synthetic-public-key',
  authOptions: const AuthClientOptions(autoRefreshToken: false),
  httpClient: CommunityOwnerHttpClient(_OnlyFixtureRpc(url)),
);

Future<void> _signIn(SupabaseClient client) {
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({
            'sub': _owner,
            'exp': 4102444800,
            'role': 'authenticated',
          }),
        ),
      )
      .replaceAll('=', '');
  return client.auth.setInitialSession(
    jsonEncode({
      ...RewardsRpcFixture.session(_owner),
      'access_token': 'e30.$payload.synthetic',
    }),
  );
}

final class _FixtureNetwork extends HttpOverrides {}

final class _OnlyFixtureRpc extends http.BaseClient {
  _OnlyFixtureRpc(this.base);
  final Uri base;
  final _inner = http.Client();

  static const _permitted = {
    '/rest/v1/rpc/bil_diary_event_state_v1',
    '/rest/v1/rpc/bil_set_diary_event_consent_v1',
    '/rest/v1/rpc/bil_diary_event_scope_key_v1',
    '/rest/v1/rpc/bil_diary_event_exchange_v1',
    '/rest/v1/rpc/bil_get_existing_cloud_key',
    '/rest/v1/rpc/bil_sync_records',
  };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final url = request.url;
    if (request.method != 'POST' ||
        url.origin != base.origin ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        !_permitted.contains(url.path)) {
      throw StateError('Unexpected route outside the managed diary fixture');
    }
    request.followRedirects = false;
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

final class _FixtureGcm implements SystemAesGcmPrimitive {
  @override
  bool get isSupported => Platform.environment['BIL_TEST_PWSH'] != null;

  Future<String> _run(
    String mode,
    Uint8List key,
    Uint8List data, {
    Uint8List? nonce,
  }) async {
    final executable = Platform.environment['BIL_TEST_PWSH'];
    if (executable == null || key.length != 32) {
      throw StateError('The managed native AES fixture is required');
    }
    final process = await Process.start(executable, [
      '-NoProfile',
      '-File',
      'tools/qa/bil_diary_event_gcm_fixture.ps1',
      mode,
    ]);
    final output = process.stdout.transform(utf8.decoder).join();
    final drain = process.stderr.drain<void>();
    process.stdin.write(
      jsonEncode({
        'key': base64.encode(key),
        'data': base64.encode(data),
        if (nonce != null) 'nonce': base64.encode(nonce),
      }),
    );
    await process.stdin.close();
    final result = await output;
    final status = await process.exitCode;
    await drain;
    if (status != 0) throw const FormatException('Fixture AES-GCM failed');
    return result.trim();
  }

  @override
  Future<SystemAesGcmSealedPayload> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
  }) async {
    final reply = jsonDecode(await _run('encrypt', key, plaintext)) as Map;
    return SystemAesGcmSealedPayload(
      nonce: base64.decode(reply['nonce']! as String),
      protectedBytes: base64.decode(reply['data']! as String),
    );
  }

  @override
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List protectedBytes,
  }) async =>
      base64.decode(await _run('decrypt', key, protectedBytes, nonce: nonce));
}
