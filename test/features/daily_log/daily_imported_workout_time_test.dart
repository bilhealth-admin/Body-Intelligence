import 'dart:convert';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/services/portable_workout_record.dart';
import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_logged_workout_list.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show NumberFormat;

void main() {
  testWidgets(
    'RTL imported workout shows real event time and retains known MFP zero',
    (tester) async {
      final db = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
        localOwnerId: 'imported-workout-time',
      );
      addTearDown(db.close);
      final occurredAt = DateTime.utc(2026, 11, 2, 8, 42);
      final records = [
        PortableWorkoutRecord.decode(
          occurrenceId: 'a' * 64,
          dayKey: '2026-11-01',
          payloadJson: jsonEncode({
            'id': 'library-id',
            'name': 'وقت محفوظ',
            'minutes': 10,
            'recordedAt': occurredAt.toIso8601String(),
            'estimatedCaloriesKcal': 64,
            'calorieEstimate': 'met',
            'met': 3.5,
            'affectsCalorieBudget': false,
          }),
        ),
        PortableWorkoutRecord.decode(
          occurrenceId: 'b' * 64,
          dayKey: '2026-11-01',
          payloadJson: jsonEncode({
            'schema': 'bil.progress.workout.v1',
            'source': 'myfitnesspal_csv',
            'id': 'older-import',
            'dayKey': '2026-11-01',
            'name': 'وقت غير معروف',
            'values': {
              'durationMinutes': 25,
              'energyKcal': 0,
              'sets': 3,
              'repsPerSet': 5,
            },
          }),
        ),
      ];
      String cell(Object? value) =>
          '"${(value?.toString() ?? '').replaceAll('"', '""')}"';
      final csv = [
        PortableWorkoutRecord.columns.map(cell).join(','),
        for (final record in records)
          PortableWorkoutRecord.columns
              .map((key) => cell(record.cells[key]))
              .join(','),
      ].join('\r\n');
      late DailyLog saved;
      await tester.runAsync(() async {
        final transfer = ProgressHistoryTransfer(db, isCurrent: () => true);
        final document = ProgressHistoryCsv.decode(utf8.encode(csv));
        expect(
          (await transfer.commit(await transfer.preview(document))).imported,
          2,
        );
        saved = (await db.select(db.dailyLogs).get()).single;
      });
      expect(saved.dayKey, '2026-11-01');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            selectedLogDateProvider.overrideWith(
              (ref) => DateTime(2026, 11, 1),
            ),
            selectedDailyLogProvider.overrideWithValue(AsyncData(saved)),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(alwaysUse24HourFormat: true),
              child: child!,
            ),
            home: const Scaffold(body: DailyLoggedWorkoutList()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final timedFinder = find.widgetWithText(ListTile, 'وقت محفوظ');
      final unknownFinder = find.widgetWithText(ListTile, 'وقت غير معروف');
      final context = tester.element(timedFinder);
      expect(Directionality.of(context), TextDirection.rtl);
      final eventTime = MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(occurredAt.toLocal()),
        alwaysUse24HourFormat: true,
      );
      final timed = tester.widget<ListTile>(timedFinder).subtitle! as Text;
      expect(timed.data, 'تمرين مستورد · $eventTime');
      expect(
        timed.data,
        isNot(contains('سعرة')),
        reason: 'A MET estimate is not an imported measured total.',
      );
      final unknown = tester.widget<ListTile>(unknownFinder).subtitle! as Text;
      final number = NumberFormat('0.##', 'ar').format;
      expect(
        unknown.data,
        'تمرين مستورد · ${number(25)} دقيقة · ${number(0)} سعرة · '
        '${number(3)} مجموعات · ${number(5)} تكرار لكل مجموعة',
      );
      expect(
        unknown.data,
        isNot(contains(':')),
        reason: 'No midnight is invented for a date-only source.',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );
}
