import 'dart:convert';

import 'diary_day_policy.dart';

/// A new event's observed clock and the decision that assigned its diary day.
/// The admission policy can differ from the device's zone at confirmation.
final class DiaryDayEvidence {
  DiaryDayEvidence._({
    required this.dayKey,
    required this.eventInstant,
    required this.observedOffset,
    required this.source,
    required this.observedZoneId,
    required this.policyZoneId,
    required this.policyCutoffMinutes,
  }) {
    final parsedDay = DateTime.tryParse('${dayKey}T00:00:00Z');
    if (parsedDay == null ||
        parsedDay.toIso8601String().split('T').first != dayKey ||
        !eventInstant.isUtc ||
        observedOffset.inSeconds.abs() >= Duration.secondsPerDay ||
        source == DiaryDaySource.persisted ||
        !_zoneIsValid(observedZoneId) ||
        !_zoneIsValid(policyZoneId) ||
        (policyCutoffMinutes != null &&
            (policyCutoffMinutes! < 0 || policyCutoffMinutes! > 1439)) ||
        (const {
              DiaryDaySource.customCutoff,
              DiaryDaySource.recordedWake,
              DiaryDaySource.wakeFallback,
            }.contains(source) &&
            (policyZoneId == null || policyCutoffMinutes == null))) {
      throw const FormatException('Invalid diary day evidence');
    }
  }

  factory DiaryDayEvidence.capture(
    DiaryDayAssignment assignment, {
    DateTime? occurredAt,
    Duration? observedOffset,
    String? observedZoneId,
  }) => DiaryDayEvidence._(
    dayKey: assignment.dayKey,
    eventInstant: occurredAt?.toUtc() ?? assignment.eventInstant,
    observedOffset: observedOffset ?? assignment.observedOffset,
    source: assignment.source,
    observedZoneId: observedZoneId,
    policyZoneId: assignment.policyZoneId,
    policyCutoffMinutes: assignment.policyCutoffMinutes,
  );

  final String dayKey;
  final DateTime eventInstant;
  final Duration observedOffset;
  final DiaryDaySource source;
  final String? observedZoneId;
  final String? policyZoneId;
  final int? policyCutoffMinutes;

  static bool _zoneIsValid(String? value) =>
      value == null || _zoneName.hasMatch(value);
  static final _zoneName = RegExp(r'^[A-Za-z0-9_+/-]{1,96}$');

  String encode() => jsonEncode({
    'v': 1,
    'day': dayKey,
    'eventUtc': eventInstant.toIso8601String(),
    'offsetSeconds': observedOffset.inSeconds,
    'source': source.name,
    if (observedZoneId != null) 'observedZone': observedZoneId,
    if (policyZoneId != null) 'policyZone': policyZoneId,
    if (policyCutoffMinutes != null) 'policyCutoffMinutes': policyCutoffMinutes,
  });

  factory DiaryDayEvidence.decode(String encoded) {
    final data = jsonDecode(encoded);
    if (data is! Map<String, dynamic> ||
        data['v'] != 1 ||
        data['day'] is! String ||
        data['eventUtc'] is! String ||
        data['source'] is! String ||
        data['offsetSeconds'] is! int ||
        (data['observedZone'] != null && data['observedZone'] is! String) ||
        (data['policyZone'] != null && data['policyZone'] is! String) ||
        (data['policyCutoffMinutes'] != null &&
            data['policyCutoffMinutes'] is! int)) {
      throw const FormatException('Invalid diary day evidence');
    }
    final event = DateTime.tryParse(data['eventUtc'] as String);
    final source = DiaryDaySource.values
        .where((value) => value.name == data['source'])
        .firstOrNull;
    if (event == null || source == null) {
      throw const FormatException('Invalid diary day evidence');
    }
    return DiaryDayEvidence._(
      dayKey: data['day'] as String,
      eventInstant: event,
      observedOffset: Duration(seconds: data['offsetSeconds'] as int),
      source: source,
      observedZoneId: data['observedZone'] as String?,
      policyZoneId: data['policyZone'] as String?,
      policyCutoffMinutes: data['policyCutoffMinutes'] as int?,
    );
  }
}
