part of 'progress_history_transfer.dart';

const _importedWorkoutSchema = 'bil.progress.workout.v1';
const _importedWorkoutSource = 'myfitnesspal_csv';

final _workoutLines = RegExp(r'[^\r\n]*(?:\r\n|\r|\n|$)');
final _workoutLineEnding = RegExp(r'(?:\r\n|\r|\n)$');

extension _ImportedWorkoutTransfer on ProgressHistoryTransfer {
  Future<void> _readImportedWorkoutConflicts(
    List<ProgressHistoryRecord> rows,
    Map<String, List<String?>> existing,
  ) async {
    if (rows.isEmpty) return;
    await _readPortableWorkoutConflicts(
      rows.where((row) => row.portableWorkout != null).toList(),
      existing,
    );
    final byDay = <String, Map<String, ProgressHistoryRecord>>{};
    for (final row in rows) {
      if (row.portableWorkout != null) continue;
      (byDay[row.dayKey] ??= {})[row.key] = row;
    }
    if (byDay.isEmpty) return;

    final connectedDays =
        await readConnectedWorkoutDays?.call(byDay.keys.toSet()) ??
        const <String>{};
    _guard();
    final table = database.dailyLogs;
    for (final chunk in ProgressHistoryTransfer._chunks(byDay.keys.toSet())) {
      final dailyLogs = await (database.select(
        table,
      )..where((log) => log.dayKey.isIn(chunk))).get();
      _guard();
      final dailyLogsByKey = {for (final log in dailyLogs) log.dayKey: log};
      for (final day in chunk) {
        final candidates = byDay[day]!;
        final current = dailyLogsByKey[day];
        if (current != null) {
          for (final line in _workoutLines.allMatches(
            current.exerciseNotes ?? '',
          )) {
            final workout = _readWorkoutLine(line.group(0)!);
            if (workout == null) continue;
            final name = workout['name'] ?? workout['title'];
            if (name is! String) continue;
            final normalizedName = name.trim().split(RegExp(r'\s+')).join(' ');
            final key = 'workout:$day:${normalizedName.toLowerCase()}';
            final candidate = candidates[key];
            if (candidate == null) continue;
            (existing[key] ??= []).add(
              _storedWorkoutContent(workout, candidate),
            );
          }
        }

        if (current?.lifecycleState == 'closed' ||
            connectedDays.contains(day)) {
          for (final key in candidates.keys) {
            // A known connected session without a corresponding source
            // timestamp makes a date-only export ambiguous. A local duplicate
            // is safe to report and will never be written again.
            existing.putIfAbsent(key, () => [null]);
          }
        }
      }
    }
  }

  Future<_UndoRow> _insertImportedWorkout(
    ProgressHistoryRecord row,
    String uuid,
  ) async {
    final name = row.label;
    if (row.kind != ProgressHistoryKind.workout ||
        name == null ||
        name.isEmpty) {
      throw const ProgressHistoryPreviewChanged();
    }

    final table = database.dailyLogs;
    final current = await (database.select(
      table,
    )..where((log) => log.dayKey.equals(row.dayKey))).getSingleOrNull();
    _guard();
    if (current?.lifecycleState == 'closed') {
      throw const ProgressHistoryPreviewChanged();
    }

    final previous = current?.exerciseNotes;
    final needsSeparator =
        previous != null &&
        previous.isNotEmpty &&
        !previous.endsWith('\n') &&
        !previous.endsWith('\r');
    final encoded = jsonEncode({
      if (row.portableWorkout case final workout?)
        ...workout.storedFields()
      else ...{
        'schema': _importedWorkoutSchema,
        'source': _importedWorkoutSource,
        'id': uuid,
        'dayKey': row.dayKey,
        'name': name,
        'values': row.values,
        if (row.note != null) 'note': row.note,
      },
      'insertedSeparator': needsSeparator,
      'originallyNull': previous == null,
    });
    final notes = '${previous ?? ''}${needsSeparator ? '\n' : ''}$encoded';
    final now = DateTime.now();
    if (current == null) {
      await database
          .into(table)
          .insert(
            DailyLogsCompanion.insert(
              uuid: Value(uuid),
              date: row.date,
              dayKey: row.dayKey,
              exerciseNotes: Value(notes),
              updatedAt: Value(now),
            ),
          );
    } else {
      final updated =
          await (database.update(
            table,
          )..where((log) => log.id.equals(current.id))).write(
            DailyLogsCompanion(
              exerciseNotes: Value(notes),
              updatedAt: Value(now),
            ),
          );
      if (updated != 1) throw const ProgressHistoryPreviewChanged();
    }
    _guard();

    return (
      kind: row.kind,
      uuid: current?.uuid ?? uuid,
      revision: 0,
      digest: _workoutDigest(encoded),
      updatedAtMicros: null,
    );
  }

  Future<int> _undoImportedWorkout(_UndoRow row, DateTime now) async {
    final table = database.dailyLogs;
    final current = await (database.select(
      table,
    )..where((log) => log.uuid.equals(row.uuid))).getSingleOrNull();
    _guard();
    final notes = current?.exerciseNotes;
    if (current == null ||
        current.lifecycleState == 'closed' ||
        notes == null) {
      return 0;
    }

    for (final line in _workoutLines.allMatches(notes)) {
      final payload = line.group(0)!.replaceFirst(_workoutLineEnding, '');
      if (payload.isEmpty || _workoutDigest(payload) != row.digest) continue;
      final workout = _readWorkoutLine(payload);
      final legacy =
          workout?['schema'] == _importedWorkoutSchema &&
          workout?['source'] == _importedWorkoutSource;
      final portable =
          workout != null && PortableWorkoutRecord.readStored(workout) != null;
      if ((!legacy && !portable) || workout?['dayKey'] != current.dayKey) {
        continue;
      }

      var start = line.start;
      if (line.end == notes.length &&
          workout?['insertedSeparator'] == true &&
          start > 0 &&
          notes[start - 1] == '\n' &&
          (start == 1 || notes[start - 2] != '\r')) {
        start--;
      }
      final remaining = notes.replaceRange(start, line.end, '');
      return (database.update(
        table,
      )..where((log) => log.id.equals(current.id))).write(
        DailyLogsCompanion(
          exerciseNotes: Value(
            remaining.isEmpty && workout?['originallyNull'] == true
                ? null
                : remaining,
          ),
          updatedAt: Value(now),
        ),
      );
    }
    return 0;
  }
}

Map<String, Object?>? _readWorkoutLine(String payload) {
  final text = payload.trim();
  if (!text.startsWith('{')) return null;
  try {
    final decoded = jsonDecode(text);
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}

String? _storedWorkoutContent(
  Map<String, Object?> workout,
  ProgressHistoryRecord candidate,
) {
  final name = workout['name'];
  final values = workout['values'];
  final note = workout['note'];
  if (workout['schema'] != _importedWorkoutSchema ||
      workout['source'] != _importedWorkoutSource ||
      workout['dayKey'] != candidate.dayKey ||
      name is! String ||
      values is! Map<String, Object?> ||
      (note != null && note is! String)) {
    return null;
  }

  final nutrients = <String, double>{};
  for (final entry in values.entries) {
    final amount = entry.value;
    if (amount is! num || !amount.isFinite || amount < 0) return null;
    nutrients[entry.key] = amount.toDouble();
  }
  return ProgressHistoryRecord(
    kind: ProgressHistoryKind.workout,
    date: candidate.date,
    dayKey: candidate.dayKey,
    label: name,
    values: nutrients,
    note: note as String?,
  ).content;
}

String _workoutDigest(String line) =>
    sha256.convert(utf8.encode(line)).toString();
