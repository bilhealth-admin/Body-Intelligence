part of 'progress_history_transfer.dart';

extension _FastingProgressHistoryTransfer on ProgressHistoryTransfer {
  // Only completed history and its summary are writable in this transfer.
  static const _activeKey = 'wellness_fasting_session_v2';
  static const _legacyStartKey = 'wellness_fasting_started_at';

  Future<List<Object?>?> _readFastingRows() async {
    final source = await _preferences.get(FastingHistoryRepository.historyKey);
    _guard();
    if (source == null) return [];
    try {
      final decoded = jsonDecode(source);
      return decoded is List ? List<Object?>.of(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  Future<({DateTime? start, bool readable})> _activeFast() async {
    final raw = await _preferences.get(_activeKey);
    _guard();
    if (raw != null) {
      // A rolled-back device clock does not erase a valid saved timer.
      final active = FastingSession.tryParse(raw, now: DateTime.utc(9999));
      return (start: active?.startedAt, readable: active != null);
    }
    final legacy = await _preferences.get(_legacyStartKey);
    _guard();
    final start = DateTime.tryParse(legacy ?? '');
    return (start: start, readable: legacy == null || start != null);
  }

  static FastingHistoryEntry? _fastingEntry(Object? row) =>
      row is Map<String, dynamic> ? FastingHistoryEntry.fromJson(row) : null;

  Future<int> _readFastingConflicts(
    List<ProgressHistoryRecord> candidates,
    Map<String, List<String?>> existing,
  ) async {
    if (candidates.isEmpty) return 0;
    final saved = await _readFastingRows();
    final active = await _activeFast();
    final byStart = <String, List<String?>>{};
    for (final row in saved ?? const []) {
      final stored = _fastingEntry(row);
      if (stored == null) continue;
      final record = ProgressHistoryRecord.fasting(stored);
      (byStart[record.key] ??= []).add(record.content);
    }
    for (final candidate in candidates) {
      if (byStart[candidate.key] case final existingRows?) {
        existing[candidate.key] = existingRows;
        continue;
      }
      final overlapsActive =
          active.start != null && candidate.date.isAfter(active.start!);
      if (saved == null || !active.readable || overlapsActive) {
        existing[candidate.key] = [null];
      }
    }

    final retained = saved?.length ?? FastingHistoryCodec.retainedLimit;
    return retained >= FastingHistoryCodec.retainedLimit
        ? 0
        : FastingHistoryCodec.retainedLimit - retained;
  }

  Future<_UndoRow> _insertImportedFast(
    FastingHistoryEntry fast,
    String uuid,
  ) async {
    final rows = await _readFastingRows();
    if (rows == null || rows.length >= FastingHistoryCodec.retainedLimit) {
      throw const ProgressHistoryPreviewChanged();
    }
    final eligible = rows.indexWhere(
      (row) => _fastingEntry(row)?.endedAt.isBefore(fast.endedAt) ?? false,
    );
    final stored = FastingHistoryEntry(
      startedAt: fast.startedAt,
      endedAt: fast.endedAt,
      targetHours: fast.targetHours,
      endedDayKey: fast.endedDayKey,
      historyOccurrenceId: uuid,
    ).toJson();
    rows.insert(eligible < 0 ? rows.length : eligible, stored);
    await _writeImportedFastingRows(rows);
    return (
      kind: ProgressHistoryKind.fasting,
      uuid: uuid,
      revision: 1,
      digest: _storedFastDigest(stored),
      updatedAtMicros: null,
    );
  }

  Future<int> _undoImportedFast(_UndoRow undo) async {
    final rows = await _readFastingRows();
    if (rows == null) return 0;
    final matching = [
      for (var index = 0; index < rows.length; index++)
        if (_fastingEntry(rows[index])?.historyOccurrenceId == undo.uuid) index,
    ];
    if (matching.length != 1) return 0;
    final index = matching.single;
    if (_storedFastDigest(rows[index]) != undo.digest) return 0;
    rows.removeAt(index);
    await _writeImportedFastingRows(rows);
    return 1;
  }

  Future<void> _writeImportedFastingRows(List<Object?> rows) async {
    final last = rows.map(_fastingEntry).nonNulls.firstOrNull;
    await _preferences.setManyInCurrentTransaction({
      FastingHistoryRepository.historyKey: jsonEncode(rows),
      if (last != null)
        FastingHistoryRepository.lastMinutesKey: '${last.duration.inMinutes}',
    });
    _guard();
    if (last == null) {
      await _preferences.removeManyInCurrentTransaction([
        FastingHistoryRepository.lastMinutesKey,
      ]);
      _guard();
    }
  }

  Future<List<ProgressHistoryRecord>> _exportFasting() async {
    final raw = await _readFastingRows();
    final now = DateTime.now();
    return [
      for (final entry in (raw ?? const []).map(_fastingEntry).nonNulls)
        if (ProgressHistoryRecord.fasting(entry) case final record
            when ProgressHistoryCsv.isValidFasting(record, now))
          record,
    ];
  }

  static String _storedFastDigest(Object? row) =>
      sha256.convert(utf8.encode(jsonEncode(row))).toString();
}
