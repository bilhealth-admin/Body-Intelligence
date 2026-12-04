import 'dart:convert';

import 'package:timezone/timezone.dart' as tz;

enum DiaryDaySource {
  deviceCalendar,
  customCutoff,
  recordedWake,
  wakeFallback,
  explicitSelection,
  persisted,
}

/// Captures a resolved date independently of the recorded event time.
///
/// Persist [dayKey] with the entry. Later policy or zone changes affect new
/// assignments only. [civilDate] is a date-only carrier in UTC and must not be
/// converted to another zone.
final class DiaryDayAssignment {
  const DiaryDayAssignment({
    required this.dayKey,
    required this.civilDate,
    required this.eventInstant,
    required this.observedOffset,
    required this.dayStartInstant,
    required this.nextBoundaryInstant,
    required this.source,
    this.policyZoneId,
    this.policyCutoffMinutes,
  });

  final String dayKey;
  final DateTime civilDate;
  final DateTime eventInstant;
  final Duration observedOffset;
  final DateTime dayStartInstant;
  final DateTime nextBoundaryInstant;
  final DiaryDaySource source;
  final String? policyZoneId;
  final int? policyCutoffMinutes;

  /// Adapts civil fields for existing local calendar widgets.
  DateTime get localDisplayDate =>
      DateTime(civilDate.year, civilDate.month, civilDate.day, 12);
}

final class DiaryDayPolicy {
  const DiaryDayPolicy.calendar()
    : zoneId = null,
      cutoffMinutes = 0,
      followsRecordedWake = false,
      _wakeByDay = const {},
      _zone = null;

  DiaryDayPolicy._(
    this.zoneId,
    this.cutoffMinutes,
    this._zone,
    this.followsRecordedWake, [
    this._wakeByDay = const {},
  ]);

  factory DiaryDayPolicy.custom({
    required String zoneId,
    required int cutoffMinutes,
    bool followsRecordedWake = false,
    tz.Location Function(String)? locationForId,
  }) {
    RangeError.checkValueInInterval(cutoffMinutes, 0, 1439, 'cutoffMinutes');
    if (zoneId.isEmpty || zoneId != zoneId.trim()) {
      throw ArgumentError.value(zoneId, 'zoneId');
    }
    return DiaryDayPolicy._(
      zoneId,
      cutoffMinutes,
      (locationForId ?? tz.getLocation)(zoneId),
      followsRecordedWake,
    );
  }

  static const _preferenceVersion = 1;
  static final _canonicalDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  final String? zoneId;
  final int cutoffMinutes;
  final bool followsRecordedWake;
  final tz.Location? _zone;
  final Map<String, DateTime> _wakeByDay;

  bool get usesDeviceCalendar => _zone == null;

  /// A missing preference preserves the historical device-calendar behavior.
  /// An unsupported or corrupt value must surface as an error to its caller.
  static DiaryDayPolicy decode(
    String? stored, {
    tz.Location Function(String)? locationForId,
  }) {
    if (stored == null) return const DiaryDayPolicy.calendar();
    final decoded = jsonDecode(stored);
    if (decoded is! Map<String, Object?> ||
        decoded['version'] != _preferenceVersion) {
      throw const FormatException('Unsupported diary day policy');
    }
    if (decoded['mode'] == 'deviceCalendar') {
      return const DiaryDayPolicy.calendar();
    }
    final zoneId = decoded['zoneId'];
    final cutoff = decoded['cutoffMinutes'];
    final mode = decoded['mode'];
    if ((mode != 'customCutoff' && mode != 'recordedWake') ||
        zoneId is! String ||
        cutoff is! int) {
      throw const FormatException('Invalid diary day policy');
    }
    return DiaryDayPolicy.custom(
      zoneId: zoneId,
      cutoffMinutes: cutoff,
      followsRecordedWake: mode == 'recordedWake',
      locationForId: locationForId,
    );
  }

  String encode() => jsonEncode({
    'version': _preferenceVersion,
    'mode': usesDeviceCalendar
        ? 'deviceCalendar'
        : (followsRecordedWake ? 'recordedWake' : 'customCutoff'),
    if (!usesDeviceCalendar) 'zoneId': zoneId,
    if (!usesDeviceCalendar) 'cutoffMinutes': cutoffMinutes,
  });

  /// Augments the policy with the current owner's verified observations.
  /// These times are transient and are never included in the saved setting.
  DiaryDayPolicy withObservedWakeTimes(Iterable<DateTime> times) {
    final zone = _zone;
    if (zone == null || !followsRecordedWake) return this;
    final wakeByDay = <String, DateTime>{};
    for (final time in times) {
      final instant = time.toUtc();
      final day = _dateKey(tz.TZDateTime.from(instant, zone));
      // Resolve any remaining same-day observations deterministically.
      final previous = wakeByDay[day];
      if (previous == null || instant.isAfter(previous)) {
        wakeByDay[day] = instant;
      }
    }
    return DiaryDayPolicy._(
      zoneId,
      cutoffMinutes,
      zone,
      followsRecordedWake,
      Map.unmodifiable(wakeByDay),
    );
  }

  DiaryDayAssignment resolve({
    required DateTime occurredAt,
    DateTime? selectedDate,
    String? persistedDayKey,
    Duration? observedOffset,
  }) {
    final instant = DateTime.fromMicrosecondsSinceEpoch(
      occurredAt.microsecondsSinceEpoch,
      isUtc: true,
    );
    final zone = _zone;
    final projectedEvent = zone == null
        ? instant.toLocal()
        : tz.TZDateTime.from(instant, zone);
    final DateTime day;
    final DiaryDaySource source;
    if (persistedDayKey != null) {
      day = _parseDate(persistedDayKey);
      source = DiaryDaySource.persisted;
    } else if (selectedDate != null) {
      day = _civilDate(selectedDate);
      source = DiaryDaySource.explicitSelection;
    } else if (zone == null) {
      day = _civilDate(projectedEvent);
      source = DiaryDaySource.deviceCalendar;
    } else {
      var resolvedDay = _civilDate(projectedEvent);
      while (instant.isBefore(_boundary(resolvedDay))) {
        resolvedDay = _shiftDate(resolvedDay, -1);
      }
      day = resolvedDay;
      source = !followsRecordedWake
          ? DiaryDaySource.customCutoff
          : _wakeByDay.containsKey(_dateKey(day)) ||
                _wakeByDay.containsKey(_dateKey(_shiftDate(day, 1)))
          ? DiaryDaySource.recordedWake
          : DiaryDaySource.wakeFallback;
    }
    return DiaryDayAssignment(
      dayKey: _dateKey(day),
      civilDate: day,
      eventInstant: instant,
      observedOffset: observedOffset ?? occurredAt.timeZoneOffset,
      dayStartInstant: _boundary(day),
      nextBoundaryInstant: _boundary(_shiftDate(day, 1)),
      source: source,
      policyZoneId: zoneId,
      policyCutoffMinutes: source == DiaryDaySource.persisted
          ? null
          : cutoffMinutes,
    );
  }

  DateTime _boundary(DateTime date) {
    final zone = _zone;
    if (zone == null) {
      return DateTime(date.year, date.month, date.day).toUtc();
    }

    final wake = _wakeByDay[_dateKey(date)];
    if (wake != null) return wake;

    final wall = DateTime.utc(
      date.year,
      date.month,
      date.day,
      cutoffMinutes ~/ 60,
      cutoffMinutes % 60,
    ).millisecondsSinceEpoch;
    const searchSpan = Duration(days: 2);
    var segmentStart = wall - searchSpan.inMilliseconds;
    final searchEnd = wall + searchSpan.inMilliseconds;
    while (segmentStart < searchEnd) {
      final segment = zone.lookupTimeZone(segmentStart);
      final offset = segment.timeZone.offset.inMilliseconds;
      final exact = wall - offset;
      if (exact >= segmentStart && exact < segment.end) {
        // In a fold, walking forward in UTC chooses the first occurrence.
        return DateTime.fromMillisecondsSinceEpoch(exact, isUtc: true);
      }
      if (exact < segmentStart) {
        // The requested wall time fell inside a gap. Start at the first valid
        // instant afterward, without advancing the requested clock by an hour.
        final boundary = DateTime.fromMillisecondsSinceEpoch(
          segmentStart,
          isUtc: true,
        );
        final civilBoundary = _civilDate(tz.TZDateTime.from(boundary, zone));
        if (civilBoundary.isAfter(date)) {
          // A skipped civil date has no distinct interval (for example Apia).
          return _boundary(civilBoundary);
        }
        return boundary;
      }
      segmentStart = segment.end;
    }
    throw StateError('No calendar boundary found for requested diary date');
  }

  static DateTime _civilDate(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  static DateTime _shiftDate(DateTime date, int days) =>
      DateTime.utc(date.year, date.month, date.day + days);

  static String _dateKey(DateTime date) =>
      date.toIso8601String().split('T').first;

  static DateTime _parseDate(String value) {
    final date = _canonicalDate.hasMatch(value)
        ? DateTime.tryParse(value)
        : null;
    if (date == null || _dateKey(_civilDate(date)) != value) {
      throw const FormatException('Invalid persisted diary day key');
    }
    return _civilDate(date);
  }
}
