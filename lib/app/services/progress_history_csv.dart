import 'dart:convert';

import '../../data/database/date_keys.dart';
import '../../features/wellness/domain/fasting_session.dart';
import 'portable_workout_record.dart';

part 'progress_history_external_csv.dart';
part 'progress_history_fasting_csv.dart';
part 'progress_history_portable_meal_csv.dart';
part 'progress_history_portable_workout_csv.dart';

enum ProgressHistoryKind {
  weight,
  bodyMeasurement,
  exerciseNotes,
  mealSummary,
  workout,
  fasting,
}

enum ProgressHistoryMealSource { myFitnessPal, bilPortable }

final class ProgressHistoryRecord {
  const ProgressHistoryRecord({
    required this.kind,
    required this.date,
    required this.dayKey,
    required this.values,
    this.measurementContext = 'differentConditions',
    this.note,
    this.label,
    this.mealSummarySource,
    this.portableWorkout,
    this.completedFast,
  });

  final ProgressHistoryKind kind;
  final DateTime date;
  final String dayKey;
  final Map<String, double> values;
  final String measurementContext;
  final String? note;
  final String? label;
  final ProgressHistoryMealSource? mealSummarySource;
  final PortableWorkoutRecord? portableWorkout;
  final FastingHistoryEntry? completedFast;

  /// The portable row uses the recorded date, falling back to the current
  /// display date when a legacy session did not retain its civil bucket.
  factory ProgressHistoryRecord.fasting(FastingHistoryEntry entry) =>
      ProgressHistoryRecord(
        kind: ProgressHistoryKind.fasting,
        date: entry.endedAt,
        dayKey: entry.endedDayKey ?? dayKeyFor(entry.endedAt),
        values: const {},
        completedFast: entry,
      );

  bool get _isExternal =>
      kind == ProgressHistoryKind.mealSummary ||
      kind == ProgressHistoryKind.workout;

  String get key =>
      (completedFast == null
          ? null
          : _PortableFastingCsv.key(completedFast!)) ??
      portableWorkout?.key ??
      (_isExternal
          ? '${kind.name}:$dayKey:${label?.toLowerCase()}'
          : '${kind.name}:$dayKey');

  /// Canonical values only. Spreadsheet column order and representation of
  /// equivalent decimal numbers never affect the duplicate decision.
  String get content {
    if (portableWorkout case final workout?) return workout.content;
    if (completedFast case final fast?) {
      return _PortableFastingCsv.content(fast);
    }
    if (_isExternal) {
      final fields = values.keys.toList()..sort();
      return jsonEncode([
        {for (final field in fields) field: values[field]},
        note?.isEmpty == true ? null : note,
      ]);
    }
    return jsonEncode([
      for (final field in ProgressHistoryCsv.valueColumns) values[field],
      if (kind == ProgressHistoryKind.weight) ...[
        measurementContext,
        note?.isEmpty == true ? null : note,
      ],
      if (kind == ProgressHistoryKind.exerciseNotes) note,
    ]);
  }

  Map<String, Object?> get cells {
    if (completedFast case final fast?) {
      return {
        'recordType': kind.name,
        'date': fast.endedAt.toUtc().toIso8601String(),
        'dayKey': dayKey,
        'note': _PortableFastingCsv.metadata(fast),
      };
    }
    final protectNote =
        note != null && ProgressHistoryCsv._formula.hasMatch(note!);
    return {
      'recordType': kind.name,
      'date': date.toUtc().toIso8601String(),
      'dayKey': dayKey,
      'measurementContext': kind == ProgressHistoryKind.weight
          ? measurementContext
          : null,
      'note': protectNote ? "'$note" : note,
      if (protectNote) 'noteEncoding': 'literal-prefix',
      ...values,
    };
  }
}

enum ProgressHistoryRowIssue { invalid, unsupported }

typedef ProgressHistoryInput = ({
  int row,
  ProgressHistoryRecord? value,
  ProgressHistoryRowIssue? issue,
});

final class ProgressHistoryDocument {
  const ProgressHistoryDocument(
    this.columns,
    this.rows, {
    this.externalKind,
    this.ignoredColumns = const [],
  });

  final List<String> columns;
  final List<ProgressHistoryInput> rows;
  final ProgressHistoryKind? externalKind;
  final List<String> ignoredColumns;

  bool get usesDeviceCalendar =>
      externalKind == null && !columns.contains('dayKey');
  bool get isExerciseNotes => columns.contains('exerciseNotes');
}

abstract final class ProgressHistoryCsv {
  static bool isValidFasting(ProgressHistoryRecord record, DateTime now) =>
      _PortableFastingCsv.isValid(record, now);

  static const maxBytes = 2 * 1024 * 1024;
  static const maxRows = 10000;
  static const _maxColumns = 64;
  static const weightContexts = {
    'morning',
    'afterFood',
    'afterBathroom',
    'beforeFoodDrink',
    'differentConditions',
    'unspecified',
  };
  static const measurementColumns = [
    'neckCm',
    'waistCm',
    'hipsCm',
    'chestCm',
    'armCm',
    'thighCm',
  ];
  static const valueColumns = ['weightKg', ...measurementColumns];
  static const portableColumns = [
    'recordType',
    'date',
    'dayKey',
    ...valueColumns,
    'measurementContext',
    'note',
    'noteEncoding',
  ];
  static const _acceptedColumns = {...portableColumns, 'weightLb'};
  static const _exerciseColumns = {
    'recordType',
    'date',
    'exerciseNotes',
    'steps',
  };
  static final _calendar = RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})$');
  static final _timestamp = RegExp(
    r'^([0-9]{4}-[0-9]{2}-[0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.[0-9]{1,6})?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])$',
  );
  static final _digits = RegExp(r'[٠-٩۰-۹]');
  static final _decimal = RegExp(r'^[0-9]+(?:\.[0-9]+)?$');
  static final _formula = RegExp(r'^\s*[=+@-]');

  static ProgressHistoryDocument decode(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const FormatException('progress_csv_size');
    }
    var source = utf8.decode(bytes);
    if (source.startsWith('\uFEFF')) source = source.substring(1);
    final records = _cells(source);
    if (records.isEmpty) throw const FormatException('progress_csv_header');
    final headers = records.first.map((value) => value.trim()).toList();
    final columns = {
      for (var index = 0; index < headers.length; index++)
        headers[index]: index,
    };
    if (columns.length == _exerciseColumns.length &&
        columns.length == headers.length &&
        columns.keys.every(_exerciseColumns.contains)) {
      return ProgressHistoryDocument(
        List.unmodifiable(headers),
        List.unmodifiable([
          for (var index = 1; index < records.length; index++)
            ..._exerciseRow(index + 1, records[index], columns),
        ]),
      );
    }
    if (columns.containsKey('summarySchema')) {
      return _PortableMealSummaryCsv.decode(headers, columns, records);
    }
    if (columns.containsKey('workoutSchema')) {
      return _PortableWorkoutCsv.decode(headers, columns, records);
    }
    final external = _ExternalProgressHistoryCsv.decode(headers, records);
    if (external != null) return external;
    if (columns.length != headers.length ||
        !columns.containsKey('date') ||
        !columns.keys.every(_acceptedColumns.contains) ||
        !columns.keys.any({...valueColumns, 'weightLb'}.contains)) {
      throw const FormatException('progress_csv_header');
    }
    final now = DateTime.now().toUtc();
    return ProgressHistoryDocument(
      List.unmodifiable(headers),
      List.unmodifiable([
        for (var index = 1; index < records.length; index++)
          _row(index + 1, records[index], columns, now),
      ]),
    );
  }

  static Iterable<ProgressHistoryInput> _exerciseRow(
    int row,
    List<String> cells,
    Map<String, int> columns,
  ) sync* {
    ProgressHistoryInput skipped(ProgressHistoryRowIssue issue) =>
        (row: row, value: null, issue: issue);
    if (cells.length != columns.length) {
      yield skipped(ProgressHistoryRowIssue.invalid);
      return;
    }
    String cell(String column) => cells[columns[column]!];
    final date = _date(cell('date').trim());
    final notes = cell('exerciseNotes');
    if (date == null || notes.length > 4096) {
      yield skipped(ProgressHistoryRowIssue.invalid);
      return;
    }
    // BIL's published exercise CSV does not identify the source or the
    // evidence of steps and structured sessions. Preserve human notes only.
    final structured = notes.split(RegExp(r'[\r\n]+')).any((line) {
      final trimmed = line.trimLeft();
      return trimmed.startsWith('{') || trimmed.startsWith('[');
    });
    if (cell('recordType').trim() != 'dailyExerciseNote' ||
        structured ||
        notes.trim().isEmpty) {
      yield skipped(ProgressHistoryRowIssue.unsupported);
      return;
    }
    yield (
      row: row,
      value: ProgressHistoryRecord(
        kind: ProgressHistoryKind.exerciseNotes,
        date: date,
        dayKey: dayKeyFor(date),
        values: const {},
        note: notes,
      ),
      issue: null,
    );
    if (cell('steps').trim().isNotEmpty) {
      yield skipped(ProgressHistoryRowIssue.unsupported);
    }
  }

  static ProgressHistoryInput _row(
    int row,
    List<String> cells,
    Map<String, int> columns,
    DateTime now,
  ) {
    ProgressHistoryInput bad(ProgressHistoryRowIssue issue) =>
        (row: row, value: null, issue: issue);
    if (cells.length != columns.length) {
      return bad(ProgressHistoryRowIssue.invalid);
    }
    String raw(String key) => switch (columns[key]) {
      final int index => cells[index],
      _ => '',
    };
    String cell(String key) => raw(key).trim();
    final type = cell('recordType');
    if (type == ProgressHistoryKind.fasting.name) {
      return _PortableFastingCsv.decode(row, cell, now);
    }
    final kind = switch (type) {
      'weight' => ProgressHistoryKind.weight,
      'bodyMeasurement' => ProgressHistoryKind.bodyMeasurement,
      ''
          when !columns.containsKey('recordType') &&
              (columns.containsKey('weightKg') ||
                  columns.containsKey('weightLb')) &&
              !measurementColumns.any(columns.containsKey) =>
        ProgressHistoryKind.weight,
      ''
          when !columns.containsKey('recordType') &&
              !columns.containsKey('weightKg') &&
              !columns.containsKey('weightLb') =>
        ProgressHistoryKind.bodyMeasurement,
      _ => null,
    };
    if (kind == null) return bad(ProgressHistoryRowIssue.unsupported);

    final date = _date(cell('date'));
    final dayText = cell('dayKey');
    final day = dayText.isEmpty ? null : _localCalendar(dayText);
    if (date == null || (columns.containsKey('dayKey') && day == null)) {
      return bad(ProgressHistoryRowIssue.invalid);
    }
    final calendar = day == null ? dayKeyFor(date) : dayKeyFor(day);
    final storedDate = day == null || dayKeyFor(date) == calendar ? date : day;
    final values = <String, double>{};
    var context = 'differentConditions';
    String? note;
    if (kind == ProgressHistoryKind.weight) {
      final kg = cell('weightKg');
      final lb = cell('weightLb');
      if ((kg.isEmpty == lb.isEmpty) ||
          measurementColumns.any((key) => cell(key).isNotEmpty)) {
        return bad(ProgressHistoryRowIssue.invalid);
      }
      final amount = _amount(kg.isEmpty ? lb : kg);
      final weight = amount == null
          ? null
          : kg.isEmpty
          ? amount * 0.45359237
          : amount;
      if (weight == null || weight < 20 || weight > 500) {
        return bad(ProgressHistoryRowIssue.invalid);
      }
      values['weightKg'] = weight;
      if (cell('measurementContext').isNotEmpty) {
        context = cell('measurementContext');
      }
      final noteEncoding = cell('noteEncoding');
      var originalNote = raw('note');
      if (noteEncoding.isNotEmpty) {
        if (noteEncoding != 'literal-prefix' ||
            !originalNote.startsWith("'") ||
            !_formula.hasMatch(originalNote.substring(1))) {
          return bad(ProgressHistoryRowIssue.invalid);
        }
        originalNote = originalNote.substring(1);
      }
      if (!weightContexts.contains(context) || originalNote.length > 4096) {
        return bad(ProgressHistoryRowIssue.invalid);
      }
      if (originalNote.isNotEmpty) note = originalNote;
    } else {
      if (cell('weightKg').isNotEmpty ||
          cell('weightLb').isNotEmpty ||
          cell('measurementContext').isNotEmpty ||
          raw('note').isNotEmpty ||
          cell('noteEncoding').isNotEmpty) {
        return bad(ProgressHistoryRowIssue.invalid);
      }
      for (final field in measurementColumns) {
        final value = cell(field);
        if (value.isEmpty) continue;
        final amount = _amount(value);
        if (amount == null || amount < 20 || amount > 300) {
          return bad(ProgressHistoryRowIssue.invalid);
        }
        values[field] = amount;
      }
      if (values.isEmpty) return bad(ProgressHistoryRowIssue.invalid);
    }

    return (
      row: row,
      value: ProgressHistoryRecord(
        kind: kind,
        date: storedDate,
        dayKey: calendar,
        values: Map.unmodifiable(values),
        measurementContext: context,
        note: note,
      ),
      issue: null,
    );
  }

  static DateTime? _localCalendar(String value) {
    final match = _calendar.firstMatch(value);
    if (match == null) return null;
    final date = DateTime(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
      12,
    );
    return date.year >= 1900 && dayKeyFor(date) == value ? date : null;
  }

  static DateTime? _date(String raw) {
    final plain = _localCalendar(raw);
    if (plain != null) return plain;
    final match = _timestamp.firstMatch(raw);
    if (match == null ||
        _localCalendar(match[1]!) == null ||
        int.parse(match[2]!) > 23 ||
        int.parse(match[3]!) > 59 ||
        int.parse(match[4]!) > 59) {
      return null;
    }
    return DateTime.tryParse(raw);
  }

  static double? _amount(String input) {
    if (input.length > 20) return null;
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    final normalized = input
        .replaceAllMapped(_digits, (match) {
          final digit = match[0]!;
          final first = arabic.indexOf(digit);
          return (first >= 0 ? first : persian.indexOf(digit)).toString();
        })
        .replaceAll(',', '.')
        .replaceAll('٫', '.');
    if (!_decimal.hasMatch(normalized)) return null;
    final amount = double.tryParse(normalized);
    return amount != null && amount.isFinite ? amount : null;
  }

  static String encode(Iterable<ProgressHistoryRecord> records) {
    String cell(Object? value) =>
        '"${(value?.toString() ?? '').replaceAll('"', '""')}"';
    String recordLine(ProgressHistoryRecord record) {
      if (record.kind != ProgressHistoryKind.weight &&
          record.kind != ProgressHistoryKind.bodyMeasurement &&
          !(record.kind == ProgressHistoryKind.fasting &&
              record.completedFast != null)) {
        throw const FormatException('progress_csv_record_type');
      }
      final cells = record.cells;
      return portableColumns.map((key) => cell(cells[key])).join(',');
    }

    return [
      portableColumns.map(cell).join(','),
      ...records.map(recordLine),
    ].join('\r\n');
  }

  /// RFC 4180 fields, including quoted commas, quotes and multiline text.
  /// Shape and bounds are applied to records before any database operation.
  static List<List<String>> _cells(String source) {
    final records = <List<String>>[];
    var record = <String>[];
    var value = StringBuffer();
    var quoted = false;
    var closedQuote = false;

    void endField() {
      if (record.length >= _maxColumns) {
        throw const FormatException('progress_csv_columns');
      }
      record.add(value.toString());
      value = StringBuffer();
      closedQuote = false;
    }

    void endRecord() {
      endField();
      if (record.any((cell) => cell.isNotEmpty)) {
        if (records.length > maxRows) {
          throw const FormatException('progress_csv_rows');
        }
        records.add(record);
      }
      record = [];
    }

    for (var index = 0; index < source.length; index++) {
      final char = source[index];
      if (quoted) {
        if (char != '"') {
          value.write(char);
        } else if (index + 1 < source.length && source[index + 1] == '"') {
          value.write('"');
          index++;
        } else {
          quoted = false;
          closedQuote = true;
        }
      } else if (char == ',') {
        endField();
      } else if (char == '\n' || char == '\r') {
        if (char == '\r' &&
            index + 1 < source.length &&
            source[index + 1] == '\n') {
          index++;
        }
        endRecord();
      } else if (char == '"' && value.isEmpty && !closedQuote) {
        quoted = true;
      } else if (char == '"' || closedQuote) {
        throw const FormatException('progress_csv_quote');
      } else {
        value.write(char);
      }
    }
    if (quoted) throw const FormatException('progress_csv_quote');
    if (record.isNotEmpty || value.isNotEmpty || closedQuote) endRecord();
    return records;
  }
}
