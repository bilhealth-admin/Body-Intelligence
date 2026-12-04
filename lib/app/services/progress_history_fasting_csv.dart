part of 'progress_history_csv.dart';

/// Keeps the existing CSV header: older readers skip the unrecognized kind and
/// can still restore weight and measurement rows from the same file.
abstract final class _PortableFastingCsv {
  static const _schema = 'bil.fasting.v1';
  static const _payloadKeys = {
    'schema',
    'startedAt',
    'targetHours',
    'recordedDay',
  };

  static ProgressHistoryInput decode(
    int row,
    String Function(String) cell,
    DateTime now,
  ) {
    ProgressHistoryInput skip(ProgressHistoryRowIssue issue) =>
        (row: row, value: null, issue: issue);
    final encoded = cell('note');
    if (encoded.isEmpty ||
        encoded.length > 512 ||
        [
          ...ProgressHistoryCsv.valueColumns,
          'weightLb',
          'measurementContext',
          'noteEncoding',
        ].any((column) => cell(column).isNotEmpty)) {
      return skip(ProgressHistoryRowIssue.invalid);
    }
    final Object? metadata;
    try {
      metadata = jsonDecode(encoded);
    } on FormatException {
      return skip(ProgressHistoryRowIssue.invalid);
    }
    if (metadata is! Map<String, dynamic> ||
        !metadata.keys.toSet().containsAll(_payloadKeys) ||
        metadata.length != _payloadKeys.length) {
      return skip(ProgressHistoryRowIssue.invalid);
    }
    if (metadata['schema'] != _schema) {
      return skip(ProgressHistoryRowIssue.unsupported);
    }
    final startText = metadata['startedAt'];
    final hours = metadata['targetHours'];
    final recordedDay = metadata['recordedDay'];
    if (startText is! String || hours is! int || recordedDay is! bool) {
      return skip(ProgressHistoryRowIssue.invalid);
    }
    final start = _instant(startText);
    final end = _instant(cell('date'));
    final day = cell('dayKey');
    if (start == null || end == null) {
      return skip(ProgressHistoryRowIssue.invalid);
    }
    final value = ProgressHistoryRecord(
      kind: ProgressHistoryKind.fasting,
      date: end,
      dayKey: day,
      values: const {},
      completedFast: FastingHistoryEntry(
        startedAt: start,
        endedAt: end,
        targetHours: hours,
        endedDayKey: recordedDay ? day : null,
      ),
    );
    return isValid(value, now)
        ? (row: row, value: value, issue: null)
        : skip(ProgressHistoryRowIssue.invalid);
  }

  static bool isValid(ProgressHistoryRecord record, DateTime now) {
    final fast = record.completedFast;
    return record.kind == ProgressHistoryKind.fasting &&
        fast != null &&
        record.date.isAtSameMomentAs(fast.endedAt) &&
        fast.startedAt.year >= 1900 &&
        fast.endedAt.isAfter(fast.startedAt) &&
        !fast.endedAt.isAfter(now) &&
        fast.targetHours >= 1 &&
        fast.targetHours <= 48 &&
        (fast.endedDayKey == null || fast.endedDayKey == record.dayKey) &&
        _dayMatchesInstant(record.dayKey, fast.endedAt);
  }

  static DateTime? _instant(String value) {
    if (!ProgressHistoryCsv._timestamp.hasMatch(value)) return null;
    return ProgressHistoryCsv._date(value)?.toUtc();
  }

  static bool _dayMatchesInstant(String day, DateTime end) {
    if (!ProgressHistoryCsv._calendar.hasMatch(day)) return false;
    final date = DateTime.tryParse('${day}T00:00:00Z');
    if (date == null || date.year < 1900 || _utcDay(date) != day) return false;
    // The recorded date can differ from the UTC date after travel. Accept
    // only a civil date possible for this instant at a real UTC offset.
    final first = _utcDay(end.subtract(const Duration(hours: 12)));
    final last = _utcDay(end.add(const Duration(hours: 14)));
    return day.compareTo(first) >= 0 && day.compareTo(last) <= 0;
  }

  static String _utcDay(DateTime value) =>
      value.toUtc().toIso8601String().split('T').first;

  static String key(FastingHistoryEntry entry) =>
      'fasting:${entry.startedAt.toUtc().toIso8601String()}';

  static String content(FastingHistoryEntry entry) => jsonEncode([
    entry.endedAt.toUtc().toIso8601String(),
    entry.targetHours,
    entry.endedDayKey,
  ]);

  static String metadata(FastingHistoryEntry entry) => jsonEncode({
    'schema': _schema,
    'startedAt': entry.startedAt.toUtc().toIso8601String(),
    'targetHours': entry.targetHours,
    'recordedDay': entry.endedDayKey != null,
  });
}
