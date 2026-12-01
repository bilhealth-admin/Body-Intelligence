import 'dart:convert';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/profile/providers/profile_auth_identity_provider.dart';
import 'package:body_intelligence_log/features/settings/progress_history_transfer_page.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ProgressHistoryDocument _decode(String text) =>
    ProgressHistoryCsv.decode(utf8.encode(text));

void main() {
  test(
    'legacy and portable progress formats preserve localized values, notes and calendar days',
    () {
      final legacy = _decode(
        '\uFEFFrecordType,date,weightKg,measurementContext,note\r\n'
        'weight,2026-01-06,٧٩٫٢,morning,"ملاحظة, ""عربي""\nالسطر التالي"\r\n',
      );
      expect(legacy.usesDeviceCalendar, isTrue);
      expect(legacy.rows.single.value!.values['weightKg'], 79.2);
      expect(legacy.rows.single.value!.note, 'ملاحظة, "عربي"\nالسطر التالي');
      final migrated = _decode(
        ProgressHistoryCsv.encode([legacy.rows.single.value!]),
      );
      expect(migrated.usesDeviceCalendar, isFalse);
      expect(migrated.rows.single.value!.dayKey, '2026-01-06');
      expect(
        migrated.rows.single.value!.content,
        legacy.rows.single.value!.content,
      );

      final explicit = _decode(
        'recordType,date,dayKey,weightLb,note\n'
        'weight,2026-01-06T00:30:00+14:00,2026-01-06,"١٧٥,٠",=ملاحظة\n',
      ).rows.single.value!;
      expect(explicit.dayKey, '2026-01-06');
      expect(explicit.values['weightKg'], closeTo(79.37866475, 0.000001));
      final portable = ProgressHistoryCsv.encode([explicit]);
      expect(portable, contains('"literal-prefix"'));
      expect(_decode(portable).rows.single.value!.note, '=ملاحظة');
    },
  );

  test(
    'malformed CSV, impossible dates, and unsupported datasets are not accepted',
    () {
      expect(
        () => _decode('recordType,date,mealId\nmeal,2026-01-01,7'),
        throwsFormatException,
      );
      expect(
        () => _decode('date,weightKg\n2026-01-01,"90'),
        throwsFormatException,
      );
      final invalid = _decode(
        'recordType,date,weightKg,waistCm\n'
        'weight,2026-02-30,80,\n'
        'bodyMeasurement,2026-01-05,,2999\n'
        'workout,2026-01-05,,\n',
      );
      expect(invalid.rows.map((row) => row.issue), [
        ProgressHistoryRowIssue.invalid,
        ProgressHistoryRowIssue.invalid,
        ProgressHistoryRowIssue.unsupported,
      ]);
    },
  );

  test(
    'preview, conflicting and repeated rows, durable undo, and export round-trip are scoped',
    () async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'synthetic-owner',
      );
      addTearDown(database.close);
      final weight = WeightRepository(database);
      final preserved = await weight.addWeight(
        79,
        date: DateTime(2026, 1, 1),
        note: 'Existing',
      );
      final estimate = ProgressHistoryTransfer(database, isCurrent: () => true);
      final document = _decode(
        'recordType,date,dayKey,weightKg,waistCm\n'
        'weight,2026-01-01,2026-01-01,77,\n'
        'weight,2026-01-02,2026-01-02,81,\n'
        'weight,2026-01-02,2026-01-02,81,\n'
        'weight,2026-01-03,2026-01-03,82,\n'
        'weight,2026-01-03,2026-01-03,83,\n'
        'bodyMeasurement,2026-01-02,2026-01-02,,88\n'
        'bodyMeasurement,2026-01-04,2026-01-04,,999\n',
      );
      final preview = await estimate.preview(document);
      expect((await weight.getAll()).map((row) => row.id), [preserved]);
      expect(
        await database.select(database.bodyMeasurementEntries).get(),
        isEmpty,
      );
      expect(preview.rows.map((row) => row.outcome), [
        ProgressHistoryOutcome.conflict,
        ProgressHistoryOutcome.insert,
        ProgressHistoryOutcome.duplicate,
        ProgressHistoryOutcome.conflict,
        ProgressHistoryOutcome.conflict,
        ProgressHistoryOutcome.insert,
        ProgressHistoryOutcome.invalid,
      ]);
      expect(await estimate.commit(preview), (
        imported: 2,
        duplicate: 1,
        conflict: 3,
        invalid: 1,
        unsupported: 0,
      ));
      final second = await estimate.preview(document);
      expect((await estimate.commit(second)).imported, 0);
      final scoped = await estimate.export(
        from: DateTime(2026, 1, 2),
        to: DateTime(2026, 1, 2),
      );
      final reimport = _decode(ProgressHistoryCsv.encode(scoped));
      expect(
        reimport.rows.map((row) => row.value!.content),
        scoped.map((row) => row.content),
      );
      expect(reimport.rows.map((row) => row.value!.dayKey).toSet(), {
        '2026-01-02',
      });
      final restoredTransfer = ProgressHistoryTransfer(
        database,
        isCurrent: () => true,
      );
      final receipt = (await restoredTransfer.pendingUndo())!;
      expect(receipt.count, 2);

      final edited = (await weight.getForDay(DateTime(2026, 1, 2)))!;
      await weight.updateWeight(id: edited.id, weight: 84, date: edited.date);
      expect(await restoredTransfer.undo(receipt.id), (removed: 1, kept: 1));
      expect(await restoredTransfer.pendingUndo(), isNull);
      expect((await weight.getForDay(DateTime(2026, 1, 1)))!.note, 'Existing');
      expect((await weight.getForDay(DateTime(2026, 1, 2)))!.weight, 84);
      expect(
        (await database.select(database.bodyMeasurementEntries).get())
            .single
            .deletedAt,
        isNotNull,
      );
      expect(
        (await restoredTransfer.commit(
          await restoredTransfer.preview(document),
        )).imported,
        0,
      );
    },
  );

  test(
    'BIL exercise note export imports only manual notes, guards collisions, and undoes the note alone',
    () async {
      final original = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'exercise-source',
      );
      final destination = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'exercise-destination',
      );
      addTearDown(original.close);
      addTearDown(destination.close);
      final first = DateTime(2026, 1, 6, 12);
      final conflicting = DateTime(2026, 1, 7, 12);
      final structured = DateTime(2026, 1, 8, 12);
      final closed = DateTime(2026, 1, 9, 12);

      Future<void> saveDay(
        AppDatabase db,
        DateTime date, {
        String? note,
        int? steps,
        String? otherNote,
        String? lifecycle,
      }) => db
          .into(db.dailyLogs)
          .insert(
            DailyLogsCompanion.insert(
              date: date,
              dayKey: '2026-01-0${date.day}',
              exerciseNotes: Value(note),
              notes: Value(otherNote),
              steps: Value(steps),
              lifecycleState: Value(lifecycle),
            ),
          );

      const walkingNote = 'Evening walk, easy pace\nShort cool-down';
      await saveDay(original, first, note: walkingNote, steps: 7500);
      await saveDay(original, conflicting, note: 'Imported exercise note');
      await saveDay(original, structured, note: '{"name":"Connected workout"}');
      await saveDay(original, closed, note: 'Closed-day note');
      await saveDay(destination, first, steps: 1200, otherNote: 'Keep this');
      await saveDay(destination, conflicting, note: 'Keep current workout');
      await saveDay(destination, closed, lifecycle: 'closed');
      final files = await LocalDataLifecycleService(original).exportCsvFiles();
      final document = _decode(files['BIL-exercise.csv']!);
      expect(document.isExerciseNotes, isTrue);
      expect(document.usesDeviceCalendar, isTrue);
      final transfer = ProgressHistoryTransfer(
        destination,
        isCurrent: () => true,
      );
      final initial = await transfer.preview(document);
      expect(initial.count(ProgressHistoryOutcome.insert), 1);
      expect(initial.count(ProgressHistoryOutcome.conflict), 2);
      expect(initial.count(ProgressHistoryOutcome.unsupported), 2);
      Future<DailyLog> originalDay() => (destination.select(
        destination.dailyLogs,
      )..where((entry) => entry.dayKey.equals('2026-01-06'))).getSingle();
      expect((await originalDay()).exerciseNotes, isNull);

      expect((await transfer.commit(initial)).imported, 1);
      final saved = await originalDay();
      expect(saved.exerciseNotes, walkingNote);
      expect(saved.notes, 'Keep this');
      expect(saved.steps, 1200);
      final again = await transfer.preview(document);
      expect(again.count(ProgressHistoryOutcome.duplicate), 1);
      expect((await transfer.commit(again)).imported, 0);
      final reopened = ProgressHistoryTransfer(
        destination,
        isCurrent: () => true,
      );
      final receipt = await reopened.pendingUndo();
      expect(receipt?.count, 1);
      expect(await reopened.undo(receipt!.id), (removed: 1, kept: 0));
      final undone = await originalDay();
      expect(undone.uuid, saved.uuid);
      expect(undone.exerciseNotes, isNull);
      expect(undone.steps, 1200);
      expect(undone.notes, 'Keep this');
      final conflicts = await destination.select(destination.dailyLogs).get();
      expect(
        conflicts
            .where((row) => row.dayKey == '2026-01-07')
            .single
            .exerciseNotes,
        'Keep current workout',
      );
      expect(
        conflicts
            .where((row) => row.dayKey == '2026-01-09')
            .single
            .exerciseNotes,
        isNull,
      );
    },
  );

  test(
    'stale preview or a different account visit cannot commit even one row',
    () async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'synthetic-owner',
      );
      addTearDown(database.close);
      var live = true;
      final transfer = ProgressHistoryTransfer(database, isCurrent: () => live);
      final document = _decode('date,weightKg\n2026-03-01,80\n2026-03-02,81');
      final forecast = await transfer.preview(document);
      final otherVisit = ProgressHistoryTransfer(
        database,
        isCurrent: () => true,
      );
      await expectLater(
        otherVisit.commit(forecast),
        throwsA(isA<ProgressHistoryOwnerChanged>()),
      );
      live = false;
      await expectLater(
        transfer.commit(forecast),
        throwsA(isA<ProgressHistoryOwnerChanged>()),
      );
      expect(await database.select(database.weightEntries).get(), isEmpty);
      live = true;
      final existing = WeightRepository(database);
      await existing.addWeight(99, date: DateTime(2026, 3, 2));
      await expectLater(
        transfer.commit(forecast),
        throwsA(isA<ProgressHistoryPreviewChanged>()),
      );
      expect((await existing.getAll()).map((row) => row.weight), [99]);
    },
  );

  test(
    '1,000-row local probe reports separate parser and collision timings',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final csv = [
        'date,weightKg',
        for (var index = 1; index <= 1000; index++)
          '${DateTime(2020, 1, index).toIso8601String().substring(0, 10)},80',
      ].join('\n');
      final watch = Stopwatch()..start();
      final document = _decode(csv);
      final parserMs = watch.elapsedMilliseconds;
      final transfer = ProgressHistoryTransfer(database, isCurrent: () => true);
      final summary = await transfer.preview(document);
      expect(summary.count(ProgressHistoryOutcome.insert), 1000);
      expect(await database.select(database.weightEntries).get(), isEmpty);
      debugPrint(
        'progress csv local synthetic benchmark: parse=${parserMs}ms, preview=${watch.elapsedMilliseconds - parserMs}ms',
      );
    },
  );

  testWidgets(
    'Settings form previews before adding and prepares a report locally',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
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
              (ref) => Stream.value(const ProfileAuthIdentity.local()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: const [AppLocalizations.delegate],
            home: ProgressHistoryTransferPage(
              chooseFile: () async => XFile.fromData(
                Uint8List.fromList(utf8.encode('date,weightKg\n2026-01-03,80')),
                name: 'synthetic.csv',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose CSV file'));
      await see(find.text('New 1'));
      expect(await tester.runAsync(WeightRepository(database).getAll), isEmpty);
      final review = find.text('Review and import');
      await tester.ensureVisible(review);
      await tester.pump();
      await tester.tap(review);
      final confirm = find.text('Import records');
      await see(confirm);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(confirm);
      await see(find.textContaining('Imported 1.'));
      expect(
        (await tester.runAsync(
          WeightRepository(database).getAll,
        ))!.single.weight,
        80,
      );
      final report = find.text('Prepare readable report');
      await tester.ensureVisible(report);
      await tester.pump();
      await tester.tap(report);
      await see(find.text('Share prepared file'));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
