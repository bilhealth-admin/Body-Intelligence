import '../../connected_health/connected_health_model.dart';
import '../../wellness/presentation/sleep_insights_projection.dart';

final _explicitOffset = RegExp(r'(?:Z|[+-]\d{2}:?\d{2})$');

/// Reads verified, already available sleep history. A duration-only manual
/// entry and a planned sleep schedule cannot supply an observed wake time.
List<DateTime> diaryRecordedWakeTimes({
  required ConnectedHealthSnapshot? snapshot,
  required DateTime now,
  int windowDays = 30,
}) {
  final history = projectSleepInsights(
    native: snapshot,
    manualRows: const [],
    now: now,
    windowDays: windowDays,
  );
  final wakes = <DateTime>[];
  for (final night in history.nights) {
    final value = night.nativeSignal?.attributes['endedAt'];
    if (value is! String || !_explicitOffset.hasMatch(value)) continue;
    final end = DateTime.tryParse(value);
    if (end == null ||
        end.isAfter(now) ||
        now.difference(end).inDays >= windowDays) {
      continue;
    }
    wakes.add(end.toUtc());
  }
  return wakes..sort();
}
