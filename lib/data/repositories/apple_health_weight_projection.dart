import 'package:drift/drift.dart';

import '../../features/global_platform/health_data/unified_health_data_integration.dart';
import '../database/app_database.dart';
import 'apple_health_owned_record_id.dart';
import 'preferences_repository.dart';

/// Persists work in the same owner database as the manually entered weight.
/// The marker stores intent and revision only. Apple Health receives neither
/// the BIL account identity nor the local weight ID, photo, or notes.
class AppleHealthWeightProjection {
  AppleHealthWeightProjection(this._database, this._bridge, this._isCurrent)
    : _preferences = PreferencesRepository(_database);

  static const _prefix = 'private.appleHealthWeight.v1.';
  static const _remove = 'remove';
  static const _completed = 'completed';
  static const _put = 'put:';
  static const _batchLimit = 16;

  final AppDatabase _database;
  final PreferencesRepository _preferences;
  final NativeOwnedWeightBridge _bridge;
  final bool Function() _isCurrent;

  Future<void> _serial = Future.value();

  bool get isCurrent => _isCurrent();

  Future<bool> canAdmit() async {
    try {
      return _isCurrent() &&
          await _bridge.ownedWeightWriteAuthorized() &&
          _isCurrent();
    } on Object {
      return false;
    }
  }

  Future<void> stageSave(WeightEntry row) async {
    if (!_isCurrent()) return;
    await _preferences.set('$_prefix${row.uuid}', '$_put${row.revision}');
  }

  Future<bool> stageDelete(WeightEntry row) async {
    if (!_isCurrent()) return false;
    final key = '$_prefix${row.uuid}';
    final prior = await _preferences.get(key);
    if (!_isCurrent() || prior == null) return false;
    if (prior != _completed &&
        prior != _remove &&
        _putRevision(prior) == null) {
      return false;
    }
    await _preferences.set(key, _remove);
    return true;
  }

  /// Call after the weight transaction commits. Keep a failed delivery for the
  /// next intentional Weight action under the current account and OS grant.
  Future<void> flush() {
    final next = _serial.then((_) => _flushBatch());
    _serial = next;
    return next;
  }

  Future<void> _flushBatch() async {
    try {
      if (!await canAdmit()) return;
      final pending =
          await (_database.select(_database.preferences)
                ..where(
                  (row) =>
                      row.key.like('$_prefix%') &
                      row.value.equals(_completed).not(),
                )
                ..orderBy([(row) => OrderingTerm.asc(row.updatedAt)])
                ..limit(_batchLimit))
              .get();
      for (final item in pending) {
        if (!_isCurrent()) return;
        try {
          await _deliver(item.key, item.value);
        } on Object {
          // A failed sample remains pending without blocking other samples.
        }
      }
    } on Object {
      // HealthKit is optional. Keep the committed local measurement and retry
      // the exact outstanding intent at the next explicit Weight action.
    }
  }

  Future<void> _deliver(String key, String intent) async {
    final uuid = key.substring(_prefix.length);
    final row = await (_database.select(
      _database.weightEntries,
    )..where((row) => row.uuid.equals(uuid))).getSingleOrNull();
    if (!_isCurrent() ||
        await _preferences.get(key) != intent ||
        !_isCurrent()) {
      return;
    }

    final recordId = appleHealthOwnedRecordId(
      AppleHealthOwnedType.weight,
      _database.localOwnerId,
      uuid,
    );
    final revision = _putRevision(intent);
    final bool done;
    if (intent == _remove) {
      done =
          (row == null || row.deletedAt != null) &&
          await _bridge.deleteOwnedWeight(recordId);
    } else if (revision != null &&
        row != null &&
        revision == row.revision &&
        row.deletedAt == null) {
      done = await _bridge.writeOwnedWeight(
        recordId: recordId,
        version: revision,
        kilograms: row.weight,
        observedAt: row.date,
      );
    } else {
      // A later local-only mutation superseded the submitted revision. Preserve
      // ownership for exact deletion, without exporting the newer value.
      done = true;
    }
    if (!done || !_isCurrent()) return;
    await _database.transaction(() async {
      if (!_isCurrent() ||
          await _preferences.get(key) != intent ||
          !_isCurrent()) {
        return;
      }
      if (intent == _remove) {
        await _preferences.remove(key);
      } else {
        await _preferences.set(key, _completed);
      }
    });
  }

  static int? _putRevision(String value) => value.startsWith(_put)
      ? int.tryParse(value.substring(_put.length))
      : null;
}
