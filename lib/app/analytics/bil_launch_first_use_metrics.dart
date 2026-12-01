import 'bil_launch_event.dart';

/// Aggregate counters for an already consent-filtered first-use cohort.
final class BilFirstUseMetrics {
  const BilFirstUseMetrics._({
    required this.firstDayOpened,
    required this.completed24HourWindows,
    required this.firstMealWithin24Hours,
    required this.completedDay7Windows,
    required this.returnedAndLoggedDay7,
    required this.completedDay30Windows,
    required this.returnedAndLoggedDay30,
  });

  final int firstDayOpened;
  final int completed24HourWindows;
  final int firstMealWithin24Hours;

  /// Each day has its own denominator of activated, fully observed traces.
  final int completedDay7Windows;
  final int returnedAndLoggedDay7;
  final int completedDay30Windows;
  final int returnedAndLoggedDay30;

  /// Each trace must belong to a distinct, consented participant and contain
  /// their first-use and subsequent return events. The caller supplies the
  /// consent-filtered cohort and excludes ineligible participants. No
  /// participant or visit identifier is written to, or expected in, an event.
  ///
  /// The 24-hour window is [first qualified open, first open + 24 hours).
  /// A first meal within that window qualifies the trace for retention.
  /// D0 is the first open's UTC calendar date. D7 and D30 each cover one day
  /// from midnight UTC at D0 + 7 or + 30 through the following midnight,
  /// exclusive. A window enters its denominator once its end is reached.
  factory BilFirstUseMetrics.fromConsentedTraces(
    Iterable<Iterable<BilLaunchEvent>> traces, {
    required DateTime asOfUtc,
  }) {
    if (!asOfUtc.isUtc) {
      throw ArgumentError.value(asOfUtc, 'asOfUtc', 'Must be UTC');
    }

    var opened = 0;
    var mature = 0;
    var logged = 0;
    var completedDay7 = 0;
    var returnedDay7 = 0;
    var completedDay30 = 0;
    var returnedDay30 = 0;

    for (final trace in traces) {
      DateTime? firstOpen;
      DateTime? firstCommittedMeal;
      final returnMealDays = <DateTime>{};
      for (final event in trace) {
        final occurredAt = event.occurredAt;
        if (!event.privacySafe || occurredAt.isAfter(asOfUtc)) continue;

        if (event.name == BilLaunchEventName.firstDayOpened) {
          firstOpen = _earlier(firstOpen, occurredAt);
        } else if (event.name == BilLaunchEventName.firstMealCommitted) {
          firstCommittedMeal = _earlier(firstCommittedMeal, occurredAt);
        } else if (event.name == BilLaunchEventName.returnVisitMealCommitted) {
          returnMealDays.add(_utcDay(occurredAt));
        }
      }

      if (firstOpen == null) continue;
      opened++;
      final deadline = firstOpen.add(const Duration(hours: 24));
      if (asOfUtc.isBefore(deadline)) continue;

      mature++;
      if (firstCommittedMeal == null ||
          firstCommittedMeal.isBefore(firstOpen) ||
          !firstCommittedMeal.isBefore(deadline)) {
        continue;
      }
      logged++;

      final firstDay = _utcDay(firstOpen);
      final day7 = firstDay.add(const Duration(days: 7));
      final day30 = firstDay.add(const Duration(days: 30));
      if (!asOfUtc.isBefore(day7.add(const Duration(days: 1)))) {
        completedDay7++;
        if (returnMealDays.contains(day7)) returnedDay7++;
      }
      if (!asOfUtc.isBefore(day30.add(const Duration(days: 1)))) {
        completedDay30++;
        if (returnMealDays.contains(day30)) returnedDay30++;
      }
    }

    return BilFirstUseMetrics._(
      firstDayOpened: opened,
      completed24HourWindows: mature,
      firstMealWithin24Hours: logged,
      completedDay7Windows: completedDay7,
      returnedAndLoggedDay7: returnedDay7,
      completedDay30Windows: completedDay30,
      returnedAndLoggedDay30: returnedDay30,
    );
  }

  static DateTime _earlier(DateTime? a, DateTime b) {
    return a == null || b.isBefore(a) ? b : a;
  }

  static DateTime _utcDay(DateTime time) =>
      DateTime.utc(time.year, time.month, time.day);
}
