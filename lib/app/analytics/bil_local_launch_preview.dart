import 'bil_launch_event.dart';
import 'bil_launch_first_use_metrics.dart';

/// Owner-scoped measurement session. The reducer and foreground tickets have
/// no storage, advertising, or analytics-provider dependency.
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
  List<BilLaunchEvent> get traceSnapshot => List.unmodifiable(_events);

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

  /// Restores only a consented, validated trace from the same owner's store.
  /// A prior app process never contributes its foreground visit ticket.
  void restoreConsentedTrace(List<BilLaunchEvent> events) {
    setEnabled(false);
    setEnabled(true);
    if (events.isEmpty) return;
    _events.addAll(events);
    _openedAt = events.first.occurredAt;
    _firstVisit = Object();
    _firstMealRecorded = events.length > 1;
    for (final event in events.skip(2)) {
      _recordedReturnOffsets.add(_offset(_openedAt!, event.occurredAt));
    }
  }

  bool qualifiedForegroundVisit() {
    if (!_enabled) return false;
    _visit = Object();
    if (_firstVisit != null) return false;
    _firstVisit = _visit;
    final openedAt = _now().toUtc();
    _openedAt = openedAt;
    _add(BilLaunchEventName.firstDayOpened, openedAt);
    return true;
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
      if (committedAt.isBefore(_events.last.occurredAt)) return false;
      var changed = false;
      if (!_firstMealRecorded) {
        _firstMealRecorded = true;
        _add(BilLaunchEventName.firstMealCommitted, committedAt);
        changed = true;
      }
      if (!identical(visit, _firstVisit)) {
        final offset = _offset(openedAt, committedAt);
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

  static int _offset(DateTime openedAt, DateTime committedAt) {
    DateTime day(DateTime at) => DateTime.utc(at.year, at.month, at.day);
    return day(committedAt).difference(day(openedAt)).inDays;
  }
}
