part of 'unified_health_data_integration.dart';

extension _UnifiedHealthRecordCommit on UnifiedHealthDataRuntime {
  Future<GlobalHealthSignal?> _persistImportedRecord(
    NativeHealthRecord record, {
    required String bridgeId,
    required bool verifyDuplicateSignal,
    required DateTime asOf,
    required Future<bool> Function()? canContinue,
  }) async {
    final identity = '$bridgeId:${record.id}:${record.type.name}';
    final fingerprint =
        '${record.value}:${record.unit}:${record.observedAt.toIso8601String()}:${record.deleted}';
    final seen = await store.get('health_seen', identity);
    final alreadySeen = seen?['fingerprint'] == fingerprint;
    if (alreadySeen && !verifyDuplicateSignal) return null;

    final normalized = normalizeRecord(record);
    if (normalized == null) {
      await audit.record(
        GlobalAuditEvent(
          action: 'health.record.rejected',
          subjectId: identity,
          at: asOf,
          metadata: <String, Object?>{'reason': 'invalid_value_or_unit'},
        ),
      );
      return null;
    }
    final signal = normalized.toMap();
    if (alreadySeen) {
      // Earlier Apple Health imports could write the fingerprint before the
      // measurement. Only skip a replay when the normalized row also matches.
      final stored = await store.get('health_signals', normalized.identity);
      if (_sameHealthRecordValue(stored, signal)) return null;
    }
    if (canContinue != null) await _requireContinuation(canContinue);
    // A cancelled read can safely replay a signal without a fingerprint.
    await store.put('health_signals', normalized.identity, signal);
    if (canContinue != null) await _requireContinuation(canContinue);
    await store.put('health_seen', identity, <String, Object?>{
      'identity': identity,
      'fingerprint': fingerprint,
      'updatedAt': asOf.toUtc().toIso8601String(),
    });
    return normalized;
  }
}

bool _sameHealthRecordValue(Object? stored, Object? expected) {
  if (stored is Map && expected is Map) {
    return stored.length == expected.length &&
        expected.entries.every(
          (entry) =>
              stored.containsKey(entry.key) &&
              _sameHealthRecordValue(stored[entry.key], entry.value),
        );
  }
  if (stored is List && expected is List) {
    if (stored.length != expected.length) return false;
    for (var index = 0; index < stored.length; index++) {
      if (!_sameHealthRecordValue(stored[index], expected[index])) return false;
    }
    return true;
  }
  return stored == expected;
}
