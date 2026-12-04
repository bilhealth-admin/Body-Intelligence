import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../global_platform/fitness_devices/ble_fitness_device_platform.dart';
import '../../global_platform/fitness_devices/native_ble_fitness_bridge.dart';
import '../../global_platform/fitness_devices/fitness_ble_release_policy.dart';
import '../../global_platform/core/global_platform_core.dart';
import '../../global_platform/persistence/owner_scoped_health_store.dart';
import '../../global_platform/product/global_product_access.dart';
import 'connected_health_provider.dart';

enum FitnessDeviceConnectionStatus {
  unavailable,
  idle,
  requestingPermission,
  scanning,
  connecting,
  connected,
  failed,
}

typedef FitnessDeviceReading = ({
  String kind,
  double value,
  String unit,
  DateTime observedAt,
});

final class FitnessDeviceSnapshot {
  const FitnessDeviceSnapshot({
    required this.status,
    this.devices = const <BlePeripheral>[],
    this.connectedDeviceId,
    this.failureCode,
    this.measurements = const <Map<String, Object?>>[],
    this.lastMeasurementAt,
    this.batteryPercent,
  });

  final FitnessDeviceConnectionStatus status;
  final List<BlePeripheral> devices;
  final String? connectedDeviceId;
  final String? failureCode;
  final List<Map<String, Object?>> measurements;
  final DateTime? lastMeasurementAt;
  final int? batteryPercent;

  bool get supported => status != FitnessDeviceConnectionStatus.unavailable;
}

final fitnessBleBridgeProvider = Provider<BleFitnessBridge>(
  (_) => MethodChannelBleFitnessBridge(),
);

final fitnessDeviceStoreProvider = Provider<GlobalDurableStore?>((ref) {
  try {
    return ref.read(globalProductFlowsProvider).store;
  } on Object {
    // The global product runtime is optional in widget tests and shells.
    return null;
  }
});

final fitnessDeviceProvider =
    StateNotifierProvider<FitnessDeviceController, FitnessDeviceSnapshot>((
      ref,
    ) {
      return FitnessDeviceController(
        ref.watch(fitnessBleBridgeProvider),
        store: ref.watch(fitnessDeviceStoreProvider),
        ownerVisit: ref.watch(connectedHealthOwnerVisitProvider),
      );
    });

final class FitnessDeviceController
    extends StateNotifier<FitnessDeviceSnapshot> {
  FitnessDeviceController(
    this._bridge, {
    GlobalDurableStore? store,
    ConnectedHealthOwnerVisit? ownerVisit,
  }) : _store = store,
       _ownerVisit = ownerVisit,
       _measurementStore = store == null || ownerVisit == null
           ? null
           : OwnerScopedHealthStore(
               inner: store,
               ownerId: ownerVisit.ownerId,
               readCurrentOwnerId: ownerVisit.requireCurrentOwnerId,
             ),
       super(
         FitnessDeviceSnapshot(
           status: fitnessBleAvailableOnCurrentPlatform
               ? FitnessDeviceConnectionStatus.idle
               : FitnessDeviceConnectionStatus.unavailable,
         ),
       ) {
    _restoreLocalRegistry();
  }

  final BleFitnessBridge _bridge;
  final GlobalDurableStore? _store;
  final ConnectedHealthOwnerVisit? _ownerVisit;
  final OwnerScopedHealthStore? _measurementStore;

  bool get _isCurrent => mounted && (_ownerVisit?.isCurrent ?? true);
  final Set<String> _seenSamples = <String>{};
  final _lastReadings = <String, FitnessDeviceReading>{};

  FitnessDeviceReading? lastReadingFor(String deviceId) =>
      _isCurrent ? _lastReadings[deviceId] : null;

  bool _rememberReadings(String deviceId, Iterable<Object?> packets) {
    final previous = _lastReadings[deviceId];
    var latest = previous;
    for (final packet in packets.whereType<Map<Object?, Object?>>()) {
      final kind = packet['kind'];
      final value = packet['value'];
      final unit = packet['unit'];
      final rawTime = packet['observedAt'];
      if (kind is! String ||
          unit is! String ||
          value is! num ||
          rawTime is! String ||
          !value.isFinite) {
        continue;
      }
      final policy = BleMeasurementPolicy.supported[kind];
      final observedAt = DateTime.tryParse(rawTime);
      if (policy == null ||
          unit != policy.canonicalUnit ||
          value < policy.minimum ||
          value > policy.maximum ||
          observedAt == null) {
        continue;
      }
      if (latest != null && !observedAt.isAfter(latest.observedAt)) continue;
      latest = (
        kind: kind,
        value: value.toDouble(),
        unit: unit,
        observedAt: observedAt.toUtc(),
      );
    }
    if (latest == null || latest == previous) return false;
    _lastReadings[deviceId] = latest;
    return true;
  }

  Future<void> _restoreLocalRegistry() async {
    final store = _store;
    if (store == null || !_isCurrent || !state.supported) return;
    final rows = await store.list('connected_fitness_devices');
    if (!_isCurrent) return;
    final devices = <BlePeripheral>[];
    for (final row in rows) {
      final id = row['id'] as String?;
      if (id == null) continue;
      final profiles = <BleFitnessProfile>{
        for (final name in row['profiles'] as List<Object?>? ?? const [])
          if (BleFitnessProfile.values.asNameMap().containsKey('$name'))
            BleFitnessProfile.values.byName('$name'),
      }.intersection(bleFitnessProfiles);
      if (profiles.isEmpty) continue;
      Map<String, Object?>? saved;
      try {
        saved = await _measurementStore?.get(
          OwnerScopedHealthStore.fitnessDeviceMeasurementsBucket,
          id,
        );
      } on StateError {
        if (!_isCurrent) return;
        rethrow;
      }
      if (!_isCurrent) return;
      final measurements = saved?['measurements'];
      if (measurements is List) _rememberReadings(id, measurements);
      devices.add(
        BlePeripheral(
          id: id,
          name: row['name'] as String? ?? 'Fitness device',
          firmwareVersion: row['firmwareVersion'] as String? ?? 'unknown',
          manufacturer: row['manufacturer'] as String? ?? 'unknown',
          profiles: profiles,
        ),
      );
    }
    if (devices.isNotEmpty &&
        _isCurrent &&
        state.status == FitnessDeviceConnectionStatus.idle &&
        state.devices.isEmpty) {
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.idle,
        devices: devices,
      );
    }
  }

  Future<void> scan() async {
    if (!_isCurrent || !state.supported) return;
    state = FitnessDeviceSnapshot(
      status: FitnessDeviceConnectionStatus.requestingPermission,
      devices: state.devices,
    );
    try {
      await _bridge.requestPermissions();
      if (!_isCurrent) return;
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.scanning,
        devices: state.devices,
      );
      final devices = <BlePeripheral>[
        for (final device in await _bridge.discover(const Duration(seconds: 6)))
          if (device.profiles.intersection(bleFitnessProfiles).isNotEmpty)
            BlePeripheral(
              id: device.id,
              name: device.name,
              profiles: device.profiles.intersection(bleFitnessProfiles),
              firmwareVersion: device.firmwareVersion,
              manufacturer: device.manufacturer,
            ),
      ];
      if (!_isCurrent) return;
      final store = _store;
      if (store != null) {
        for (final device in devices) {
          await store
              .put('connected_fitness_devices', device.id, <String, Object?>{
                'id': device.id,
                'name': device.name,
                'firmwareVersion': device.firmwareVersion,
                'manufacturer': device.manufacturer,
                'profiles': device.profiles
                    .map((profile) => profile.name)
                    .toList(),
                'lastSeenAt': DateTime.now().toUtc().toIso8601String(),
              });
          if (!_isCurrent) return;
        }
      }
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.idle,
        devices: devices,
      );
    } catch (error) {
      if (!_isCurrent) return;
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.failed,
        devices: state.devices,
        failureCode: _bleFailureCode(error),
      );
    }
  }

  Future<void> connect(BlePeripheral peripheral) async {
    if (!_isCurrent || !state.supported) return;
    final profiles = peripheral.profiles.intersection(bleFitnessProfiles);
    if (profiles.isEmpty) {
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.failed,
        devices: state.devices,
        failureCode: 'unsupported_fitness_device',
      );
      return;
    }
    final fitnessPeripheral = BlePeripheral(
      id: peripheral.id,
      name: peripheral.name,
      profiles: profiles,
      firmwareVersion: peripheral.firmwareVersion,
      manufacturer: peripheral.manufacturer,
    );
    state = FitnessDeviceSnapshot(
      status: FitnessDeviceConnectionStatus.connecting,
      devices: state.devices,
    );
    try {
      // Reconnecting a saved device after relaunch/revocation must also use
      // the native permission flow; a previous scan is not a lasting grant.
      await _bridge.requestPermissions();
      if (!_isCurrent) return;
      await _bridge.pair(peripheral.id);
      if (!_isCurrent) return;
      final bridge = _bridge;
      final managedBridge = bridge is ManagedBleFitnessBridge ? bridge : null;
      final status = managedBridge != null
          ? await managedBridge.deviceStatus(peripheral.id)
          : const <String, Object?>{};
      if (!_isCurrent) return;
      if (managedBridge != null && status['connected'] != true) {
        throw StateError('ble_connection_not_verified');
      }
      final battery = status['batteryPercent'] as int?;
      final receivedAt = DateTime.now().toUtc();
      final packets = await _bridge.readMeasurements(
        peripheral: fitnessPeripheral,
        asOf: receivedAt,
      );
      if (!_isCurrent) return;
      final accepted = packets
          .map((packet) => _normalizeDisplayPacket(packet, receivedAt))
          .whereType<Map<String, Object?>>()
          .toList(growable: false);
      final hasNewReading = _rememberReadings(peripheral.id, accepted);
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.connected,
        devices: state.devices,
        connectedDeviceId: peripheral.id,
        measurements: accepted,
        lastMeasurementAt: accepted.isEmpty ? null : receivedAt,
        batteryPercent: battery?.clamp(0, 100).toInt(),
      );
      await _store?.put(
        'connected_fitness_device_state',
        peripheral.id,
        <String, Object?>{
          'connected': true,
          'connectedAt': DateTime.now().toUtc().toIso8601String(),
        },
      );
      if (hasNewReading && _isCurrent) {
        await _measurementStore?.put(
          OwnerScopedHealthStore.fitnessDeviceMeasurementsBucket,
          peripheral.id,
          <String, Object?>{
            'lastMeasurementAt': receivedAt.toIso8601String(),
            'measurements': accepted,
          },
        );
      }
    } catch (error) {
      if (!_isCurrent) return;
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.failed,
        devices: state.devices,
        failureCode: _bleFailureCode(error),
      );
    }
  }

  Future<void> refreshMeasurements([BlePeripheral? peripheral]) async {
    if (!_isCurrent || !state.supported) return;
    final id = state.connectedDeviceId;
    var device = peripheral;
    if (device == null) {
      for (final candidate in state.devices) {
        if (candidate.id == id) {
          device = candidate;
          break;
        }
      }
    }
    if (id == null || device == null || device.id != id) return;
    try {
      final receivedAt = DateTime.now().toUtc();
      final packets = await _bridge.readMeasurements(
        peripheral: device,
        asOf: receivedAt,
      );
      if (!_isCurrent || state.connectedDeviceId != id) return;
      final accepted = packets
          .map((packet) => _normalizeDisplayPacket(packet, receivedAt))
          .whereType<Map<String, Object?>>()
          .toList(growable: false);
      final hasNewReading = _rememberReadings(id, accepted);
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.connected,
        devices: state.devices,
        connectedDeviceId: id,
        measurements: accepted,
        lastMeasurementAt: accepted.isEmpty ? null : receivedAt,
        batteryPercent: state.batteryPercent,
      );
      if (hasNewReading && _isCurrent) {
        await _measurementStore?.put(
          OwnerScopedHealthStore.fitnessDeviceMeasurementsBucket,
          id,
          <String, Object?>{
            'lastMeasurementAt': receivedAt.toIso8601String(),
            'measurements': accepted,
          },
        );
      }
    } catch (error) {
      if (!_isCurrent || state.connectedDeviceId != id) return;
      final failureCode = _bleFailureCode(error);
      // A failed measurement operation no longer provides evidence of a live
      // GATT connection. Never leave the device green/connected on stale data.
      await _store?.put('connected_fitness_device_state', id, <String, Object?>{
        'connected': false,
        'disconnectedAt': DateTime.now().toUtc().toIso8601String(),
        'failureCode': failureCode,
      });
      if (!_isCurrent || state.connectedDeviceId != id) return;
      state = FitnessDeviceSnapshot(
        status: FitnessDeviceConnectionStatus.failed,
        devices: state.devices,
        measurements: state.measurements,
        lastMeasurementAt: state.lastMeasurementAt,
        batteryPercent: state.batteryPercent,
        failureCode: failureCode,
      );
    }
  }

  Map<String, Object?>? _normalizeDisplayPacket(
    Map<String, Object?> packet,
    DateTime receivedAt,
  ) {
    final kind = packet['kind'] as String?;
    final value = packet['value'];
    final unit = packet['unit'] as String?;
    final sampleId = packet['sampleId'] as String?;
    final observedAt = DateTime.tryParse(packet['observedAt'] as String? ?? '');
    if (kind == null || value is! num || unit == null || sampleId == null) {
      return null;
    }
    final policy = BleMeasurementPolicy.supported[kind];
    if (policy == null ||
        observedAt == null ||
        _seenSamples.contains(sampleId)) {
      return null;
    }
    if (observedAt.toUtc().isAfter(
          receivedAt.add(const Duration(minutes: 5)),
        ) ||
        observedAt.toUtc().isBefore(
          receivedAt.subtract(const Duration(days: 7)),
        )) {
      return null;
    }
    var numeric = value.toDouble();
    if (kind == 'weight' && unit == 'lb') {
      numeric /= 2.2046226218;
    } else if (unit != policy.canonicalUnit) {
      return null;
    }
    if (!numeric.isFinite ||
        numeric < policy.minimum ||
        numeric > policy.maximum) {
      return null;
    }
    _seenSamples.add(sampleId);
    return Map<String, Object?>.unmodifiable(<String, Object?>{
      ...packet,
      'value': numeric,
      'unit': policy.canonicalUnit,
      'observedAt': observedAt.toUtc().toIso8601String(),
    });
  }

  Future<void> disconnect() async {
    if (!_isCurrent || !state.supported) return;
    final id = state.connectedDeviceId;
    if (id != null) await _bridge.disconnect(id);
    if (!_isCurrent) return;
    if (id != null) {
      await _store?.put('connected_fitness_device_state', id, <String, Object?>{
        'connected': false,
        'disconnectedAt': DateTime.now().toUtc().toIso8601String(),
      });
    }
    if (!_isCurrent) return;
    state = FitnessDeviceSnapshot(
      status: FitnessDeviceConnectionStatus.idle,
      devices: state.devices,
    );
  }

  Future<void> removeDevice(String peripheralId) async {
    if (!_isCurrent || !state.supported) return;
    try {
      await _bridge.disconnect(peripheralId);
      if (!_isCurrent) return;
      final bridge = _bridge;
      final managedBridge = bridge is ManagedBleFitnessBridge ? bridge : null;
      await managedBridge?.forget(peripheralId);
      if (!_isCurrent) return;
      await _store?.remove('connected_fitness_devices', peripheralId);
      if (!_isCurrent) return;
      await _store?.remove('connected_fitness_device_state', peripheralId);
      if (!_isCurrent) return;
      await _measurementStore?.remove(
        OwnerScopedHealthStore.fitnessDeviceMeasurementsBucket,
        peripheralId,
      );
    } on StateError {
      if (!_isCurrent) return;
      rethrow;
    }
    if (!_isCurrent) return;
    _seenSamples.removeWhere((sample) => sample.startsWith('$peripheralId:'));
    _lastReadings.remove(peripheralId);
    state = FitnessDeviceSnapshot(
      status: FitnessDeviceConnectionStatus.idle,
      devices: state.devices
          .where((device) => device.id != peripheralId)
          .toList(growable: false),
    );
  }
}

String _bleFailureCode(Object error) => switch (error) {
  PlatformException(code: final code) => code,
  StateError(message: final message) => message,
  _ => error.runtimeType.toString(),
};
