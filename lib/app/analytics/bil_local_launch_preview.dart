import 'bil_launch_event.dart';
import 'bil_launch_first_use_metrics.dart';

/// Owner-scoped in-memory measurement for one app process. Consent and events
/// are erased together, with no storage, provider, or advertising dependency.
final class BilLocalLaunchPreview {
  BilLocalLaunchPreview({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _events = <BilLaunchEvent>[];
  bool _enabled = false;
  Object? _visit;
  Object? _firstVisit;
  DateTime? _openedAt;
  final _recordedReturnOffsets = <int>{};
  bool _firstMealRecorded = false;

  bool get enabled => _enabled;

  void setEnabled(bool enabled) {
    if (_enabled == enabled) return;
    _enabled = enabled;
    _events.clear();
    _visit = null;
    _firstVisit = null;
    _openedAt = null;
    _recordedReturnOffsets.clear();
    _firstMealRecorded = false;
  }

  void qualifiedForegroundVisit() {
    if (!_enabled) return;
    _visit = Object();
    if (_firstVisit != null) return;
    _firstVisit = _visit;
    final openedAt = _now().toUtc();
    _openedAt = openedAt;
    _add(BilLaunchEventName.firstDayOpened, openedAt);
  }

  /// Captures the current visit before a native user-confirmed save. The caller
  /// invokes the returned callback solely after its outer transaction succeeds.
  bool Function()? expectMealCommit() {
    final visit = _visit;
    final openedAt = _openedAt;
    if (!_enabled || visit == null || openedAt == null) return null;
    var pending = true;
    return () {
      if (!pending) return false;
      pending = false;
      if (!_enabled || !identical(visit, _visit)) return false;
      final committedAt = _now().toUtc();
      if (committedAt.isBefore(openedAt)) return false;
      var changed = false;
      if (!_firstMealRecorded) {
        _firstMealRecorded = true;
        _add(BilLaunchEventName.firstMealCommitted, committedAt);
        changed = true;
      }
      if (!identical(visit, _firstVisit)) {
        final dayZero = DateTime.utc(
          openedAt.year,
          openedAt.month,
          openedAt.day,
        );
        final day = DateTime.utc(
          committedAt.year,
          committedAt.month,
          committedAt.day,
        );
        final offset = day.difference(dayZero).inDays;
        if ((offset == 7 || offset == 30) &&
            _recordedReturnOffsets.add(offset)) {
          _add(BilLaunchEventName.returnVisitMealCommitted, committedAt);
          changed = true;
        }
      }
      return changed;
    };
  }

  BilFirstUseMetrics? get metrics => _enabled
      ? BilFirstUseMetrics.fromConsentedTraces([
          _events,
        ], asOfUtc: _now().toUtc())
      : null;

  void _add(BilLaunchEventName name, DateTime at) {
    _events.add(BilLaunchEvent(name: name, occurredAt: at));
  }
}
