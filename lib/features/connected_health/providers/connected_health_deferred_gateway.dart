part of 'connected_health_provider.dart';

/// Keeps the expensive optional global SQLite/runtime host off the launch
/// path. Native initialization starts after setup on the first dashboard,
/// or from an explicit permission/synchronization action.
final class DeferredConnectedHealthGateway
    implements
        ConnectedHealthGateway,
        ConnectedHealthDailyActivityGateway,
        ConnectedHealthForegroundSyncGateway,
        ConnectedHealthCachedSnapshotGateway,
        ConnectedHealthStartupPermissionGateway,
        ConnectedHealthCancellableSyncGateway,
        NativeOwnedWeightBridge {
  DeferredConnectedHealthGateway({
    required this.ownerId,
    required this.currentOwnerId,
  });

  final String ownerId;
  final String Function() currentOwnerId;
  NativeConnectedHealthGateway? _nativeGateway;
  int _readGeneration = 0;

  Future<NativeConnectedHealthGateway> _native() async {
    final host = GlobalNativeIntegrationHost.instance;
    await host.initialize();
    final flows = host.productFlows;
    if (flows == null) throw StateError('global_product_flows_not_initialized');
    return _nativeGateway ??= NativeConnectedHealthGateway(
      flows,
      ownerId: ownerId,
      currentOwnerId: currentOwnerId,
    );
  }

  @override
  Future<ConnectedHealthSnapshot> load() async {
    // The health page is the explicit entry point for the optional native
    // runtime. Initialising it here prevents a first visit from being falsely
    // rendered as "Unsupported platform" while the host is still deferred.
    // This does not run during app launch; this gateway is only read by the
    // connected-health provider when its page is opened.
    return (await _native()).load();
  }

  @override
  Future<ConnectedHealthSnapshot> loadCachedSnapshot() async =>
      (await _native()).loadCachedSnapshot();

  @override
  Future<ConnectedHealthSnapshot> synchronize() =>
      _readAfterInitialization((native) => native.synchronize());

  @override
  Future<ConnectedHealthSnapshot> synchronizeWithForeground(
    void Function(ConnectedHealthSnapshot snapshot) onForeground,
  ) => _readAfterInitialization(
    (native) => native.synchronizeWithForeground(onForeground),
  );

  @override
  Future<void> cancelSynchronization() async {
    _readGeneration++;
    await (await _native()).cancelSynchronization();
  }

  @override
  Future<ConnectedHealthSnapshot> loadDailyActivity() =>
      _readAfterInitialization((native) => native.loadDailyActivity());

  Future<ConnectedHealthSnapshot> _readAfterInitialization(
    Future<ConnectedHealthSnapshot> Function(NativeConnectedHealthGateway) read,
  ) async {
    // Cancellation can arrive while the optional host is still starting.
    final generation = _readGeneration;
    final native = await _native();
    if (generation != _readGeneration) {
      return const ConnectedHealthSnapshot.unavailable();
    }
    return read(native);
  }

  @override
  Future<ConnectedHealthSnapshot> requestPermissions() async =>
      (await _native()).requestPermissions();

  @override
  Future<ConnectedHealthSnapshot?> requestStartupPermissions() async =>
      (await _native()).requestStartupPermissions();

  @override
  Future<ConnectedHealthSnapshot> requestWeightWritePermission() async =>
      (await _native()).requestWeightWritePermission();

  @override
  Future<bool> ownedWeightWriteAuthorized() async =>
      (await _native()).ownedWeightWriteAuthorized();

  @override
  Future<bool> writeOwnedWeight({
    required String recordId,
    required int version,
    required double kilograms,
    required DateTime observedAt,
  }) async => (await _native()).writeOwnedWeight(
    recordId: recordId,
    version: version,
    kilograms: kilograms,
    observedAt: observedAt,
  );

  @override
  Future<bool> deleteOwnedWeight(String recordId) async =>
      (await _native()).deleteOwnedWeight(recordId);

  @override
  Future<ConnectedHealthSnapshot> revokePermissions() async =>
      (await _native()).revokePermissions();

  @override
  Future<void> openSystemSettings() async =>
      (await _native()).openSystemSettings();
}
