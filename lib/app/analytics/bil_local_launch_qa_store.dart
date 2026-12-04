import 'dart:convert';

import '../../data/repositories/preferences_repository.dart';
import 'bil_launch_event.dart';
import 'bil_launch_qa_trace_codec.dart';

/// The repository is already scoped to one local account database. This key
/// is outside the profile, goal, and nutrition backup allowlists.
final class BilLocalLaunchQaStore {
  BilLocalLaunchQaStore(this._preferences);

  static const storageKey = 'bil.analytics.qa.trace.v1';
  final PreferencesRepository _preferences;
  String? _snapshot;
  bool _loaded = false;

  /// Only a valid row written through the explicit QA opt-in restores consent.
  Future<List<BilLaunchEvent>?> read() async {
    final snapshot = await _preferences.get(storageKey);
    _snapshot = snapshot;
    _loaded = true;
    if (snapshot == null) return null;
    try {
      return BilLaunchQaTraceCodec.decode(jsonDecode(snapshot));
    } on FormatException {
      return null;
    }
  }

  /// Null withdraws consent and erases the entire trace atomically. A stale
  /// writer cannot recreate it after another visit has cleared or replaced it.
  Future<void> replace(
    List<BilLaunchEvent>? events, {
    required bool Function() isCurrent,
  }) async {
    if (!_loaded) throw StateError('qa_trace_not_loaded');
    final raw = events == null
        ? null
        : jsonEncode(BilLaunchQaTraceCodec.encode(events));
    final replaced = await _preferences.mutateIfUnchanged(
      expected: {storageKey: _snapshot},
      set: {storageKey: ?raw},
      remove: [if (raw == null) storageKey],
      isCurrent: isCurrent,
    );
    if (!replaced) throw StateError('qa_trace_changed');
    _snapshot = raw;
  }
}
