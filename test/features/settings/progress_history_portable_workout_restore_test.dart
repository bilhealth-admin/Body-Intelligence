import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/app/services/portable_workout_record.dart';
import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/features/daily_log/domain/daily_exercise_notes_codec.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

AppDatabase _open() {
  final db = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: 'workout-owner',
  );
  addTearDown(db.close);
  return db;
}

Future<void> _save(
  AppDatabase db,
  String key,
  String notes, {
  bool closed = false,
}) => db
    .into(db.dailyLogs)
    .insert(
      DailyLogsCompanion.insert(
        date: DateTime.utc(2026, 11, 2, 5),
        dayKey: key,
        exerciseNotes: Value(notes),
        lifecycleState: Value(closed ? 'closed' : 'open'),
      ),
    );

String _csv(List<Map<String, Object?>> rows) {
  String cell(Object? value) =>
      '"${(value?.toString() ?? '').replaceAll('"', '""')}"';
  return [
    PortableWorkoutRecord.columns.map(cell).join(','),
    for (final row in rows)
      PortableWorkoutRecord.columns.map((key) => cell(row[key])).join(','),
  ].join('\r\n');
}

ProgressHistoryDocument _decode(String csv) =>
    ProgressHistoryCsv.decode(utf8.encode(csv));

Map<String, Object?> _exercise({String time = '2026-11-02T05:30:00Z'}) => {
  'id': 'strength-repeat', 'name': 'ضغط, "بطيء"\nBench', 'recordedAt': time,
  // Unequal sets, explicit zero, unknown weight, units, rest and notes are
  // independent evidence. A summary must never flatten these into 3 x 5.
  'sets': [
    {'reps': 8, 'weight': 40.5, 'unit': 'kg', 'restSeconds': 90},
    {'reps': 6, 'weight': 95, 'unit': 'lb', 'note': 'آخر, "تكرار"'},
    {'reps': 0, 'weight': null, 'unit': 'kg'},
  ],
};

void main() {
  test(
    'structured occurrences roundtrip full payload, real time and assigned DST diary day',
    () async {
      final source = _open();
      final first = _exercise();
      final later = _exercise(time: '2026-11-02T06:30:00Z');
      await _save(
        source,
        '2026-11-01',
        [
          '  ملاحظة يدوية  ',
          jsonEncode(first),
          jsonEncode(first),
          jsonEncode(later),
          jsonEncode({
            'kind': 'custom_workout_routine',
            'id': 'old-routine',
            'title': 'روتين قديم',
            'movementIds': ['core'],
            'movementCount': 1,
          }),
        ].join('\r\n'),
      );
      // Actual instant is inside the selected range, assigned diary day is not.
      await _save(
        source,
        '2026-11-02',
        jsonEncode(_exercise(time: '2026-11-01T12:00:00Z')),
      );
      final lifecycle = LocalDataLifecycleService(source);
      final legacy = await lifecycle.exportCsvFiles();
      expect(legacy.keys, [
        'BIL-progress.csv',
        'BIL-meal-nutrition.csv',
        'BIL-exercise.csv',
      ]);
      expect(
        legacy['BIL-exercise.csv'],
        startsWith('"recordType","date","exerciseNotes","steps"\r\n'),
      );
      expect(
        _decode(
          legacy['BIL-exercise.csv']!,
        ).rows.every((row) => row.value?.kind != ProgressHistoryKind.workout),
        isTrue,
      );

      final csv = await lifecycle.exportPortableWorkoutsCsv(
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 1),
      );
      final document = _decode(csv);
      expect(document.rows, hasLength(4));
      final records = document.rows
          .map((row) => row.value!.portableWorkout!)
          .toList();
      expect(records.map((row) => row.occurrenceId).toSet(), hasLength(4));
      expect(records.every((row) => row.dayKey == '2026-11-01'), isTrue);
      expect(records.first.recordedAt, DateTime.utc(2026, 11, 2, 5, 30));
      expect(records.last.recordedAt, isNull);
      expect(jsonDecode(records.first.payloadJson), first);
      expect(
        await lifecycle.exportPortableWorkoutsCsv(
          from: DateTime(2026, 11, 1),
          to: DateTime(2026, 11, 1),
        ),
        csv,
      );
      final ownPreview = await ProgressHistoryTransfer(
        source,
        isCurrent: () => true,
      ).preview(document);
      expect(ownPreview.count(ProgressHistoryOutcome.duplicate), 4);

      final target = _open();
      const manual = '  keep my exact note  \r\n';
      await _save(target, '2026-11-01', manual);
      final transfer = ProgressHistoryTransfer(target, isCurrent: () => true);
      final initial = await transfer.preview(document);
      expect(initial.count(ProgressHistoryOutcome.insert), 4);
      expect((await transfer.commit(initial)).imported, 4);
      final saved = (await target.select(target.dailyLogs).get()).single;
      expect(saved.exerciseNotes, startsWith(manual));
      final entries = DailyExerciseNotesCodec.decode(
        saved.exerciseNotes,
      ).entries;
      expect(entries, hasLength(4));
      expect(entries.first.recordedAt, records.first.recordedAt);
      expect(entries.last.recordedAt, isNull);
      expect(entries.every((entry) => entry.importedDetails != null), isTrue);
      expect(entries.first.encodedLine, contains('"source":"bil_csv"'));
      final restored = await LocalDataLifecycleService(
        target,
      ).exportPortableWorkoutsCsv();
      expect(restored, csv);
      expect(
        (await transfer.commit(await transfer.preview(document))).imported,
        0,
      );
      final receipt = (await ProgressHistoryTransfer(
        target,
        isCurrent: () => true,
      ).pendingUndo())!;
      expect(await transfer.undo(receipt.id), (removed: 4, kept: 0));
      expect(
        (await target.select(target.dailyLogs).get()).single.exerciseNotes,
        manual,
      );
    },
  );

  test(
    'source payload changes conflict, duplicate file rows do not add occurrences',
    () async {
      final source = _open();
      await _save(source, '2026-11-01', jsonEncode(_exercise()));
      final csv = await LocalDataLifecycleService(
        source,
      ).exportPortableWorkoutsCsv();
      final record = _decode(csv).rows.single.value!.portableWorkout!;
      final target = _open();
      final transfer = ProgressHistoryTransfer(target, isCurrent: () => true);
      final repeated = _decode(_csv([record.cells, record.cells]));
      expect(
        (await transfer.preview(repeated)).rows.map((row) => row.outcome),
        [ProgressHistoryOutcome.insert, ProgressHistoryOutcome.duplicate],
      );
      expect(
        (await transfer.commit(await transfer.preview(repeated))).imported,
        1,
      );
      // Repeated input lines must not multiply the one existing occurrence
      // into an artificial local collision during the indexed read.
      expect(
        (await transfer.preview(
          repeated,
        )).count(ProgressHistoryOutcome.duplicate),
        2,
      );
      final manyCopies = _decode(_csv(List.filled(512, record.cells)));
      expect(
        (await transfer.preview(
          manyCopies,
        )).count(ProgressHistoryOutcome.duplicate),
        512,
      );
      final changed = PortableWorkoutRecord.decode(
        occurrenceId: record.occurrenceId,
        dayKey: record.dayKey,
        payloadJson: jsonEncode({
          ..._exercise(),
          'sets': [
            {'reps': 5, 'weight': 100, 'unit': 'kg'},
          ],
        }),
      );
      expect(
        (await transfer.preview(
          _decode(_csv([changed.cells])),
        )).rows.single.outcome,
        ProgressHistoryOutcome.conflict,
      );
      expect(
        (await transfer.preview(
          _decode(_csv([record.cells, changed.cells])),
        )).rows.every((row) => row.outcome == ProgressHistoryOutcome.conflict),
        isTrue,
      );
    },
  );

  test(
    'native overlap, closed day, stale preview and retired owner do not write',
    () async {
      final source = _open();
      await _save(source, '2026-11-01', jsonEncode(_exercise()));
      final document = _decode(
        await LocalDataLifecycleService(source).exportPortableWorkoutsCsv(),
      );
      final target = _open();
      var connected = <String>{'2026-11-01'};
      var current = true;
      final transfer = ProgressHistoryTransfer(
        target,
        isCurrent: () => current,
        readConnectedWorkoutDays: (days) async => days.intersection(connected),
      );
      expect(
        (await transfer.preview(document)).rows.single.outcome,
        ProgressHistoryOutcome.conflict,
      );
      connected = {};
      final preview = await transfer.preview(document);
      current = false;
      await expectLater(
        transfer.commit(preview),
        throwsA(isA<ProgressHistoryOwnerChanged>()),
      );
      expect(await target.select(target.dailyLogs).get(), isEmpty);
      current = true;
      await _save(target, '2026-11-01', '', closed: true);
      await expectLater(
        transfer.commit(preview),
        throwsA(isA<ProgressHistoryPreviewChanged>()),
      );
      expect(
        (await transfer.preview(document)).rows.single.outcome,
        ProgressHistoryOutcome.conflict,
      );

      final native = _open();
      final nativeLine = jsonEncode({
        'id': 'native',
        'name': 'Other exercise',
        'source': 'health_connect',
        'recordedAt': '2026-11-02T05:30:00Z',
        'steps': 500,
      });
      await _save(native, '2026-11-01', nativeLine);
      expect(
        _decode(
          await LocalDataLifecycleService(native).exportPortableWorkoutsCsv(),
        ).rows,
        isEmpty,
      );
      final nativeTransfer = ProgressHistoryTransfer(
        native,
        isCurrent: () => true,
      );
      expect(
        (await nativeTransfer.preview(document)).rows.single.outcome,
        ProgressHistoryOutcome.conflict,
      );
      expect(
        (await native.select(native.dailyLogs).get()).single.exerciseNotes,
        nativeLine,
      );
    },
  );

  test(
    'strict version, instant, bounds and unknown event time remain distinct',
    () {
      final record = PortableWorkoutRecord.decode(
        occurrenceId: 'a' * 64,
        dayKey: '2026-03-08',
        payloadJson: jsonEncode(_exercise()),
      );
      for (final changes in [
        {'workoutSchema': 'bil-workout-record-v99'},
        {'dayKey': '2026-02-30'},
        {'recordedAtUtc': ''},
        {
          'payloadJson': jsonEncode({
            ..._exercise(),
            'recordedAt': '2026-02-30T05:30:00Z',
          }),
        },
        {
          'payloadJson': jsonEncode({
            ..._exercise(),
            'recordedAt': '2026-11-02T25:30:00Z',
          }),
        },
        {
          'payloadJson': jsonEncode({..._exercise(), 'note': 'a' * 4097}),
        },
        {
          'payloadJson': jsonEncode({..._exercise(), 'source': 'apple_health'}),
        },
      ]) {
        final input = _decode(
          _csv([
            {...record.cells, ...changes},
          ]),
        ).rows.single;
        expect(input.value, isNull);
        expect(
          input.issue,
          changes.containsKey('workoutSchema')
              ? ProgressHistoryRowIssue.unsupported
              : ProgressHistoryRowIssue.invalid,
        );
      }
      final unknown = PortableWorkoutRecord.decode(
        occurrenceId: 'b' * 64,
        dayKey: '2026-03-08',
        payloadJson: '{"id":"old","name":"Old saved workout"}',
      );
      final parsed = _decode(_csv([unknown.cells])).rows.single.value!;
      expect(parsed.portableWorkout!.recordedAt, isNull);
      expect(parsed.dayKey, '2026-03-08');
      expect(
        parsed.portableWorkout!.storedFields().containsKey('recordedAt'),
        isFalse,
      );
    },
  );

  test(
    'durable undo after database reopen preserves later edited occurrence',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'bil-workout-roundtrip-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final path = File('${dir.path}/diary.sqlite');
      final source = _open();
      await _save(
        source,
        '2026-11-01',
        [
          jsonEncode(_exercise()),
          jsonEncode(_exercise(time: '2026-11-02T06:30:00Z')),
        ].join('\n'),
      );
      final document = _decode(
        await LocalDataLifecycleService(source).exportPortableWorkoutsCsv(),
      );
      AppDatabase openDisk() => AppDatabase.forTesting(
        NativeDatabase(path),
        localOwnerId: 'workout-owner',
      );
      var db = openDisk();
      await _save(db, '2026-11-01', '  original manual  ');
      final transfer = ProgressHistoryTransfer(db, isCurrent: () => true);
      await transfer.commit(await transfer.preview(document));
      final saved = (await db.select(db.dailyLogs).get()).single;
      final entries = DailyExerciseNotesCodec.decode(
        saved.exerciseNotes,
      ).entries;
      final changed = saved.exerciseNotes!.replaceFirst(
        entries.first.encodedLine,
        entries.first.encodedLine.replaceFirst(
          '"name":',
          '"changed":true,"name":',
        ),
      );
      await (db.update(db.dailyLogs)..where((row) => row.id.equals(saved.id)))
          .write(DailyLogsCompanion(exerciseNotes: Value(changed)));
      await db.close();
      db = openDisk();
      addTearDown(db.close);
      final resumed = ProgressHistoryTransfer(db, isCurrent: () => true);
      final pending = (await resumed.pendingUndo())!;
      expect(await resumed.undo(pending.id), (removed: 1, kept: 1));
      final remaining =
          (await db.select(db.dailyLogs).get()).single.exerciseNotes!;
      expect(remaining, startsWith('  original manual  \n'));
      expect(remaining, contains('"changed":true'));
      expect(DailyExerciseNotesCodec.decode(remaining).entries, hasLength(1));
    },
  );
}
