part of 'connected_health_provider.dart';

final appleWaterExportProvider = Provider<AppleWaterExportGateway?>((ref) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return null;
  final database = ref.watch(databaseProvider);
  return appleWaterExportGatewayFor(
    ref.watch(connectedHealthGatewayProvider),
    database.localOwnerId,
  );
});

AppleWaterExportGateway? appleWaterExportGatewayFor(
  ConnectedHealthGateway gateway,
  String? localOwnerId,
) => switch (gateway) {
  final NativeConnectedHealthGateway native
      when _matchesHealthDatabaseOwner(native.ownerId, localOwnerId) =>
    native._waterExport,
  final DeferredConnectedHealthGateway deferred
      when _matchesHealthDatabaseOwner(deferred.ownerId, localOwnerId) =>
    _DeferredAppleWaterExport(deferred),
  _ => null,
};

final class _DeferredAppleWaterExport implements AppleWaterExportGateway {
  _DeferredAppleWaterExport(this._gateway);

  final DeferredConnectedHealthGateway _gateway;

  Future<AppleWaterExportGateway?> _native() async =>
      (await _gateway._native())._waterExport;

  @override
  Future<bool> waterExportConfigured() async =>
      await (await _native())?.waterExportConfigured() ?? false;

  @override
  Future<bool> requestWaterExport() async =>
      await (await _native())?.requestWaterExport() ?? false;

  @override
  Future<bool> stopWaterExport() async =>
      await (await _native())?.stopWaterExport() ?? false;

  @override
  Future<String?> activeWaterExportEpoch() async =>
      await (await _native())?.activeWaterExportEpoch();

  @override
  Future<bool> exportWater({
    required String epoch,
    required String recordId,
    required int version,
    required int amountMl,
    required DateTime observedAt,
  }) async =>
      await (await _native())?.exportWater(
        epoch: epoch,
        recordId: recordId,
        version: version,
        amountMl: amountMl,
        observedAt: observedAt,
      ) ??
      false;

  @override
  Future<bool> deleteExportedWater(String epoch, String recordId) async =>
      await (await _native())?.deleteExportedWater(epoch, recordId) ?? false;
}
