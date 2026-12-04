import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../app/localization/bil_locale_policy.dart';
import '../../app/localization/runtime_copy_diary_event_sync.dart';
import '../../data/database/app_database.dart';
import '../../data/database/date_keys.dart';
import '../../data/repositories/daily_log_repository.dart';
import '../../data/repositories/diary_day_evidence_store.dart';
import '../../data/repositories/water_repository.dart';
import '../cloud_platform/services/local_data_account_boundary.dart';
import '../daily_log/domain/daily_exercise_notes_codec.dart';
import 'web_diary_copy.dart';

final class WebDiaryActivityDay {
  const WebDiaryActivityDay({this.waterMl, this.exerciseTitles});

  /// Null means this category was not verified during the current round.
  final int? waterMl;
  final List<String>? exerciseTitles;

  static Future<WebDiaryActivityDay?> read({
    required AppDatabase database,
    required String ownerId,
    required DateTime day,
    required bool waterReady,
    required bool exerciseReady,
    required bool Function() isCurrent,
  }) => database.transaction(() async {
    if (!isCurrent() ||
        database.localOwnerId != ownerId ||
        (!waterReady && !exerciseReady) ||
        await LocalDataAccountBoundary(database).readBoundOwnerId() !=
            ownerId) {
      return null;
    }
    final water = waterReady
        ? await WaterRepository(database).totalForDay(day)
        : null;
    final titles = exerciseReady ? await _exerciseTitles(database, day) : null;
    if (!isCurrent()) return null;
    return WebDiaryActivityDay(waterMl: water, exerciseTitles: titles);
  });

  static Future<List<String>> _exerciseTitles(
    AppDatabase database,
    DateTime day,
  ) async {
    final row = await DailyLogRepository(database).getForDay(day);
    final structured = DailyExerciseNotesCodec.decode(row?.exerciseNotes);
    final entries = <({String uuid, DailyStructuredExerciseEntry value})>[
      for (final entry in structured.entries)
        if (jsonDecode(entry.encodedLine) case {'eventUuid': final String uuid})
          (uuid: uuid, value: entry),
    ];
    final expectedDay = dayKeyFor(day);
    final receipts = await DiaryDayEvidenceStore(database).readForEvents(
      DiaryDayEvidenceKind.exercise,
      entries.map((entry) => entry.uuid),
    );
    return List.unmodifiable([
      for (final entry in entries)
        if (receipts[entry.uuid] case final evidence?)
          if (evidence.dayKey == expectedDay &&
              evidence.eventInstant == entry.value.recordedAt?.toUtc())
            entry.value.displayName,
    ]);
  }
}

final class WebDiaryActivityPanel extends StatelessWidget {
  const WebDiaryActivityPanel({required this.readback, super.key});

  final Future<WebDiaryActivityDay?> readback;

  @override
  Widget build(BuildContext context) => FutureBuilder<WebDiaryActivityDay?>(
    future: readback,
    builder: (context, snapshot) {
      // A replaced future can retain the previous result until it completes.
      if (snapshot.connectionState != ConnectionState.done ||
          !snapshot.hasData) {
        return const SizedBox.shrink();
      }
      final activity = snapshot.data!;
      final locale = Localizations.localeOf(context);
      final tag = BilLocalePolicy.canonicalTag(locale);
      String text(String en, String ar) => WebDiaryCopy.resolve(tag, en, ar);
      final title = Theme.of(context).textTheme.titleMedium;
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (activity.waterMl case final total?)
              ListTile(
                key: const Key('web-diary-water-total'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.water_drop_outlined),
                title: Text(text('Water', 'الماء'), style: title),
                trailing: Text(
                  text('{value} mL', '{value} مل').replaceFirst(
                    '{value}',
                    NumberFormat.decimalPattern(tag).format(total),
                  ),
                ),
              ),
            if (activity.exerciseTitles case final titles?)
              ListTile(
                key: const Key('web-diary-exercise-history'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.fitness_center_outlined),
                title: Text(
                  DiaryEventSyncCopy.text(locale, DiaryEventSyncText.exercise),
                  style: title,
                ),
                subtitle: titles.isEmpty
                    ? Text(text('No activity logged', 'لا توجد تمارين مسجّلة'))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [for (final name in titles) Text(name)],
                      ),
              ),
          ],
        ),
      );
    },
  );
}
