part of 'progress_history_csv.dart';

abstract final class _PortableWorkoutCsv {
  static ProgressHistoryDocument decode(
    List<String> headers,
    Map<String, int> columns,
    List<List<String>> records,
  ) {
    if (columns.length != headers.length ||
        columns.length != PortableWorkoutRecord.columns.length ||
        !PortableWorkoutRecord.columns.every(columns.containsKey)) {
      throw const FormatException('progress_csv_header');
    }
    return ProgressHistoryDocument(
      List.unmodifiable(headers),
      List.unmodifiable([
        for (var index = 1; index < records.length; index++)
          _parse(index + 1, records[index], columns),
      ]),
      externalKind: ProgressHistoryKind.workout,
    );
  }

  static ProgressHistoryInput _parse(
    int row,
    List<String> cells,
    Map<String, int> columns,
  ) {
    ProgressHistoryInput skip(ProgressHistoryRowIssue issue) =>
        (row: row, value: null, issue: issue);
    if (cells.length != columns.length) {
      return skip(ProgressHistoryRowIssue.invalid);
    }
    String cell(String key) => cells[columns[key]!];
    if (cell('workoutSchema') != PortableWorkoutRecord.csvSchema) {
      return skip(ProgressHistoryRowIssue.unsupported);
    }
    try {
      final workout = PortableWorkoutRecord.decode(
        occurrenceId: cell('occurrenceId'),
        dayKey: cell('dayKey'),
        payloadJson: cell('payloadJson'),
      );
      if (cell('recordedAtUtc') !=
          (workout.recordedAt?.toUtc().toIso8601String() ?? '')) {
        return skip(ProgressHistoryRowIssue.invalid);
      }
      return (
        row: row,
        value: ProgressHistoryRecord(
          kind: ProgressHistoryKind.workout,
          date:
              workout.recordedAt ??
              ProgressHistoryCsv._localCalendar(workout.dayKey)!,
          dayKey: workout.dayKey,
          label: workout.name,
          values: const {},
          portableWorkout: workout,
        ),
        issue: null,
      );
    } on FormatException {
      return skip(ProgressHistoryRowIssue.invalid);
    }
  }
}
