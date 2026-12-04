import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../../data/database/app_database.dart';
import '../../../data/repositories/daily_log_repository.dart';
import '../../../data/repositories/diary_day_evidence_store.dart';
import '../../daily_log/domain/daily_exercise_notes_codec.dart';
import '../../daily_log/domain/diary_day_evidence.dart';
import 'diary_event_sync_journal.dart';

typedef _SavedExercise = ({
  DailyLog log,
  DailyStructuredExerciseEntry? entry,
  Map<String, Object?> payload,
});

/// Applies an authenticated diary exercise occurrence. The journal owns the
/// enclosing owner transaction and retires it together with the cursor.
final class DiaryExerciseHistoryInbox {
  DiaryExerciseHistoryInbox(AppDatabase database)
    : _database = database,
      _days = DailyLogRepository(database),
      _evidence = DiaryDayEvidenceStore(database);

  static final _eventUuid = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
  );

  final AppDatabase _database;
  final DailyLogRepository _days;
  final DiaryDayEvidenceStore _evidence;

  Future<DiaryEventApplyOutcome> applyInCurrentTransaction(
    DiaryEventLocalChange change,
  ) async {
    final uuid = change.eventUuid;
    if (uuid == null) {
      // A fresh client has no local occurrence for this opaque key. Its
      // journal keeps the tombstone as the fence for any later admission.
      if (change.tombstone) return DiaryEventApplyOutcome.applied;
      throw const FormatException('Missing exercise occurrence UUID');
    }
    if (!_eventUuid.hasMatch(uuid)) return DiaryEventApplyOutcome.review;

    final opened = change.opened;
    final line = opened?.exerciseLine;
    if (change.tombstone
        ? opened != null
        : opened == null ||
              opened.eventUuid != uuid ||
              line == null ||
              line['eventUuid'] != uuid ||
              line['recordedAt'] !=
                  opened.evidence.eventInstant.toIso8601String()) {
      throw const FormatException('Invalid exercise history occurrence');
    }

    final saved = await _findOccurrences(uuid);
    if (saved.length > 1) return DiaryEventApplyOutcome.review;
    final occurrence = saved.singleOrNull;
    DiaryDayEvidence? receipt;
    try {
      receipt = await _evidence.read(DiaryDayEvidenceKind.exercise, uuid);
    } on FormatException {
      return DiaryEventApplyOutcome.review;
    }

    if (change.tombstone) return _delete(uuid, occurrence, receipt);

    final evidence = opened!.evidence;
    final date = DateTime.parse(evidence.dayKey);
    final target = await _days.getForDay(date);
    if (target?.lifecycleState == 'closed') {
      return DiaryEventApplyOutcome.review;
    }
    if (occurrence != null) {
      if (occurrence.log.dayKey != evidence.dayKey ||
          occurrence.entry == null ||
          !_samePayload(occurrence.payload, line!)) {
        return DiaryEventApplyOutcome.review;
      }
      if (receipt == null) return DiaryEventApplyOutcome.deferred;
      return receipt.encode() == evidence.encode()
          ? DiaryEventApplyOutcome.applied
          : DiaryEventApplyOutcome.review;
    }
    if (receipt != null) return DiaryEventApplyOutcome.review;

    final body = Map<String, Object?>.of(line!)..remove('eventUuid');
    try {
      await _days.appendRecordedExerciseNotes(
        date: date,
        encodedEntries: [jsonEncode(body)],
        evidence: evidence,
        // The enclosing journal transaction checks owner and visit on
        // both sides of this callback.
        isCurrent: () => true,
        singleEventUuid: uuid,
        captureForSync: false,
      );
    } on ArgumentError {
      return DiaryEventApplyOutcome.review;
    }
    return DiaryEventApplyOutcome.applied;
  }

  Future<DiaryEventApplyOutcome> _delete(
    String uuid,
    _SavedExercise? occurrence,
    DiaryDayEvidence? receipt,
  ) async {
    if (occurrence == null) {
      return receipt == null
          ? DiaryEventApplyOutcome.applied
          : DiaryEventApplyOutcome.review;
    }
    final log = occurrence.log;
    final entry = occurrence.entry;
    if (log.lifecycleState == 'closed' || entry == null) {
      return DiaryEventApplyOutcome.review;
    }
    if (receipt == null) return DiaryEventApplyOutcome.deferred;
    if (log.dayKey != receipt.dayKey ||
        entry.recordedAt?.toUtc() != receipt.eventInstant) {
      return DiaryEventApplyOutcome.review;
    }

    final replacement = DailyExerciseNotesCodec.removeEntry(
      log.exerciseNotes!,
      entry,
    );
    await _days.saveNotesAtomically(
      date: DateTime.parse(log.dayKey),
      expectedRecordUuid: log.uuid,
      expectedNotes: log.notes,
      expectedExerciseNotes: log.exerciseNotes,
      notes: log.notes,
      exerciseNotes: replacement,
      captureForSync: false,
    );
    // Retire the exact receipt even if a historical line represented the UUID
    // key with JSON escapes that the general notes editor does not search for.
    await _evidence.removeInCurrentTransaction(
      kind: DiaryDayEvidenceKind.exercise,
      eventUuids: [uuid],
    );
    return DiaryEventApplyOutcome.applied;
  }

  Future<List<_SavedExercise>> _findOccurrences(String uuid) async {
    final logs = await (_database.select(
      _database.dailyLogs,
    )..where((row) => row.exerciseNotes.contains(uuid))).get();
    final saved = <_SavedExercise>[];
    for (final log in logs) {
      final view = DailyExerciseNotesCodec.decode(log.exerciseNotes);
      final entries = {
        for (final entry in view.entries) entry.encodedLine: entry,
      };
      for (final line in view.preservedStructuredLines) {
        if (!line.contains(uuid)) continue;
        Object? decoded;
        try {
          decoded = jsonDecode(line);
        } on FormatException {
          continue;
        }
        if (decoded is Map<String, Object?> && decoded['eventUuid'] == uuid) {
          saved.add((log: log, entry: entries[line], payload: decoded));
        }
      }
    }
    return saved;
  }

  static bool _samePayload(
    Map<String, Object?> saved,
    Map<String, Object?> received,
  ) =>
      saved.length == received.length &&
      saved.entries.every((field) {
        if (!received.containsKey(field.key)) return false;
        final first = field.value;
        final second = received[field.key];
        return first is List<Object?> && second is List<Object?>
            ? listEquals(first, second)
            : first == second;
      });
}
