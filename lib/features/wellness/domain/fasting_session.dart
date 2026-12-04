import 'dart:convert';

/// Anchored to instants so elapsed time survives restart, backgrounding, and
/// timezone changes without relying on an in-memory ticking counter.
class FastingSession {
  const FastingSession({required this.startedAt, required this.targetHours});
  final DateTime startedAt;
  final int targetHours;

  DateTime get targetReachedAt => startedAt.add(Duration(hours: targetHours));

  /// Returns the one-shot notification instant only while it is still useful.
  /// A scheduler must not roll a missed fasting target into the next day.
  DateTime? targetNotificationAt(DateTime now) =>
      targetReachedAt.toUtc().isAfter(now.toUtc()) ? targetReachedAt : null;
  Duration elapsedAt(DateTime now) {
    final value = now.toUtc().difference(startedAt.toUtc());
    return value.isNegative ? Duration.zero : value;
  }

  double progressAt(DateTime now) =>
      (elapsedAt(now).inMilliseconds /
              Duration(hours: targetHours).inMilliseconds)
          .clamp(0.0, 1.0);

  Map<String, Object> toJson() => {
    'startedAtUtc': startedAt.toUtc().toIso8601String(),
    'targetHours': targetHours,
  };

  static FastingSession? tryParse(String? encoded, {DateTime? now}) {
    if (encoded == null || encoded.isEmpty) return null;
    try {
      final value = jsonDecode(encoded) as Map<String, dynamic>;
      final hours = value['targetHours'] as int;
      if (hours < 1 || hours > 48) return null;
      final startedAt = DateTime.parse(value['startedAtUtc'] as String);
      if (startedAt.toUtc().isAfter((now ?? DateTime.now()).toUtc())) {
        return null;
      }
      return FastingSession(startedAt: startedAt, targetHours: hours);
    } on Object {
      return null;
    }
  }
}

class FastingHistoryEntry {
  const FastingHistoryEntry({
    required this.startedAt,
    required this.endedAt,
    required this.targetHours,
    this.endedDayKey,
    this.historyOccurrenceId,
  });
  final DateTime startedAt;
  final DateTime endedAt;
  final int targetHours;

  /// Local diary day when the fast ended. UTC instants remain authoritative for
  /// elapsed time; this preserves the user's event-day bucket after travel.
  final String? endedDayKey;

  /// Local import occurrence used for exact undo. It is never portable.
  final String? historyOccurrenceId;
  static const historyOccurrenceKey = 'bilHistoryOccurrenceId';
  static final _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  Duration get duration {
    final value = endedAt.toUtc().difference(startedAt.toUtc());
    return value.isNegative ? Duration.zero : value;
  }

  bool get reachedTarget => duration >= Duration(hours: targetHours);
  Map<String, Object> toJson() => {
    'startedAtUtc': startedAt.toUtc().toIso8601String(),
    'endedAtUtc': endedAt.toUtc().toIso8601String(),
    'targetHours': targetHours,
    'endedDayKey': ?endedDayKey,
    historyOccurrenceKey: ?historyOccurrenceId,
  };

  static FastingHistoryEntry? fromJson(Map<String, dynamic> value) {
    try {
      final start = DateTime.parse(value['startedAtUtc'] as String);
      final end = DateTime.parse(value['endedAtUtc'] as String);
      final hours = value['targetHours'] as int;
      if (hours < 1 || hours > 48 || !end.toUtc().isAfter(start.toUtc())) {
        return null;
      }
      final occurrence = value[historyOccurrenceKey];
      return FastingHistoryEntry(
        startedAt: start,
        endedAt: end,
        targetHours: hours,
        endedDayKey: _parseDayKey(value['endedDayKey']),
        historyOccurrenceId:
            occurrence is String && _uuidV4.hasMatch(occurrence)
            ? occurrence
            : null,
      );
    } on Object {
      return null;
    }
  }

  static String? _parseDayKey(Object? value) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return null;
    }
    final date = DateTime.tryParse(value);
    if (date == null || date.toIso8601String().substring(0, 10) != value) {
      return null;
    }
    return value;
  }
}

abstract final class FastingHistoryCodec {
  static const retainedLimit = 100;

  static String encode(Iterable<FastingHistoryEntry> entries) =>
      jsonEncode(entries.map((entry) => entry.toJson()).toList());
  static List<FastingHistoryEntry> decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return const [];
    try {
      return (jsonDecode(encoded) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(FastingHistoryEntry.fromJson)
          .whereType<FastingHistoryEntry>()
          .toList(growable: false);
    } on Object {
      return const [];
    }
  }

  static List<FastingHistoryEntry> prepend(
    FastingHistoryEntry entry,
    List<FastingHistoryEntry> history, {
    int limit = retainedLimit,
  }) => [entry, ...history].take(limit).toList(growable: false);
}
