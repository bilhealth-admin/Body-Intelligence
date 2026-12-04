import 'package:drift/drift.dart';

import '../../features/connected_health/apple_water_export.dart';
import '../database/app_database.dart';
import 'apple_health_owned_record_id.dart';
import 'preferences_repository.dart';

/// A private intent written in the same SQLite transaction as its water row.
/// Only the grant that admitted a save can transmit it. Deletion of an exact
/// admitted entry can be retried when a later grant restores write access.
class AppleHealthWaterProjection {
  AppleHealthWaterProjection(this._database, this._gateway, this.isCurrent)
    : _preferences = PreferencesRepository(_database);

  static const _prefix = 'private.appleHealthWater.v1.';
  static const _completed = 'completed';
  static const _savedPrefix = 'saved:';
  static const _remove = 'remove';
  static const _put = 'put';

  final AppDatabase _database;
  final AppleWaterExportGateway _gateway;
  final PreferencesRepository _preferences;
  final bool Function() isCurrent;
  Future<void> _serial = Future.value();

  Future<String?> activeEpoch() async {
    try {
      if (!isCurrent()) return null;
      final epoch = await _gateway.activeWaterExportEpoch();
      return isCurrent() ? epoch : null;
    } on Object {
      return null;
    }
  }

  Future<void> stageSave(WaterEntry row, String epoch) =>
      _preferences.set('$_prefix${row.uuid}', '$_put:${row.revision}:$epoch');

  Future<bool> stageEdit(WaterEntry row, String epoch) async {
    final previous = await _preferences.get('$_prefix${row.uuid}');
    if (previous != '$_savedPrefix$epoch' &&
        _parsePut(previous)?.epoch != epoch) {
      return false;
    }
    await stageSave(row, epoch);
    return true;
  }

  Future<bool> stageDelete(WaterEntry row) async {
    final key = '$_prefix${row.uuid}';
    final pending = await _preferences.get(key);
    if (pending != _completed &&
        pending != _remove &&
        pending?.startsWith(_savedPrefix) != true &&
        _parsePut(pending) == null) {
      return false;
    }
    await _preferences.set(key, _remove);
    return true;
  }

  Future<void> flush() => _serial = _serial.then((_) => _flushBatch());

  Future<void> _flushBatch() async {
    try {
      final epoch = await activeEpoch();
      if (epoch == null) return;
      final pending =
          await (_database.select(_database.preferences)
                ..where(
                  (row) =>
                      row.key.like('$_prefix%') &
                      row.value.equals(_completed).not() &
                      row.value.like('$_savedPrefix%').not(),
                )
                ..orderBy([(row) => OrderingTerm.asc(row.updatedAt)])
                ..limit(16))
              .get();
      for (final item in pending) {
        if (!isCurrent()) return;
        try {
          await _deliver(item.key, item.value, epoch);
        } on Object {
          // Other samples can continue. This sample keeps its exact intent.
        }
      }
    } on Object {
      // Apple Health is optional; this cannot roll back the diary entry.
    }
  }

  Future<void> _deliver(String key, String intent, String epoch) async {
    final uuid = key.substring(_prefix.length);
    final row = await (_database.select(
      _database.waterEntries,
    )..where((row) => row.uuid.equals(uuid))).getSingleOrNull();
    if (!isCurrent() || await _preferences.get(key) != intent || !isCurrent()) {
      return;
    }
    final recordId = appleHealthOwnedRecordId(
      AppleHealthOwnedType.water,
      _database.localOwnerId,
      uuid,
    );
    final put = _parsePut(intent);
    final bool applied;
    var completedIntent = _completed;
    if (intent == _remove) {
      applied =
          (row == null || row.deletedAt != null) &&
          await _gateway.deleteExportedWater(epoch, recordId);
    } else if (put?.epoch == epoch &&
        row != null &&
        put?.revision == row.revision &&
        row.deletedAt == null) {
      applied = await _gateway.exportWater(
        epoch: epoch,
        recordId: recordId,
        version: row.revision,
        amountMl: row.amountMl,
        observedAt: row.occurredAt,
      );
      completedIntent = '$_savedPrefix$epoch';
    } else {
      // A new grant must never backfill outstanding saves from a revoked grant.
      // Retain exact deletion ownership in case HealthKit wrote before revocation.
      applied = true;
    }
    if (!applied || !isCurrent()) return;
    await _database.transaction(() async {
      if (!isCurrent() ||
          await _preferences.get(key) != intent ||
          !isCurrent()) {
        return;
      }
      if (intent == _remove) {
        await _preferences.remove(key);
      } else {
        await _preferences.set(key, completedIntent);
      }
    });
  }

  ({int revision, String epoch})? _parsePut(String? value) {
    final fields = value?.split(':');
    if (fields == null || fields.length != 3 || fields.first != _put) {
      return null;
    }
    final revision = int.tryParse(fields[1]);
    if (revision == null || revision < 1 || fields[2].isEmpty) return null;
    return (revision: revision, epoch: fields[2]);
  }
}
