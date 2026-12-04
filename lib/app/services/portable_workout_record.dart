import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A saved occurrence, not an exercise definition or a verified device session.
/// The bounded original JSON is retained, including per-set lists when present.
/// Missing event time stays unknown; [dayKey] is the separately assigned diary day.
final class PortableWorkoutRecord {
  PortableWorkoutRecord._({
    required this.occurrenceId,
    required this.dayKey,
    required this.payloadJson,
    required this.name,
    required this.recordedAt,
    required this.canonicalPayload,
  });

  static const csvSchema = 'bil-workout-record-v1';
  static const storedSchema = 'bil.progress.workout.portable.v1';
  static const storedSource = 'bil_csv';
  static const columns = [
    'workoutSchema',
    'occurrenceId',
    'dayKey',
    'recordedAtUtc',
    'payloadJson',
  ];
  static const maxPayloadBytes = 32768;
  static final _identity = RegExp(r'^[a-f0-9]{64}$');
  static final _day = RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})$');
  static final _instant = RegExp(
    r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]{1,6})?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])$',
  );

  final String occurrenceId;
  final String dayKey;
  final String payloadJson;
  final String name;
  final DateTime? recordedAt;
  final String canonicalPayload;

  String get key => 'workout:portable:$dayKey:$occurrenceId';
  String get content => jsonEncode([dayKey, canonicalPayload]);

  Map<String, Object?> get cells => {
    'workoutSchema': csvSchema,
    'occurrenceId': occurrenceId,
    'dayKey': dayKey,
    'recordedAtUtc': recordedAt?.toUtc().toIso8601String(),
    'payloadJson': payloadJson,
  };

  factory PortableWorkoutRecord.decode({
    required String occurrenceId,
    required String dayKey,
    required String payloadJson,
  }) {
    final day = _day.firstMatch(dayKey);
    if (!_identity.hasMatch(occurrenceId) || day == null) {
      throw const FormatException('workout_identity');
    }
    final year = int.parse(day[1]!);
    final month = int.parse(day[2]!);
    final date = int.parse(day[3]!);
    final civil = DateTime.utc(year, month, date);
    if (civil.year != year ||
        civil.month != month ||
        civil.day != date ||
        utf8.encode(payloadJson).length > maxPayloadBytes) {
      throw const FormatException('workout_payload');
    }
    final payload = jsonDecode(payloadJson);
    if (payload is! Map<String, Object?> || !_bounded(payload)) {
      throw const FormatException('workout_payload');
    }
    final label = payload['title'] ?? payload['name'];
    if (label is! String ||
        label.trim().isEmpty ||
        label.length > 200 ||
        isDeviceRecord(payload) ||
        payload['schema'] == storedSchema) {
      throw const FormatException('workout_payload');
    }
    final rawTime = payload['recordedAt'];
    DateTime? recordedAt;
    if (rawTime != null) {
      if (rawTime is! String || !_instant.hasMatch(rawTime)) {
        throw const FormatException('workout_time');
      }
      recordedAt = DateTime.tryParse(rawTime);
      if (recordedAt == null) throw const FormatException('workout_time');
      // DateTime.parse normalizes impossible dates. Never silently repair one.
      final calendar = _day.firstMatch(rawTime.substring(0, 10))!;
      final localDay = DateTime.utc(
        int.parse(calendar[1]!),
        int.parse(calendar[2]!),
        int.parse(calendar[3]!),
      );
      if (localDay.month != int.parse(calendar[2]!) ||
          localDay.day != int.parse(calendar[3]!)) {
        throw const FormatException('workout_time');
      }
    }
    return PortableWorkoutRecord._(
      occurrenceId: occurrenceId,
      dayKey: dayKey,
      payloadJson: payloadJson,
      name: label.trim(),
      recordedAt: recordedAt,
      canonicalPayload: jsonEncode(_canonical(payload)),
    );
  }

  /// Imported evidence is wrapped rather than replayed as a native/library
  /// authority. Existing readers can show its name and true event time.
  Map<String, Object?> storedFields() => {
    'schema': storedSchema,
    'source': storedSource,
    'occurrenceId': occurrenceId,
    'dayKey': dayKey,
    'name': name,
    if (recordedAt != null) 'recordedAt': recordedAt!.toUtc().toIso8601String(),
    'payloadJson': payloadJson,
  };

  static PortableWorkoutRecord? readStored(Map<String, Object?> value) {
    if (value['schema'] != storedSchema || value['source'] != storedSource) {
      return null;
    }
    try {
      final record = PortableWorkoutRecord.decode(
        occurrenceId: value['occurrenceId'] as String,
        dayKey: value['dayKey'] as String,
        payloadJson: value['payloadJson'] as String,
      );
      if (value['name'] != record.name ||
          value['recordedAt'] != record.recordedAt?.toUtc().toIso8601String()) {
        return null;
      }
      return record;
    } on Object {
      return null;
    }
  }

  static List<PortableWorkoutRecord> fromNotes({
    required String dailyLogUuid,
    required String dayKey,
    required String? notes,
  }) {
    final result = <PortableWorkoutRecord>[];
    final occurrences = <String, int>{};
    for (final line in const LineSplitter().convert(notes ?? '')) {
      try {
        final decoded = jsonDecode(line.trim());
        if (decoded is! Map<String, Object?>) continue;
        if (decoded['schema'] == storedSchema) {
          final record = readStored(decoded);
          if (record != null && record.dayKey == dayKey) result.add(record);
          continue;
        }
        // Undo bookkeeping belongs to its original import, not workout data.
        final payload = Map<String, Object?>.of(decoded)
          ..remove('insertedSeparator')
          ..remove('originallyNull');
        final fingerprint = jsonEncode([
          dailyLogUuid, payload['kind'], payload['id'], payload['recordedAt'],
          // Older occurrences have no time/id. Their exact payload is the only
          // evidence available; never invent midnight as the event instant.
          if (payload['recordedAt'] == null) _canonical(payload),
        ]);
        final ordinal = occurrences.update(
          fingerprint,
          (value) => value + 1,
          ifAbsent: () => 0,
        );
        final id = sha256
            .convert(utf8.encode('$fingerprint:$ordinal'))
            .toString();
        result.add(
          PortableWorkoutRecord.decode(
            occurrenceId: id,
            dayKey: dayKey,
            payloadJson: jsonEncode(payload),
          ),
        );
      } on Object {
        // Manual notes, malformed/unknown native records remain in the legacy
        // export; they never acquire an invented workout identity here.
      }
    }
    return List.unmodifiable(result);
  }

  static bool isDeviceRecord(Map<String, Object?> value) {
    final source = '${value['source'] ?? ''} ${value['kind'] ?? ''}'
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z]'), '');
    return const [
          'healthkit',
          'applehealth',
          'healthconnect',
          'connectedhealth',
          'calorieadjustment',
          'stepcount',
        ].any(source.contains) ||
        const [
          'nativeId',
          'sourceBundleId',
          'sourcePackageName',
          'deviceId',
          'steps',
          'calorieAdjustment',
        ].any(value.containsKey);
  }

  static bool _bounded(Object? value, [int depth = 0]) {
    if (depth > 8) return false;
    if (value == null || value is bool) return true;
    if (value is String) return value.length <= 4096;
    if (value is num) return value.isFinite;
    if (value is List) {
      return value.length <= 256 &&
          value.every((item) => _bounded(item, depth + 1));
    }
    if (value is Map<String, Object?>) {
      return value.length <= 64 &&
          value.entries.every(
            (entry) =>
                entry.key.length <= 128 && _bounded(entry.value, depth + 1),
          );
    }
    return false;
  }

  static Object? _canonical(Object? value) {
    if (value is Map<String, Object?>) {
      final keys = value.keys.toList()..sort();
      return {for (final key in keys) key: _canonical(value[key])};
    }
    if (value is List) return value.map(_canonical).toList();
    return value;
  }
}
