part of 'progress_history_csv.dart';

/// Re-imports the BIL summary export without treating it as individual foods.
abstract final class _PortableMealSummaryCsv {
  static const _schema = 'bil-meal-summary-v1';
  static const _totals = {
    'caloriesKcal': 'energyKcal',
    'proteinG': 'proteinG',
    'carbohydratesG': 'carbohydrateG',
    'fatG': 'fatG',
  };
  static const _metadata = [
    'summarySchema',
    'mealUuid',
    'dayKey',
    'mealDateUtc',
    'mealType',
    'itemCount',
  ];
  static final _uuid = RegExp(
    r'^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$',
  );
  static final _positiveCount = RegExp(r'^[1-9][0-9]*$');

  static ProgressHistoryDocument decode(
    List<String> headers,
    Map<String, int> columns,
    List<List<String>> records,
  ) {
    if (columns.length != headers.length ||
        columns.length != _metadata.length + _totals.length ||
        !_metadata.every(columns.containsKey) ||
        !_totals.keys.every(columns.containsKey)) {
      throw const FormatException('progress_csv_header');
    }
    return ProgressHistoryDocument(
      List.unmodifiable(headers),
      List.unmodifiable([
        for (var index = 1; index < records.length; index++)
          _parse(index + 1, records[index], columns),
      ]),
      externalKind: ProgressHistoryKind.mealSummary,
      ignoredColumns: const ['mealUuid', 'mealDateUtc', 'itemCount'],
    );
  }

  static ProgressHistoryInput _parse(
    int row,
    List<String> cells,
    Map<String, int> columns,
  ) {
    ProgressHistoryInput skip(ProgressHistoryRowIssue issue) =>
        (row: row, value: null, issue: issue);
    const invalid = ProgressHistoryRowIssue.invalid;
    const unsupported = ProgressHistoryRowIssue.unsupported;
    if (cells.length != columns.length) return skip(invalid);

    String cell(String field) => cells[columns[field]!].trim();

    final schema = cell('summarySchema');
    if (schema.isEmpty) return skip(invalid);
    if (schema != _schema) return skip(unsupported);

    final dayKey = cell('dayKey');
    final date = ProgressHistoryCsv._localCalendar(dayKey);
    final timestamp = cell('mealDateUtc');
    final count = cell('itemCount');
    if (date == null ||
        !_uuid.hasMatch(cell('mealUuid')) ||
        !timestamp.endsWith('Z') ||
        ProgressHistoryCsv._date(timestamp) == null ||
        !_positiveCount.hasMatch(count) ||
        int.tryParse(count) == null) {
      return skip(invalid);
    }

    final slot = cell('mealType');
    if (!const {'breakfast', 'lunch', 'dinner', 'snack'}.contains(slot)) {
      return skip(unsupported);
    }

    // The exporter leaves an unknown total blank. Keep that distinction
    // even when the source had no known nutrient totals for this meal.
    final values = <String, double>{};
    for (final entry in _totals.entries) {
      final raw = cell(entry.key);
      if (raw.isEmpty) continue;
      final amount = ProgressHistoryCsv._amount(raw);
      if (amount == null || amount > 1e9) return skip(invalid);
      values[entry.value] = amount;
    }
    return (
      row: row,
      value: ProgressHistoryRecord(
        kind: ProgressHistoryKind.mealSummary,
        mealSummarySource: ProgressHistoryMealSource.bilPortable,
        date: date,
        dayKey: dayKey,
        label: slot,
        values: Map.unmodifiable(values),
      ),
      issue: null,
    );
  }
}
