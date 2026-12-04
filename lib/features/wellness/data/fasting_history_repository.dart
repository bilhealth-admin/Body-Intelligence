import 'dart:convert';

import '../../../data/repositories/preferences_repository.dart';
import '../domain/fasting_session.dart';

/// One immutable preference revision. Occurrence identity includes this exact
/// snapshot, not just timestamps (legacy records have no persistent ID).
final class FastingHistorySnapshot {
  FastingHistorySnapshot._(this._owner, this.encoded, this.lastMinutes) {
    try {
      final value = encoded == null ? <Object?>[] : jsonDecode(encoded!);
      if (value is List) {
        _rows = List<Object?>.of(value);
        readable = true;
      }
    } on Object {
      // Unreadable history must never be silently replaced by a write.
    }
  }
  final FastingHistoryRepository _owner;
  final String? encoded, lastMinutes;
  List<Object?> _rows = const [];
  bool readable = false;

  List<FastingHistoryRecord> get records {
    final result = <FastingHistoryRecord>[];
    for (var index = 0; index < _rows.length; index++) {
      final value = _rows[index];
      if (value is! Map<String, dynamic>) continue;
      final entry = FastingHistoryEntry.fromJson(value);
      if (entry != null) result.add(FastingHistoryRecord._(this, index, entry));
    }
    return List.unmodifiable(result);
  }
}

final class FastingHistoryRecord {
  FastingHistoryRecord._(this.snapshot, this.occurrence, this.entry);
  final FastingHistorySnapshot snapshot;
  final int occurrence;
  final FastingHistoryEntry entry;
}

/// History and its last-duration summary commit together. History corrections
/// leave the active timer alone. Ending it commits the completed row and
/// retirement of the exact active session in the same transaction.
class FastingHistoryRepository {
  FastingHistoryRepository(this.preferences);
  final PreferencesRepository preferences;
  static const historyKey = 'wellness_fasting_history_v1';
  static const lastMinutesKey = 'wellness_fasting_last_minutes';
  static const _activeKey = 'wellness_fasting_session_v2';
  static const _legacyStartKey = 'wellness_fasting_started_at';
  static const _targetKey = 'wellness_fasting_target_hours';
  static const _historyKeys = [historyKey, lastMinutesKey];
  static const _endingKeys = [
    ..._historyKeys,
    _activeKey,
    _legacyStartKey,
    _targetKey,
  ];

  Stream<FastingHistorySnapshot> watch() => preferences
      .watchSnapshot(_historyKeys)
      .map(
        (values) => FastingHistorySnapshot._(
          this,
          values[historyKey],
          values[lastMinutesKey],
        ),
      );

  Future<FastingHistorySnapshot> read({bool Function()? isCurrent}) async {
    void check() {
      if (isCurrent?.call() == false) throw StateError('fasting_owner_changed');
    }

    check();
    final values = await preferences.watchSnapshot(_historyKeys).first;
    check();
    return FastingHistorySnapshot._(
      this,
      values[historyKey],
      values[lastMinutesKey],
    );
  }

  bool owns(FastingHistoryRecord record) =>
      identical(record.snapshot._owner, this);

  Future<FastingHistorySnapshot?> delete(
    FastingHistoryRecord record, {
    required bool Function() isCurrent,
  }) async {
    final before = _writableRecord(record, isCurrent);
    final rows = List<Object?>.of(before._rows)..removeAt(record.occurrence);
    return _writeHistory(
      rows,
      expected: {
        historyKey: before.encoded,
        lastMinutesKey: before.lastMinutes,
      },
      isCurrent: isCurrent,
    );
  }

  Future<FastingHistorySnapshot?> correct(
    FastingHistoryRecord record,
    FastingHistoryEntry replacement, {
    required bool Function() isCurrent,
  }) async {
    final before = _writableRecord(record, isCurrent);
    final fields = replacement.toJson();
    if (FastingHistoryEntry.fromJson(fields) == null) {
      throw ArgumentError(
        'A fasting end must follow its start with a valid target',
      );
    }
    final prior = before._rows[record.occurrence] as Map<String, dynamic>;
    final updated = {...prior}..remove('endedDayKey');
    updated.addAll(fields);
    updated.remove(FastingHistoryEntry.historyOccurrenceKey);
    final rows = List<Object?>.of(before._rows)..[record.occurrence] = updated;
    return _writeHistory(
      rows,
      expected: {
        historyKey: before.encoded,
        lastMinutesKey: before.lastMinutes,
      },
      isCurrent: isCurrent,
    );
  }

  /// Returns null if another writer changed this session or its history.
  Future<FastingHistorySnapshot?> endActive(
    FastingSession displayed,
    FastingHistoryEntry completed, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) throw StateError('fasting_owner_changed');
    if (!completed.startedAt.isAtSameMomentAs(displayed.startedAt) ||
        completed.targetHours != displayed.targetHours ||
        FastingHistoryEntry.fromJson(completed.toJson()) == null) {
      throw ArgumentError(
        'A fasting end must follow its start with a valid target',
      );
    }
    final values = await preferences.watchSnapshot(_endingKeys).first;
    if (!isCurrent()) throw StateError('fasting_owner_changed');
    final saved = _readActive(values, completed.endedAt);
    if (saved == null ||
        !saved.startedAt.isAtSameMomentAs(displayed.startedAt) ||
        saved.targetHours != displayed.targetHours) {
      return null;
    }

    final before = FastingHistorySnapshot._(
      this,
      values[historyKey],
      values[lastMinutesKey],
    );
    if (!before.readable) throw StateError('fasting_history_unavailable');
    final rows = [
      completed.toJson(),
      ...before._rows.take(FastingHistoryCodec.retainedLimit - 1),
    ];
    return _writeHistory(
      rows,
      expected: {for (final key in _endingKeys) key: values[key]},
      remove: const [_activeKey, _legacyStartKey],
      isCurrent: isCurrent,
    );
  }

  FastingHistorySnapshot _writableRecord(
    FastingHistoryRecord record,
    bool Function() isCurrent,
  ) {
    final before = record.snapshot;
    if (!owns(record) || !before.readable || !isCurrent()) {
      throw StateError('fasting_history_retired');
    }
    return before;
  }

  static FastingSession? _readActive(
    Map<String, String> values,
    DateTime endingAt,
  ) {
    final encoded = values[_activeKey];
    if (encoded != null) return FastingSession.tryParse(encoded, now: endingAt);
    final start = DateTime.tryParse(values[_legacyStartKey] ?? '');
    final hours = int.tryParse(values[_targetKey] ?? '');
    if (start == null || hours == null || hours < 1 || hours > 48) return null;
    return FastingSession(startedAt: start, targetHours: hours);
  }

  Future<FastingHistorySnapshot?> _writeHistory(
    List<Object?> rows, {
    required Map<String, String?> expected,
    required bool Function() isCurrent,
    List<String> remove = const [],
  }) async {
    final encoded = jsonEncode(rows);
    final next = FastingHistorySnapshot._(this, encoded, null);
    final remaining = next.records;
    final last = remaining.isEmpty
        ? null
        : '${remaining.first.entry.duration.inMinutes}';
    final updates = <String, String>{historyKey: encoded};
    if (last != null) updates[lastMinutesKey] = last;
    final committed = await preferences.mutateIfUnchanged(
      expected: expected,
      set: updates,
      remove: [...remove, if (last == null) lastMinutesKey],
      isCurrent: isCurrent,
    );
    if (!isCurrent()) throw StateError('fasting_owner_changed');
    return committed ? FastingHistorySnapshot._(this, encoded, last) : null;
  }
}
