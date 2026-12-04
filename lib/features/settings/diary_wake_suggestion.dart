import 'package:timezone/timezone.dart' as tz;

import '../connected_health/connected_health_model.dart';
import '../daily_log/domain/diary_sleep_wake_history.dart';

/// Uses the current owner's already available sleep history. The result can
/// seed a draft cutoff when chosen by the user. It never changes a setting.
tz.TZDateTime? diaryWakeSuggestion({
  required ConnectedHealthSnapshot? snapshot,
  required tz.Location zone,
  required DateTime now,
}) {
  final times = diaryRecordedWakeTimes(
    snapshot: snapshot,
    now: now,
    windowDays: 7,
  );
  final latest = times.lastOrNull;
  return latest == null ? null : tz.TZDateTime.from(latest, zone);
}
