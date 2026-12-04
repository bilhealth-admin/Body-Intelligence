/// BIL consent for ordinary manual water export, separate from device read
/// access, weight authorization and every cloud sync consent.
abstract interface class AppleWaterExportGateway {
  Future<bool> waterExportConfigured();
  Future<bool> requestWaterExport();
  Future<bool> stopWaterExport();
  Future<String?> activeWaterExportEpoch();
  Future<bool> exportWater({
    required String epoch,
    required String recordId,
    required int version,
    required int amountMl,
    required DateTime observedAt,
  });
  Future<bool> deleteExportedWater(String epoch, String recordId);
}
