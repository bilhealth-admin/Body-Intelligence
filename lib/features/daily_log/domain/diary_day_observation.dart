import 'package:flutter_timezone/flutter_timezone.dart';

import 'diary_day_evidence.dart';
import 'diary_day_policy.dart';

/// Records the device clock separately from the admitted diary day. The
/// identifier is optional so a stalled platform plugin cannot hold a save.
Future<DiaryDayEvidence> captureLocalDiaryDayEvidence(
  DiaryDayAssignment assignment, {
  required DateTime occurredAt,
}) async {
  final instant = occurredAt.toUtc();
  final offset = instant.toLocal().timeZoneOffset;
  String? observedZoneId;
  try {
    final zone = (await FlutterTimezone.getLocalTimezone().timeout(
      const Duration(milliseconds: 500),
    )).identifier;
    if (instant.toLocal().timeZoneOffset == offset &&
        RegExp(r'^[A-Za-z0-9_+/-]{1,96}$').hasMatch(zone)) {
      observedZoneId = zone;
    }
  } on Object {
    // Keep the observed offset if the platform identifier is unavailable.
  }
  return DiaryDayEvidence.capture(
    assignment,
    occurredAt: occurredAt,
    observedOffset: offset,
    observedZoneId: observedZoneId,
  );
}
