import 'package:drift/drift.dart';

import '../../../data/database/app_database.dart';
import '../domain/cloud_sync_models.dart';
import 'diary_water_evidence_inbox.dart';
import 'local_data_account_boundary.dart';

final class CloudInboxApplyReport {
  const CloudInboxApplyReport({
    required this.applied,
    required this.acknowledged,
    required this.localWins,
    required this.unsupported,
    required this.conflicts,
  });

  final int applied;
  final int acknowledged;
  final int localWins;
  final int unsupported;
  final int conflicts;
}

/// Applies decrypted owner-scoped cloud inbox records to the authoritative
/// local BIL database without ever initiating network transport.
///
/// Phase 3C intentionally supports only profile, weight and hydration. Meals
/// remain local-only until their relational merge (meal + item + food
/// snapshots) is closed separately. The local progress-photo path is never
/// read from or overwritten by cloud data.
final class AppDatabaseCloudInboxApplier {
  AppDatabaseCloudInboxApplier({
    required this._database,
    required this._accountBoundary,
  });

  final AppDatabase _database;
  final LocalDataAccountBoundary _accountBoundary;

  Future<CloudInboxApplyReport> apply({
    required String ownerId,
    required String localDeviceId,
    required Iterable<CloudRecordEnvelope> records,
  }) async {
    final owner = ownerId.trim();
    final device = localDeviceId.trim();
    if (owner.isEmpty || device.isEmpty) {
      throw ArgumentError('Owner and local device id must not be empty.');
    }
    final boundOwner = await _accountBoundary.readBoundOwnerId();
    if (boundOwner != owner) {
      throw StateError('Local health data is not bound to the cloud owner.');
    }
    final batch = records.toList(growable: false);
    if (batch.any((record) => record.ownerId != owner)) {
      throw StateError('Cross-account cloud inbox batch rejected.');
    }

    var applied = 0;
    var acknowledged = 0;
    var localWins = 0;
    var unsupported = 0;
    var conflicts = 0;

    await _database.transaction(() async {
      for (final record in batch) {
        final outcome = switch (record.entityKind) {
          CloudEntityKind.profile => _applyProfile(record, device),
          CloudEntityKind.weight => _applyWeight(record, device),
          CloudEntityKind.hydration => _applyHydration(record, device),
          _ => Future<_InboxOutcome>.value(_InboxOutcome.unsupported),
        };
        switch (await outcome) {
          case _InboxOutcome.applied:
            applied++;
          case _InboxOutcome.acknowledged:
            acknowledged++;
          case _InboxOutcome.localWins:
            localWins++;
          case _InboxOutcome.unsupported:
            unsupported++;
          case _InboxOutcome.conflict:
            conflicts++;
        }
      }
    });

    return CloudInboxApplyReport(
      applied: applied,
      acknowledged: acknowledged,
      localWins: localWins,
      unsupported: unsupported,
      conflicts: conflicts,
    );
  }

  Future<_InboxOutcome> _applyProfile(
    CloudRecordEnvelope record,
    String localDeviceId,
  ) async {
    final existing =
        await (_database.select(_database.userProfile)
              ..where((row) => row.uuid.equals(record.recordId))
              ..limit(1))
            .getSingleOrNull();

    if (existing == null) {
      if (record.isTombstone) return _InboxOutcome.acknowledged;
      final anyProfile = await (_database.select(
        _database.userProfile,
      )..limit(1)).getSingleOrNull();
      if (anyProfile != null) return _InboxOutcome.conflict;
      final payload = record.payload;
      await _database
          .into(_database.userProfile)
          .insert(
            UserProfileCompanion.insert(
              uuid: Value(record.recordId),
              gender: _requiredString(payload, 'gender'),
              age: _requiredInt(payload, 'age'),
              height: _requiredDouble(payload, 'height'),
              currentWeight: _requiredDouble(payload, 'currentWeight'),
              targetWeight: _requiredDouble(payload, 'targetWeight'),
              activityLevel: _requiredString(payload, 'activityLevel'),
              exercises: _requiredBool(payload, 'exercises'),
              medicalConditions: Value(
                _nullableString(payload, 'medicalConditions'),
              ),
              waist: Value(_nullableDouble(payload, 'waist')),
              neck: Value(_nullableDouble(payload, 'neck')),
              chest: Value(_nullableDouble(payload, 'chest')),
              arm: Value(_nullableDouble(payload, 'arm')),
              thigh: Value(_nullableDouble(payload, 'thigh')),
              createdAt: Value(_requiredDate(payload, 'createdAt')),
              updatedAt: Value(record.updatedAt),
              revision: Value(record.revision.sequence),
              syncStatus: const Value('synced'),
            ),
          );
      await _restoreProfilePreferences(payload);
      return _InboxOutcome.applied;
    }

    if (_couldReplay(
      existing.syncStatus,
      existing.updatedAt,
      existing.revision,
      existing.deletedAt,
      record,
    )) {
      final preferences =
          await (_database.select(_database.preferences)..where(
                (row) => row.key.isIn(const [
                  'profileDateOfBirth',
                  'countryRegion',
                  'onboarding.goalPriorities.v1',
                ]),
              ))
              .get();
      final values = {for (final row in preferences) row.key: row.value};
      if (_samePayload(record, {
        'gender': existing.gender,
        'age': existing.age,
        'height': existing.height,
        'currentWeight': existing.currentWeight,
        'targetWeight': existing.targetWeight,
        'activityLevel': existing.activityLevel,
        'exercises': existing.exercises,
        'medicalConditions': existing.medicalConditions,
        'waist': existing.waist,
        'neck': existing.neck,
        'chest': existing.chest,
        'arm': existing.arm,
        'thigh': existing.thigh,
        'createdAt': existing.createdAt,
        'profileDateOfBirth': values['profileDateOfBirth'],
        'countryRegion': values['countryRegion'],
        'onboardingGoalPriorities': values['onboarding.goalPriorities.v1'],
      })) {
        return _InboxOutcome.acknowledged;
      }
    }

    final decision = _compareLocal(
      localUpdatedAt: existing.updatedAt,
      localRevision: existing.revision,
      localSyncStatus: existing.syncStatus,
      remote: record,
      localDeviceId: localDeviceId,
    );
    if (decision != _InboxOutcome.applied &&
        decision != _InboxOutcome.acknowledged) {
      return decision;
    }

    if (record.isTombstone) {
      await (_database.update(
        _database.userProfile,
      )..where((row) => row.id.equals(existing.id))).write(
        UserProfileCompanion(
          updatedAt: Value(record.updatedAt),
          deletedAt: Value(record.deletedAt),
          revision: Value(record.revision.sequence),
          syncStatus: const Value('synced'),
        ),
      );
      return decision;
    }

    final payload = record.payload;
    await (_database.update(
      _database.userProfile,
    )..where((row) => row.id.equals(existing.id))).write(
      UserProfileCompanion(
        gender: Value(_requiredString(payload, 'gender')),
        age: Value(_requiredInt(payload, 'age')),
        height: Value(_requiredDouble(payload, 'height')),
        currentWeight: Value(_requiredDouble(payload, 'currentWeight')),
        targetWeight: Value(_requiredDouble(payload, 'targetWeight')),
        activityLevel: Value(_requiredString(payload, 'activityLevel')),
        exercises: Value(_requiredBool(payload, 'exercises')),
        medicalConditions: Value(_nullableString(payload, 'medicalConditions')),
        waist: Value(_nullableDouble(payload, 'waist')),
        neck: Value(_nullableDouble(payload, 'neck')),
        chest: Value(_nullableDouble(payload, 'chest')),
        arm: Value(_nullableDouble(payload, 'arm')),
        thigh: Value(_nullableDouble(payload, 'thigh')),
        updatedAt: Value(record.updatedAt),
        deletedAt: const Value<DateTime?>(null),
        revision: Value(record.revision.sequence),
        syncStatus: const Value('synced'),
      ),
    );
    await _restoreProfilePreferences(payload);
    return decision;
  }

  Future<_InboxOutcome> _applyWeight(
    CloudRecordEnvelope record,
    String localDeviceId,
  ) async {
    final existing =
        await (_database.select(_database.weightEntries)
              ..where((row) => row.uuid.equals(record.recordId))
              ..limit(1))
            .getSingleOrNull();

    if (existing == null) {
      if (record.isTombstone) return _InboxOutcome.acknowledged;
      final payload = record.payload;
      await _database
          .into(_database.weightEntries)
          .insert(
            WeightEntriesCompanion.insert(
              uuid: Value(record.recordId),
              date: Value(_requiredDate(payload, 'date')),
              dayKey: Value(_nullableString(payload, 'dayKey')),
              weight: _requiredDouble(payload, 'weight'),
              note: Value(_nullableString(payload, 'note')),
              measurementContext: Value(
                _nullableString(payload, 'measurementContext') ??
                    'differentConditions',
              ),
              createdAt: Value(_requiredDate(payload, 'createdAt')),
              updatedAt: Value(record.updatedAt),
              revision: Value(record.revision.sequence),
              syncStatus: const Value('synced'),
            ),
          );
      return _InboxOutcome.applied;
    }

    if (_couldReplay(
          existing.syncStatus,
          existing.updatedAt,
          existing.revision,
          existing.deletedAt,
          record,
        ) &&
        _samePayload(record, {
          'date': existing.date,
          'dayKey': existing.dayKey,
          'weight': existing.weight,
          'note': existing.note,
          'measurementContext': existing.measurementContext,
          'createdAt': existing.createdAt,
        })) {
      return _InboxOutcome.acknowledged;
    }

    final decision = _compareLocal(
      localUpdatedAt: existing.updatedAt,
      localRevision: existing.revision,
      localSyncStatus: existing.syncStatus,
      remote: record,
      localDeviceId: localDeviceId,
    );
    if (decision != _InboxOutcome.applied &&
        decision != _InboxOutcome.acknowledged) {
      return decision;
    }

    if (record.isTombstone) {
      await (_database.update(
        _database.weightEntries,
      )..where((row) => row.id.equals(existing.id))).write(
        WeightEntriesCompanion(
          updatedAt: Value(record.updatedAt),
          deletedAt: Value(record.deletedAt),
          revision: Value(record.revision.sequence),
          syncStatus: const Value('synced'),
        ),
      );
      return decision;
    }

    final payload = record.payload;
    await (_database.update(
      _database.weightEntries,
    )..where((row) => row.id.equals(existing.id))).write(
      WeightEntriesCompanion(
        date: Value(_requiredDate(payload, 'date')),
        dayKey: Value(_nullableString(payload, 'dayKey')),
        weight: Value(_requiredDouble(payload, 'weight')),
        note: Value(_nullableString(payload, 'note')),
        measurementContext: Value(
          _nullableString(payload, 'measurementContext') ??
              'differentConditions',
        ),
        updatedAt: Value(record.updatedAt),
        deletedAt: const Value<DateTime?>(null),
        revision: Value(record.revision.sequence),
        syncStatus: const Value('synced'),
      ),
    );
    return decision;
  }

  Future<_InboxOutcome> _applyHydration(
    CloudRecordEnvelope record,
    String localDeviceId,
  ) async {
    final existing =
        await (_database.select(_database.waterEntries)
              ..where((row) => row.uuid.equals(record.recordId))
              ..limit(1))
            .getSingleOrNull();

    if (existing == null) {
      if (record.isTombstone) {
        await _retireHydrationEvidence(record);
        return _InboxOutcome.acknowledged;
      }
      final payload = record.payload;
      await _database
          .into(_database.waterEntries)
          .insert(
            WaterEntriesCompanion.insert(
              uuid: Value(record.recordId),
              occurredAt: _requiredDate(payload, 'occurredAt'),
              dayKey: _requiredString(payload, 'dayKey'),
              amountMl: _requiredInt(payload, 'amountMl'),
              createdAt: Value(_requiredDate(payload, 'createdAt')),
              updatedAt: Value(record.updatedAt),
              revision: Value(record.revision.sequence),
              syncStatus: const Value('synced'),
            ),
          );
      return _InboxOutcome.applied;
    }

    if (_couldReplay(
          existing.syncStatus,
          existing.updatedAt,
          existing.revision,
          existing.deletedAt,
          record,
        ) &&
        _samePayload(record, {
          'occurredAt': existing.occurredAt,
          'dayKey': existing.dayKey,
          'amountMl': existing.amountMl,
          'createdAt': existing.createdAt,
        })) {
      if (record.isTombstone) await _retireHydrationEvidence(record);
      return _InboxOutcome.acknowledged;
    }

    final decision = _compareLocal(
      localUpdatedAt: existing.updatedAt,
      localRevision: existing.revision,
      localSyncStatus: existing.syncStatus,
      remote: record,
      localDeviceId: localDeviceId,
    );
    if (decision != _InboxOutcome.applied &&
        decision != _InboxOutcome.acknowledged) {
      return decision;
    }

    if (record.isTombstone) {
      await (_database.update(
        _database.waterEntries,
      )..where((row) => row.id.equals(existing.id))).write(
        WaterEntriesCompanion(
          updatedAt: Value(record.updatedAt),
          deletedAt: Value(record.deletedAt),
          revision: Value(record.revision.sequence),
          syncStatus: const Value('synced'),
        ),
      );
      await _retireHydrationEvidence(record);
      return decision;
    }

    final payload = record.payload;
    await (_database.update(
      _database.waterEntries,
    )..where((row) => row.id.equals(existing.id))).write(
      WaterEntriesCompanion(
        occurredAt: Value(_requiredDate(payload, 'occurredAt')),
        dayKey: Value(_requiredString(payload, 'dayKey')),
        amountMl: Value(_requiredInt(payload, 'amountMl')),
        updatedAt: Value(record.updatedAt),
        deletedAt: const Value<DateTime?>(null),
        revision: Value(record.revision.sequence),
        syncStatus: const Value('synced'),
      ),
    );
    return decision;
  }

  Future<void> _retireHydrationEvidence(CloudRecordEnvelope tombstone) async {
    if (tombstone.payload.isNotEmpty) return;
    await DiaryWaterEvidenceInbox(
      _database,
    ).recordLegacyTombstoneInCurrentTransaction(tombstone.recordId);
  }

  Future<void> _restoreProfilePreferences(Map<String, Object?> payload) async {
    final country = _nullableString(payload, 'countryRegion')?.trim();
    final values = <String, String>{
      if ((_nullableString(payload, 'profileDateOfBirth') ?? '')
          .trim()
          .isNotEmpty)
        'profileDateOfBirth': _nullableString(
          payload,
          'profileDateOfBirth',
        )!.trim(),
      if (country != null && country.isNotEmpty) 'countryRegion': country,
      if ((_nullableString(payload, 'onboardingGoalPriorities') ?? '')
          .trim()
          .isNotEmpty)
        'onboarding.goalPriorities.v1': _nullableString(
          payload,
          'onboardingGoalPriorities',
        )!.trim(),
    };
    // An explicit optional-country clear is different from an older envelope
    // that never contained the key. Keep this in the profile apply transaction.
    if (payload.containsKey('countryRegion') && (country ?? '').isEmpty) {
      await (_database.delete(
        _database.preferences,
      )..where((row) => row.key.equals('countryRegion'))).go();
    }
    if (values.isEmpty) return;
    final updatedAt = DateTime.now();
    for (final entry in values.entries) {
      await _database
          .into(_database.preferences)
          .insertOnConflictUpdate(
            PreferencesCompanion.insert(
              key: entry.key,
              value: entry.value,
              updatedAt: Value(updatedAt),
            ),
          );
    }
  }

  /// The durable inbox is replayed after reopening the app. Only an already
  /// synced row with the exact same metadata AND supported payload is a replay.
  /// A dirty row or equal-clock different value remains a genuine conflict.
  bool _couldReplay(
    String status,
    DateTime updated,
    int revision,
    DateTime? deleted,
    CloudRecordEnvelope remote,
  ) =>
      status == 'synced' &&
      _storedInstant(updated) == _storedInstant(remote.updatedAt) &&
      revision == remote.revision.sequence &&
      _storedOptionalInstant(deleted) ==
          _storedOptionalInstant(remote.deletedAt);

  // Drift's existing SQLite DateTime columns store integer epoch seconds.
  // Compare replay metadata at that same precision, without changing any
  // stored date, revision or health value.
  int _storedInstant(DateTime value) => value.millisecondsSinceEpoch ~/ 1000;
  int? _storedOptionalInstant(DateTime? value) =>
      value == null ? null : _storedInstant(value);

  Object? _profilePreference(Object? value) =>
      value is String ? (value.trim().isEmpty ? null : value.trim()) : value;

  bool _samePayload(CloudRecordEnvelope remote, Map<String, Object?> local) {
    if (remote.isTombstone) return remote.payload.isEmpty;
    final incoming = remote.payload;
    if (incoming.keys.any((key) => !local.containsKey(key))) return false;
    return local.entries.every((entry) {
      final value = incoming[entry.key];
      if (entry.value is DateTime) {
        return value is String &&
            DateTime.tryParse(value) != null &&
            _storedInstant(DateTime.parse(value)) ==
                _storedInstant(entry.value! as DateTime);
      }
      if (const {
        'profileDateOfBirth',
        'countryRegion',
        'onboardingGoalPriorities',
      }.contains(entry.key)) {
        // A legacy envelope without country does not replace that preference.
        // Explicit null/empty country is a clear and compares as absence.
        if (entry.key == 'countryRegion' && !incoming.containsKey(entry.key)) {
          return true;
        }
        return _profilePreference(entry.value) == _profilePreference(value);
      }
      // Older envelopes predate this explicit default; the applier has always
      // restored the same default, without creating a new measurement.
      if (entry.key == 'measurementContext' && value == null) {
        return entry.value == 'differentConditions';
      }
      return entry.value == value;
    });
  }

  _InboxOutcome _compareLocal({
    required DateTime localUpdatedAt,
    required int localRevision,
    required String localSyncStatus,
    required CloudRecordEnvelope remote,
    required String localDeviceId,
  }) {
    final timeOrder = localUpdatedAt.toUtc().compareTo(remote.updatedAt);
    if (timeOrder > 0) return _InboxOutcome.localWins;
    if (timeOrder < 0) return _InboxOutcome.applied;
    if (localRevision > remote.revision.sequence) {
      return _InboxOutcome.localWins;
    }
    if (localRevision < remote.revision.sequence) {
      return _InboxOutcome.applied;
    }
    if (remote.revision.deviceId == localDeviceId) {
      return _InboxOutcome.acknowledged;
    }
    if (_isDirtyOrQueued(localSyncStatus)) {
      return _InboxOutcome.conflict;
    }
    return _InboxOutcome.conflict;
  }

  bool _isDirtyOrQueued(String value) => const <String>{
    'local',
    'pending',
    'pendingDelete',
    'queued',
    'queuedDelete',
  }.contains(value);

  static String _requiredString(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    return value;
  }

  static String? _nullableString(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value == null) return null;
    if (value is! String) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    return value;
  }

  static int _requiredInt(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value is! num || value.toInt() != value) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    return value.toInt();
  }

  static double _requiredDouble(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value is! num || !value.toDouble().isFinite) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    return value.toDouble();
  }

  static double? _nullableDouble(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value == null) return null;
    if (value is! num || !value.toDouble().isFinite) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    return value.toDouble();
  }

  static bool _requiredBool(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value is! bool) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    return value;
  }

  static DateTime _requiredDate(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value is! String) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    final parsed = DateTime.tryParse(value)?.toUtc();
    if (parsed == null) {
      throw FormatException('Invalid cloud payload field: $key');
    }
    return parsed;
  }
}

enum _InboxOutcome { applied, acknowledged, localWins, unsupported, conflict }
