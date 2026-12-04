import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/profile/providers/profile_auth_identity_provider.dart';
import 'package:body_intelligence_log/features/settings/progress_history_transfer_page.dart';
import 'package:body_intelligence_log/features/wellness/data/fasting_history_repository.dart';
import 'package:body_intelligence_log/features/wellness/domain/fasting_session.dart';
import 'package:drift/native.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _history = FastingHistoryRepository.historyKey;
const _last = FastingHistoryRepository.lastMinutesKey;
const _session = 'wellness_fasting_session_v2';
const _legacy = 'wellness_fasting_started_at';
const _target = 'wellness_fasting_target_hours';
const _notify = 'wellness_fasting_notify_target';

const _legacyColumns = [
  'recordType',
  'date',
  'dayKey',
  'weightKg',
  'neckCm',
  'waistCm',
  'hipsCm',
  'chestCm',
  'armCm',
  'thighCm',
  'measurementContext',
  'note',
  'noteEncoding',
];

const _localId = '11111111-1111-4111-8111-111111111111';

AppDatabase _database(String? owner) {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: owner,
  );
  addTearDown(database.close);
  return database;
}

ProgressHistoryTransfer _transfer(AppDatabase database) =>
    ProgressHistoryTransfer(database, isCurrent: () => true);

FastingHistoryEntry _fast(
  int day, {
  int target = 16,
  String? dayKey,
  String? id,
}) => FastingHistoryEntry(
  startedAt: DateTime.utc(2025, 11, day, 1),
  endedAt: DateTime.utc(2025, 11, day, 3),
  targetHours: target,
  endedDayKey: dayKey,
  historyOccurrenceId: id,
);

ProgressHistoryDocument _decode(String csv) =>
    ProgressHistoryCsv.decode(utf8.encode(csv));

ProgressHistoryDocument _document(Iterable<FastingHistoryEntry> rows) =>
    _decode(ProgressHistoryCsv.encode(rows.map(ProgressHistoryRecord.fasting)));

String _rawCsv(List<Map<String, Object?>> rows) {
  String quote(Object? value) =>
      '"${(value ?? '').toString().replaceAll('"', '""')}"';
  return [
    _legacyColumns.map(quote).join(','),
    for (final row in rows)
      _legacyColumns.map((key) => quote(row[key])).join(','),
  ].join('\r\n');
}

Map<String, Object?> _rawRow({
  String end = '2025-11-01T03:00:00Z',
  String start = '2025-11-01T01:00:00Z',
  String day = '2025-10-31',
  Object target = 16,
  String schema = 'bil.fasting.v1',
  bool recordedDay = true,
}) => {
  'recordType': 'fasting',
  'date': end,
  'dayKey': day,
  'note': jsonEncode({
    'schema': schema,
    'startedAt': start,
    'targetHours': target,
    'recordedDay': recordedDay,
  }),
};

void main() {
  test(
    'mixed progress CSV preserves its older header and recorded civil date',
    () async {
      final source = _database('source');
      final sourcePrefs = PreferencesRepository(source);
      await WeightRepository(
        source,
      ).addWeight(71, date: DateTime(2025, 11, 1, 12), note: '=legacy note');
      const recorded = '2025-10-31';
      final sourceFast = _fast(1, dayKey: recorded, id: _localId);
      final unknownDay = _fast(4);
      await sourcePrefs.set(
        _history,
        FastingHistoryCodec.encode([unknownDay, sourceFast]),
      );
      final rows = await _transfer(source).export();
      final csv = ProgressHistoryCsv.encode(rows);
      final doc = _decode(csv);
      expect(doc.columns, _legacyColumns);
      expect(csv, isNot(contains(_localId)));
      expect(doc.rows.where((row) => row.issue == null), hasLength(3));
      final known = doc.rows
          .map((row) => row.value)
          .firstWhere((row) => row?.dayKey == recorded)!;
      expect(known.date, sourceFast.endedAt);
      expect(known.completedFast!.endedDayKey, recorded);
      final oldWeights = _decode(
        ProgressHistoryCsv.encode(
          rows.where((row) => row.kind == ProgressHistoryKind.weight),
        ),
      );
      expect(oldWeights.columns, doc.columns);
      expect(oldWeights.rows.single.value!.note, '=legacy note');
      final onlyRecordedDate = await _transfer(
        source,
      ).export(from: DateTime(2025, 10, 31), to: DateTime(2025, 10, 31));
      expect(onlyRecordedDate.single.kind, ProgressHistoryKind.fasting);

      final target = _database('target');
      final transfer = _transfer(target);
      final preview = await transfer.preview(doc);
      expect(preview.count(ProgressHistoryOutcome.insert), 3);
      expect((await transfer.commit(preview)).imported, 3);
      expect((await WeightRepository(target).getAll()).single.weight, 71);
      final history = await FastingHistoryRepository(
        PreferencesRepository(target),
      ).read();
      expect(history.records.map((row) => row.entry.endedDayKey), [
        null,
        recorded,
      ]);
      expect(history.records.first.entry.endedAt, unknownDay.endedAt);
      expect(history.records.last.entry.endedAt, sourceFast.endedAt);
      expect(history.records.last.entry.historyOccurrenceId, isNot(_localId));
    },
  );

  test(
    'schema rejects impossible dates, future or unzoned times, and unrelated cells',
    () {
      final csv = _rawCsv([
        _rawRow(start: '2025-11-01T04:00:00+03:00'),
        _rawRow(start: '2025-11-01T01:00:00Z'),
        _rawRow(day: '2025-10-30'),
        _rawRow(day: '2025-11-31'),
        _rawRow(end: '2599-01-01T03:00:00Z', day: '2599-01-01'),
        _rawRow(end: '2025-11-01T03:00:00'),
        _rawRow(start: '2025-11-01T03:00:00Z'),
        _rawRow(target: 49),
        _rawRow(target: '16'),
        _rawRow(schema: 'bil.fasting.v2'),
        {..._rawRow(), 'weightKg': '71'},
        {..._rawRow(), 'note': '{"schema":"bil.fasting.v1","other":true}'},
      ]);
      final rows = _decode(csv).rows;
      expect(rows[0].value!.key, rows[1].value!.key);
      expect(rows[0].value!.content, rows[1].value!.content);
      for (final index in [2, 3, 4, 5, 6, 7, 8, 10, 11]) {
        expect(
          rows[index].issue,
          ProgressHistoryRowIssue.invalid,
          reason: 'Row $index',
        );
      }
      expect(rows[9].issue, ProgressHistoryRowIssue.unsupported);
    },
  );

  test(
    'duplicate, inconsistent same start and active overlap never write a timer',
    () async {
      final database = _database('owner');
      final prefs = PreferencesRepository(database);
      final existing = _fast(3);
      final at = DateTime.utc(2025, 11, 4, 2);
      final active = <String, String>{
        _session: jsonEncode(
          FastingSession(startedAt: at, targetHours: 18).toJson(),
        ),
        _legacy: at.toIso8601String(),
        _target: '18',
        _notify: 'true',
      };
      await prefs.mutate(
        set: {
          ...active,
          _history: FastingHistoryCodec.encode([existing]),
          _last: '120',
        },
      );
      final fresh = _fast(1);
      final overlap = _fast(4);
      final transfer = _transfer(database);
      var preview = await transfer.preview(
        _document([existing, fresh, fresh, overlap]),
      );
      expect(preview.rows.map((row) => row.outcome), [
        ProgressHistoryOutcome.duplicate,
        ProgressHistoryOutcome.insert,
        ProgressHistoryOutcome.duplicate,
        ProgressHistoryOutcome.conflict,
      ]);
      expect((await transfer.commit(preview)).imported, 1);
      preview = await transfer.preview(
        _document([existing, _fast(1, target: 15)]),
      );
      expect(preview.rows.map((row) => row.outcome), [
        ProgressHistoryOutcome.duplicate,
        ProgressHistoryOutcome.conflict,
      ]);
      final after = await FastingHistoryRepository(prefs).read();
      expect(after.records.map((row) => row.entry.startedAt), [
        existing.startedAt,
        fresh.startedAt,
      ]);
      expect(after.lastMinutes, '120');
      for (final field in active.entries) {
        expect(await prefs.get(field.key), field.value);
      }
    },
  );

  test(
    'owner loss and a newly started legacy timer require a new preview',
    () async {
      final database = _database('owner');
      final prefs = PreferencesRepository(database);
      final candidate = _fast(3);
      final doc = _document([candidate]);
      final transfer = _transfer(database);
      final approved = await transfer.preview(doc);
      await prefs.set(_legacy, candidate.startedAt.toIso8601String());
      await expectLater(
        transfer.commit(approved),
        throwsA(isA<ProgressHistoryPreviewChanged>()),
      );
      expect(await prefs.get(_history), isNull);
      expect(await prefs.get(_legacy), candidate.startedAt.toIso8601String());

      await prefs.remove(_legacy);
      var active = true;
      final retired = ProgressHistoryTransfer(
        database,
        isCurrent: () => active,
      );
      final old = await retired.preview(doc);
      active = false;
      await expectLater(
        retired.commit(old),
        throwsA(isA<ProgressHistoryOwnerChanged>()),
      );
      await expectLater(
        _transfer(database).commit(old),
        throwsA(isA<ProgressHistoryOwnerChanged>()),
      );
      expect(await prefs.get(_history), isNull);
    },
  );

  test(
    'capacity and malformed history preserve every existing saved item',
    () async {
      final database = _database('owner');
      final prefs = PreferencesRepository(database);
      final known = List.generate(98, (i) {
        final start = DateTime.utc(2025, 9, 25).subtract(Duration(days: i));
        return FastingHistoryEntry(
          startedAt: start,
          endedAt: start.add(const Duration(hours: 1)),
          targetHours: 16,
        ).toJson();
      });
      final stored = [
        ...known,
        {'legacyUnknown': 'opaque local entry must remain'},
      ];
      await prefs.set(_history, jsonEncode(stored));
      final transfer = _transfer(database);
      final candidate = _fast(1);
      final overflow = _fast(2);
      final preview = await transfer.preview(
        _document([candidate, overflow, overflow]),
      );
      expect(preview.rows.map((row) => row.outcome), [
        ProgressHistoryOutcome.insert,
        ProgressHistoryOutcome.conflict,
        ProgressHistoryOutcome.conflict,
      ]);
      expect((await transfer.commit(preview)).imported, 1);
      final saved = jsonDecode((await prefs.get(_history))!) as List;
      expect(saved, hasLength(100));
      expect(saved.skip(1), stored);

      await prefs.set(_history, '{"incomplete":');
      final blocked = await transfer.preview(_document([candidate]));
      expect(blocked.rows.single.outcome, ProgressHistoryOutcome.conflict);
      expect((await transfer.commit(blocked)).imported, 0);
      expect(await prefs.get(_history), '{"incomplete":');
    },
  );

  test(
    'durable undo survives codec round trip and keeps an edited then reverted session',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'bil-fasting-transfer-',
      );
      final file = File('${dir.path}/owner.db');
      addTearDown(() => dir.delete(recursive: true));
      AppDatabase open() =>
          AppDatabase.forTesting(NativeDatabase(file), localOwnerId: 'owner');

      final original = open();
      final first = _fast(1);
      final edited = _fast(2, dayKey: '2025-11-02');
      try {
        final prefs = PreferencesRepository(original);
        final transfer = _transfer(original);
        final preview = await transfer.preview(_document([first, edited]));
        expect((await transfer.commit(preview)).imported, 2);
        final imported = (await prefs.get(_history))!;
        final oldMarkers = FastingHistoryCodec.decode(
          imported,
        ).map((row) => row.historyOccurrenceId);
        expect(oldMarkers, everyElement(isNotNull));
        // The Coach writer reads and re-encodes typed entries when stopping.
        await prefs.set(
          _history,
          FastingHistoryCodec.encode(FastingHistoryCodec.decode(imported)),
        );

        final repo = FastingHistoryRepository(prefs);
        final before = await repo.read();
        final row = before.records.firstWhere(
          (record) => record.entry.startedAt == edited.startedAt,
        );
        final changed = await repo.correct(
          row,
          _fast(2, target: 20, dayKey: edited.endedDayKey),
          isCurrent: () => true,
        );
        final changedRow = changed!.records.firstWhere(
          (record) => record.entry.startedAt == edited.startedAt,
        );
        await repo.correct(changedRow, edited, isCurrent: () => true);
      } finally {
        await original.close();
      }

      final reopened = open();
      addTearDown(reopened.close);
      final transfer = _transfer(reopened);
      final pending = await transfer.pendingUndo();
      expect(pending!.includesFasting, isTrue);
      expect(await transfer.undo(pending.id), (removed: 1, kept: 1));
      final repo = FastingHistoryRepository(PreferencesRepository(reopened));
      final kept = await repo.read();
      expect(kept.records.single.entry.toJson(), edited.toJson());
      expect(kept.lastMinutes, '120');
    },
  );

  testWidgets(
    'Settings CSV import previews a fast before explicit confirmation',
    (tester) async {
      final database = _database(null);
      final prefs = PreferencesRepository(database);
      final file = XFile.fromData(
        Uint8List.fromList(
          utf8.encode(
            ProgressHistoryCsv.encode([
              ProgressHistoryRecord.fasting(_fast(1)),
            ]),
          ),
        ),
        name: 'progress-and-fasting.csv',
      );
      Future<void> see(Finder target) async {
        await tester.runAsync(() async {
          for (
            var frame = 0;
            frame < 60 && target.evaluate().isEmpty;
            frame++
          ) {
            await tester.pump(const Duration(milliseconds: 16));
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        expect(target, findsOneWidget);
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            profileAuthIdentityProvider.overrideWith(
              (_) => Stream.value(const ProfileAuthIdentity.local()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: const [AppLocalizations.delegate],
            home: ProgressHistoryTransferPage(chooseFile: () async => file),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final picker = find.ancestor(
        of: find.text('Choose CSV file'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      expect(tester.widget<FilledButton>(picker).onPressed, isNotNull);
      await tester.tap(picker);
      await see(find.text('New 1'));
      expect(await tester.runAsync(() => prefs.get(_history)), isNull);
      expect(find.textContaining('Intermittent fasting'), findsOneWidget);
      final review = find.text('Review and import');
      await tester.ensureVisible(review);
      await tester.pumpAndSettle();
      await tester.tap(review);
      final confirm = find.text('Import records');
      await see(confirm);
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => prefs.get(_history)), isNull);
      await tester.tap(confirm);
      await see(find.textContaining('Imported 1.'));
      final saved = await tester.runAsync(
        () => FastingHistoryRepository(prefs).read(),
      );
      expect(saved!.records.single.entry.startedAt, _fast(1).startedAt);
      expect(await tester.runAsync(() => prefs.get(_session)), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
