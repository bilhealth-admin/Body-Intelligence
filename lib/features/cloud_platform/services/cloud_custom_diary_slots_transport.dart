/// Optional companion exchange for encrypted custom diary slot records.
abstract interface class CloudCustomDiarySlotsTransport {
  /// Returns the advertised protocol and request limits, or an empty map when
  /// the dedicated RPC is unavailable on this server.
  Future<Map<String, Object?>> customDiarySlotsCapabilities();

  /// Sends one batch for the active owner and returns its raw page and receipts.
  Future<Map<String, Object?>> syncCustomDiarySlots({
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
    required String keyId,
  });
}

/// The server rejected the cached key for the current account key generation.
final class CloudCustomDiaryKeyMismatch implements Exception {
  const CloudCustomDiaryKeyMismatch();
}
