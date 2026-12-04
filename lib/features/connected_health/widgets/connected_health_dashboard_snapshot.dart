part of 'connected_health_card.dart';

enum _DashboardSyncOutcome {
  completed,
  partial,
  noRecords,
  noNewRecords,
  accessNeeded,
  failed,
}

bool _newerDashboardRead(DateTime? current, DateTime? previous) =>
    current != null && (previous == null || current.isAfter(previous));

bool _dashboardHealthNeedsAccess(ConnectedHealthSnapshot snapshot) =>
    snapshot.status == ConnectedHealthStatus.permissionRequired ||
    snapshot.status == ConnectedHealthStatus.permissionDenied ||
    snapshot.androidReadPermissionGranted == false;

_DashboardSyncOutcome _dashboardHealthReadOutcome(
  ConnectedHealthSnapshot? before,
  ConnectedHealthSnapshot? after,
) {
  if (after == null) return _DashboardSyncOutcome.failed;
  if (_dashboardHealthNeedsAccess(after)) {
    return _DashboardSyncOutcome.accessNeeded;
  }
  if (after.failureCode == 'health_history_sync_incomplete') {
    return _DashboardSyncOutcome.partial;
  }
  if (after.failureCode == 'health_sync_empty_result_cache_preserved') {
    return _DashboardSyncOutcome.noNewRecords;
  }
  if (after.failureCode != null ||
      !_newerDashboardRead(after.lastSyncAt, before?.lastSyncAt)) {
    return _DashboardSyncOutcome.failed;
  }
  if (after.status == ConnectedHealthStatus.authorizationRequested ||
      (after.status == ConnectedHealthStatus.synchronized &&
          ![
            ...after.signals,
            ...after.stepHistory,
            ...after.signalHistory,
          ].any(liveHealthWatchSignalIsActual))) {
    // Apple Health intentionally gives the same empty result for unavailable
    // records and a declined read grant. Never infer a denial here.
    return _DashboardSyncOutcome.noRecords;
  }
  return after.status == ConnectedHealthStatus.synchronized &&
          after.deviceVerified
      ? _DashboardSyncOutcome.completed
      : _DashboardSyncOutcome.failed;
}

_DashboardSyncOutcome _dashboardBleReadOutcome(
  FitnessDeviceSnapshot before,
  FitnessDeviceSnapshot after,
) {
  if (identical(before, after) ||
      after.status != FitnessDeviceConnectionStatus.connected ||
      before.connectedDeviceId != after.connectedDeviceId ||
      after.failureCode != null) {
    return _DashboardSyncOutcome.failed;
  }
  if (after.measurements.isEmpty) return _DashboardSyncOutcome.noRecords;
  return _newerDashboardRead(after.lastMeasurementAt, before.lastMeasurementAt)
      ? _DashboardSyncOutcome.completed
      : _DashboardSyncOutcome.failed;
}

_DashboardSyncOutcome _combineDashboardSyncOutcomes(
  List<_DashboardSyncOutcome> outcomes,
) {
  if (outcomes.every((item) => item == outcomes.first)) return outcomes.first;
  if (outcomes.contains(_DashboardSyncOutcome.completed) ||
      outcomes.contains(_DashboardSyncOutcome.partial)) {
    return _DashboardSyncOutcome.partial;
  }
  if (outcomes.contains(_DashboardSyncOutcome.accessNeeded)) {
    return _DashboardSyncOutcome.accessNeeded;
  }
  if (outcomes.every(
    (item) =>
        item == _DashboardSyncOutcome.noRecords ||
        item == _DashboardSyncOutcome.noNewRecords,
  )) {
    return _DashboardSyncOutcome.noNewRecords;
  }
  return _DashboardSyncOutcome.failed;
}

bool _dashboardBleIsConnected(FitnessDeviceSnapshot snapshot) =>
    snapshot.status == FitnessDeviceConnectionStatus.connected &&
    snapshot.connectedDeviceId?.trim().isNotEmpty == true;

@visibleForTesting
ConnectedHealthSnapshot dashboardWatchSnapshot(
  ConnectedHealthSnapshot snapshot,
  FitnessDeviceSnapshot fitnessDevices,
) {
  if (!_dashboardBleIsConnected(fitnessDevices)) return snapshot;

  ConnectedHealthSignalView? latestHeartRate;
  DateTime? scaleSyncAt;
  for (final packet in fitnessDevices.measurements) {
    final kind = packet['kind'];
    final policy = BleMeasurementPolicy.supported[kind];
    if (policy == null || packet['unit'] != policy.canonicalUnit) continue;
    final value = packet['value'];
    final observedAt = DateTime.tryParse('${packet['observedAt'] ?? ''}');
    if (value is! num ||
        !value.toDouble().isFinite ||
        observedAt == null ||
        value < policy.minimum ||
        value > policy.maximum) {
      continue;
    }
    if (kind == 'weight' || kind == 'body_fat') {
      // The controller only stamps a batch after accepting measurements.
      if (fitnessDevices.failureCode == null) {
        scaleSyncAt = fitnessDevices.lastMeasurementAt;
      }
      continue;
    }
    if (kind != 'heart_rate') continue;
    final candidate = ConnectedHealthSignalView(
      key: 'heartRate',
      value: value.toDouble(),
      unit: 'bpm',
      source: 'ble:${fitnessDevices.connectedDeviceId}',
      observedAt: observedAt.toUtc(),
      confidence: 1,
      attributes: const <String, Object?>{
        'transport': 'ble',
        'wearableKind': 'ble_fitness_sensor',
      },
    );
    if (latestHeartRate == null ||
        candidate.observedAt.isAfter(latestHeartRate.observedAt)) {
      latestHeartRate = candidate;
    }
  }
  const bleSource = 'Bluetooth fitness device';
  final baseUsable = liveHealthWatchCanShowMetrics(snapshot);
  final availableSources = <String>{
    if (baseUsable)
      ...snapshot.availableSources.where((source) => source.trim().isNotEmpty),
    bleSource,
  }.toList(growable: false);
  final baseLastSync = baseUsable ? snapshot.lastSyncAt : null;
  final heartRateAt = latestHeartRate?.observedAt;
  final bleSyncAt = _newerDashboardRead(scaleSyncAt, heartRateAt)
      ? scaleSyncAt
      : heartRateAt;
  final latestSync = _newerDashboardRead(bleSyncAt, baseLastSync)
      ? bleSyncAt
      : baseLastSync;
  return ConnectedHealthSnapshot(
    status: latestHeartRate == null
        ? baseUsable
              ? snapshot.status
              : ConnectedHealthStatus.ready
        : ConnectedHealthStatus.synchronized,
    platformSource:
        baseUsable && snapshot.platformSource?.trim().isNotEmpty == true
        ? snapshot.platformSource
        : bleSource,
    availableSources: availableSources,
    signals: <ConnectedHealthSignalView>[
      if (baseUsable) ...snapshot.signals,
      ?latestHeartRate,
    ],
    importedCount: baseUsable ? snapshot.importedCount : 0,
    lastSyncAt: latestSync,
    failureCode: null,
    availabilityStatus: null,
    deviceVerified: true,
    stepHistory: baseUsable
        ? snapshot.stepHistory
        : const <ConnectedHealthSignalView>[],
  );
}
