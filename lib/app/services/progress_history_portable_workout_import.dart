part of 'progress_history_transfer.dart';

extension _PortableWorkoutTransfer on ProgressHistoryTransfer {
  Future<void> _readPortableWorkoutConflicts(
    List<ProgressHistoryRecord> rows,
    Map<String, List<String?>> existing,
  ) async {
    if (rows.isEmpty) return;
    final byDay = <String, Map<String, PortableWorkoutRecord>>{};
    for (final row in rows) {
      (byDay[row.dayKey] ??= {})[row.key] = row.portableWorkout!;
    }
    final connected =
        await readConnectedWorkoutDays?.call(byDay.keys.toSet()) ??
        const <String>{};
    _guard();
    final table = database.dailyLogs;
    for (final chunk in ProgressHistoryTransfer._chunks(byDay.keys.toSet())) {
      final logs = await (database.select(
        table,
      )..where((log) => log.dayKey.isIn(chunk))).get();
      _guard();
      final byKey = {for (final log in logs) log.dayKey: log};
      for (final day in chunk) {
        final log = byKey[day];
        final saved = PortableWorkoutRecord.fromNotes(
          dailyLogUuid: log?.uuid ?? '',
          dayKey: day,
          notes: log?.exerciseNotes,
        );
        final identities = <String, List<String>>{};
        final unknownTimeNames = <String>{};
        final instantsByName = <String, Set<int>>{};
        for (final row in saved) {
          final identity = identities[row.key] ??= [];
          // Classification distinguishes exactly one saved copy from multiple
          // copies; retaining two avoids repeated large collision lists.
          if (identity.length < 2) identity.add(row.content);
          final name = row.name.toLowerCase();
          if (row.recordedAt case final time?) {
            (instantsByName[name] ??= {}).add(time.microsecondsSinceEpoch);
          } else {
            unknownTimeNames.add(name);
          }
        }
        final unportable = _unportableOverlapIndex(log?.exerciseNotes);
        for (final candidate in byDay[day]!.values) {
          if (identities[candidate.key] case final matching?) {
            existing[candidate.key] = matching;
            continue;
          }
          final name = candidate.name.toLowerCase();
          final times = instantsByName[name];
          final overlapping =
              unknownTimeNames.contains(name) ||
              (times != null &&
                  (candidate.recordedAt == null ||
                      times.contains(
                        candidate.recordedAt!.microsecondsSinceEpoch,
                      )));
          // A cached native session remains native. With no exact source/time
          // match, importing another representation of that day is ambiguous.
          if (log?.lifecycleState == 'closed' ||
              connected.contains(day) ||
              overlapping ||
              unportable.device ||
              unportable.names.contains(name)) {
            existing[candidate.key] = [null];
          }
        }
      }
    }
  }
}

({bool device, Set<String> names}) _unportableOverlapIndex(String? notes) {
  var device = false;
  final names = <String>{};
  for (final line in const LineSplitter().convert(notes ?? '')) {
    final value = _readWorkoutLine(line);
    if (value == null) continue;
    if (PortableWorkoutRecord.isDeviceRecord(value)) device = true;
    final name = value['title'] ?? value['name'];
    if (name is! String) continue;
    // Valid portable rows were compared by stable identity above. A damaged
    // wrapper must never be silently replaced by a new imported occurrence.
    if (value['schema'] == PortableWorkoutRecord.storedSchema &&
        PortableWorkoutRecord.readStored(value) == null) {
      names.add(name.trim().toLowerCase());
    }
    final raw = value['recordedAt'];
    final time = raw is String ? DateTime.tryParse(raw) : null;
    if (time == null && value['schema'] != PortableWorkoutRecord.storedSchema) {
      names.add(name.trim().toLowerCase());
    }
  }
  return (device: device, names: names);
}
