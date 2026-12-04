import 'package:uuid/uuid.dart';

import '../../global_platform/health_data/unified_health_data_integration.dart';
import '../../global_platform/persistence/owner_scoped_health_store.dart';
import '../apple_water_export.dart';

final class OwnerScopedAppleWaterExport implements AppleWaterExportGateway {
  OwnerScopedAppleWaterExport(this._store, this._native, this._available);

  static const _bucket = 'connected_health_consent';
  static const _key = 'Apple Health water export';

  final OwnerScopedHealthStore _store;
  final NativeOwnedWaterBridge _native;
  final bool Function() _available;

  int _generation = 0;
  bool _changing = false;
  bool _stopped = false;

  bool get _current => _available() && _store.isOwnerCurrent;

  bool _maySend(int generation) =>
      _current && !_changing && !_stopped && _generation == generation;

  Future<String?> _configuredEpoch() async {
    final generation = _generation;
    if (!_maySend(generation)) return null;
    try {
      final row = await _store.get(_bucket, _key);
      final epoch = row?['epoch'];
      return _maySend(generation) && epoch is String && epoch.isNotEmpty
          ? epoch
          : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<bool> waterExportConfigured() async =>
      await activeWaterExportEpoch() != null;

  @override
  Future<bool> requestWaterExport() async {
    if (!_current || _changing) return false;
    final generation = ++_generation;
    _changing = true;
    try {
      if (!await _native.requestOwnedWaterWrite() ||
          !_current ||
          generation != _generation) {
        return false;
      }
      await _store.put(_bucket, _key, {'epoch': const Uuid().v4()});
      if (!_current || generation != _generation) return false;
      _stopped = false;
      return true;
    } on Object {
      return false;
    } finally {
      if (generation == _generation) _changing = false;
    }
  }

  @override
  Future<bool> stopWaterExport() async {
    if (!_store.isOwnerCurrent) return false;
    final generation = ++_generation;
    _changing = true;
    _stopped = true;
    try {
      await _store.remove(_bucket, _key);
      return _store.isOwnerCurrent && generation == _generation;
    } on Object {
      return false;
    } finally {
      if (generation == _generation) _changing = false;
    }
  }

  @override
  Future<String?> activeWaterExportEpoch() async {
    final generation = _generation;
    final configured = await _configuredEpoch();
    if (configured == null || !_maySend(generation)) return null;
    try {
      final authorized = await _native.ownedWaterWriteAuthorized();
      if (!_maySend(generation)) return null;
      if (!authorized) {
        // An observed OS revocation retires the BIL grant as well. Restoring
        // permission in Settings does not revive pending exports by itself.
        await stopWaterExport();
        return null;
      }
      return configured;
    } on Object {
      return null;
    }
  }

  @override
  Future<bool> exportWater({
    required String epoch,
    required String recordId,
    required int version,
    required int amountMl,
    required DateTime observedAt,
  }) async {
    final generation = _generation;
    return await activeWaterExportEpoch() == epoch &&
        _maySend(generation) &&
        await _native.writeOwnedWater(
          recordId: recordId,
          version: version,
          amountMl: amountMl,
          observedAt: observedAt,
        );
  }

  @override
  Future<bool> deleteExportedWater(String epoch, String recordId) async {
    final generation = _generation;
    return await activeWaterExportEpoch() == epoch &&
        _maySend(generation) &&
        await _native.deleteOwnedWater(recordId);
  }
}
