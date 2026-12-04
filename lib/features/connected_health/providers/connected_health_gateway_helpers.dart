part of 'connected_health_provider.dart';

abstract interface class ConnectedHealthGateway {
  Future<ConnectedHealthSnapshot> load();
  Future<ConnectedHealthSnapshot> synchronize();
  Future<ConnectedHealthSnapshot> requestPermissions();
  Future<ConnectedHealthSnapshot> requestWeightWritePermission();
  Future<ConnectedHealthSnapshot> revokePermissions();
  Future<void> openSystemSettings();
}

/// The weight database and health authorization must belong to the same BIL
/// identity, including while the database provider retires an old session.
NativeOwnedWeightBridge? ownedAppleWeightBridgeFor(
  ConnectedHealthGateway gateway,
  String? localOwnerId,
) => switch (gateway) {
  final NativeConnectedHealthGateway native
      when _matchesHealthDatabaseOwner(native.ownerId, localOwnerId) =>
    native,
  final DeferredConnectedHealthGateway deferred
      when _matchesHealthDatabaseOwner(deferred.ownerId, localOwnerId) =>
    deferred,
  _ => null,
};

bool _matchesHealthDatabaseOwner(String gatewayOwner, String? localOwnerId) {
  final databaseOwner = localOwnerId?.trim() ?? '';
  final expected = databaseOwner.isEmpty
      ? OwnerScopedHealthStore.localDeviceOwner
      : databaseOwner;
  return gatewayOwner == expected;
}

/// Matches calendar days from owner-scoped local workout evidence only.
/// Null means eligible workout history is unavailable, never zero workouts.
Future<Set<String>?> readCachedConnectedWorkoutDays(
  ConnectedHealthGateway gateway,
  Set<String> candidateDays,
) async {
  if (candidateDays.isEmpty) return const <String>{};
  final native = switch (gateway) {
    final NativeConnectedHealthGateway direct => direct,
    final DeferredConnectedHealthGateway deferred =>
      deferred._nativeGateway ??
          switch (GlobalNativeIntegrationHost.instance.productFlows) {
            final flows? => NativeConnectedHealthGateway(
              flows,
              ownerId: deferred.ownerId,
              currentOwnerId: deferred.currentOwnerId,
            ),
            null => null,
          },
    _ => null,
  };
  final source = native?._source;
  if (native == null ||
      native._capability?.available != true ||
      source == null ||
      !native._store.isOwnerCurrent ||
      !connectedHealthReadTypesForPlatform(
        defaultTargetPlatform,
      ).contains(HealthDataType.workout) ||
      !native._mayProjectType('workout')) {
    return null;
  }

  try {
    final consent = await native._store.get('connected_health_consent', source);
    if (consent?['readRequested'] != true) return null;
    final tombstones = await native._loadTombstones();
    final matches = <String>{};
    var hasWorkoutEvidence = false;
    for (final row in await native._store.list('health_signals')) {
      if (row['key'] != 'workout' || row['deleted'] == true) continue;
      final GlobalHealthSignal signal;
      try {
        signal = GlobalHealthSignal.fromMap(row);
      } on Object {
        continue;
      }
      final seconds = signal.canonicalValue;
      final start = signal.provenance.observedAt.toLocal();
      if (signal.canonicalUnit != 's' ||
          !seconds.isFinite ||
          seconds <= 0 ||
          seconds > 172800 ||
          start.year < 1900 ||
          start.year > 9999 ||
          !native._isEvidenceFromNativeBridge(signal) ||
          await native._isTombstoned(signal, tombstones: tombstones)) {
        continue;
      }
      hasWorkoutEvidence = true;
      final end = start.add(Duration(milliseconds: (seconds * 1000).ceil()));
      for (
        var day = DateTime(start.year, start.month, start.day);
        day.isBefore(end);
        day = DateTime(day.year, day.month, day.day + 1)
      ) {
        final key = day.toIso8601String().split('T').first;
        if (candidateDays.contains(key)) matches.add(key);
      }
    }
    if (!hasWorkoutEvidence || !native._store.isOwnerCurrent) return null;
    return Set<String>.unmodifiable(matches);
  } on Object {
    return null;
  }
}

/// Bounded activity totals and recent iOS heart/sleep measurements. No
/// permission prompts, historical import, anchor reset, or remote transfer.
abstract interface class ConnectedHealthDailyActivityGateway {
  Future<ConnectedHealthSnapshot> loadDailyActivity();
}

/// Optional iOS progress: verified recent readings, not a completed backfill.
abstract interface class ConnectedHealthForegroundSyncGateway {
  Future<ConnectedHealthSnapshot> synchronizeWithForeground(
    void Function(ConnectedHealthSnapshot snapshot) onForeground,
  );
}

/// Local, consented native evidence only; Android rechecks OS grants but never
/// prompts or reads health records here.
abstract interface class ConnectedHealthCachedSnapshotGateway {
  Future<ConnectedHealthSnapshot> loadCachedSnapshot();
}

/// An initial native sheet is permitted after the user's setup completes.
/// No repeat sheet, settings redirect, or silent grant is inferred here.
abstract interface class ConnectedHealthStartupPermissionGateway {
  Future<ConnectedHealthSnapshot?> requestStartupPermissions();
}

/// Implemented only by gateways that can stop an active native read.  The
/// iOS controller uses this after a foreground deadline or app backgrounding;
/// Android and Bluetooth flows are intentionally not affected.
abstract interface class ConnectedHealthCancellableSyncGateway {
  Future<void> cancelSynchronization();
}

extension _NativeConnectedHealthGatewayHelpers on NativeConnectedHealthGateway {
  Set<String> _androidGrants(Map<String, bool> permissions) => {
    for (final type in connectedHealthReadTypesForPlatform(
      TargetPlatform.android,
    ))
      if (permissions[type.name] == true) type.name,
  };

  bool _mayProjectType(String key) =>
      !_isAndroid || _androidReadTypes?.contains(key) == true;

  bool _canReadAndroidSnapshot(ConnectedHealthSnapshot snapshot) =>
      _androidReadTypes?.isNotEmpty == true &&
      (snapshot.status == ConnectedHealthStatus.ready ||
          snapshot.status == ConnectedHealthStatus.synchronized);

  Future<bool> _androidPermissionsChanged(Set<String>? initial) async {
    final grants = _androidGrants(
      await _bridge.permissions().timeout(const Duration(seconds: 8)),
    );
    final changed = !setEquals(initial, grants);
    _androidReadTypes = grants;
    return changed;
  }

  Future<ConnectedHealthSnapshot> _loadSnapshot({
    required bool cachedOnly,
  }) async {
    if (!_store.isOwnerCurrent) {
      return const ConnectedHealthSnapshot.unavailable();
    }
    final source = _source;
    final capability = _capability;
    if (source == null || capability?.available != true) {
      return const ConnectedHealthSnapshot.unavailable();
    }

    bool? bilReadRequestRecorded;
    try {
      final availability =
          !cachedOnly && _bridge is NativeHealthCapabilityBridge
          ? await (_bridge as NativeHealthCapabilityBridge)
                .availability()
                .timeout(const Duration(seconds: 8))
          : const <String, Object?>{'available': true};
      if (availability['available'] != true) {
        if (_isAndroid) _androidReadTypes = null;
        final status = availability['status']?.toString();
        return ConnectedHealthSnapshot(
          status: status == '2'
              ? ConnectedHealthStatus.updateRequired
              : ConnectedHealthStatus.unavailable,
          platformSource: source,
          availableSources: const <String>[],
          signals: const <ConnectedHealthSignalView>[],
          importedCount: 0,
          lastSyncAt: null,
          failureCode: 'native_health_unavailable',
          availabilityStatus: status,
        );
      }
      final permissions = cachedOnly && !_isAndroid
          ? const <String, bool>{}
          : await _bridge.permissions().timeout(const Duration(seconds: 8));
      if (_isAndroid) {
        _androidReadTypes = _androidGrants(permissions);
      }
      final consentState = await _store.get('connected_health_consent', source);
      final explicitlyRequested = consentState?['readRequested'] == true;
      bilReadRequestRecorded = explicitlyRequested;
      if (cachedOnly && !explicitlyRequested) {
        return ConnectedHealthSnapshot.unavailable(
          bilReadRequestRecorded: false,
          androidReadPermissionGranted: _isAndroid
              ? _androidReadTypes?.isNotEmpty
              : null,
        );
      }
      final stored = explicitlyRequested
          ? await _store.get('connected_health_ui', 'snapshot')
          : null;
      final tombstones = await _loadTombstones();
      final signals = <ConnectedHealthSignalView>[];
      final stepHistory = <ConnectedHealthSignalView>[];
      final retainedSignalMaps = <Map<String, Object?>>[];
      final retainedStepHistoryMaps = <Map<String, Object?>>[];
      final retainedSignalHistoryMaps = <Map<String, Object?>>[];
      var hasVerifiedNativeEvidence = false;
      var removedOutOfScopeSignal = false;
      final readTypes = connectedHealthReadTypesForPlatform(
        defaultTargetPlatform,
      ).map((type) => type.name).toSet();
      for (final raw in stored?['signals'] as List<Object?>? ?? const []) {
        if (raw is! Map) continue;
        final GlobalHealthSignal signal;
        try {
          signal = GlobalHealthSignal.fromMap(Map<String, Object?>.from(raw));
        } on Object {
          // A damaged projection cannot invalidate its measured siblings.
          continue;
        }
        // Old preview/foreign-provider cache rows are not HealthKit evidence.
        // Ignore them for this source without deleting the underlying history.
        if (!_isEvidenceFromNativeBridge(signal)) continue;
        if (signal.deleted ||
            !readTypes.contains(signal.key) ||
            !_mayProjectType(signal.key) ||
            await _isTombstoned(signal, tombstones: tombstones)) {
          removedOutOfScopeSignal = true;
          continue;
        }
        retainedSignalMaps.add(signal.toMap());
        signals.add(ConnectedHealthSignalView.fromSignal(signal));
        hasVerifiedNativeEvidence =
            hasVerifiedNativeEvidence || _isEvidenceFromNativeBridge(signal);
      }
      for (final raw in stored?['stepHistory'] as List<Object?>? ?? const []) {
        if (raw is! Map) continue;
        try {
          final signal = GlobalHealthSignal.fromMap(
            Map<String, Object?>.from(raw),
          );
          if (!_mayProjectType(signal.key)) {
            removedOutOfScopeSignal = true;
            continue;
          }
          if (signal.key != 'steps' ||
              !_isEvidenceFromNativeBridge(signal) ||
              signal.deleted ||
              await _isTombstoned(signal, tombstones: tombstones)) {
            continue;
          }
          retainedStepHistoryMaps.add(signal.toMap());
          stepHistory.add(ConnectedHealthSignalView.fromSignal(signal));
          hasVerifiedNativeEvidence = true;
        } on Object {
          // A corrupt projection must not hide the latest valid snapshot.
        }
      }
      for (final raw
          in stored?['signalHistory'] as List<Object?>? ?? const []) {
        if (raw is! Map) continue;
        try {
          final signal = GlobalHealthSignal.fromMap(
            Map<String, Object?>.from(raw),
          );
          if (!readTypes.contains(signal.key) || !_mayProjectType(signal.key)) {
            removedOutOfScopeSignal = true;
            continue;
          }
          if (!const {
                'heartRate',
                'restingHeartRate',
                'sleep',
                'activeEnergy',
              }.contains(signal.key) ||
              !_isEvidenceFromNativeBridge(signal) ||
              signal.deleted ||
              await _isTombstoned(signal, tombstones: tombstones)) {
            continue;
          }
          retainedSignalHistoryMaps.add(signal.toMap());
          hasVerifiedNativeEvidence = true;
        } on Object {
          // One malformed history row must not hide the remaining records.
        }
      }
      if (stepHistory.isEmpty) {
        stepHistory.addAll(signals.where((signal) => signal.key == 'steps'));
      }
      if (!cachedOnly && removedOutOfScopeSignal && stored != null) {
        await _store.put('connected_health_ui', 'snapshot', <String, Object?>{
          ...stored,
          'signals': retainedSignalMaps,
          'stepHistory': retainedStepHistoryMaps,
          'signalHistory': retainedSignalHistoryMaps,
          'importedCount': retainedSignalMaps.length,
        });
      }
      // HealthKit deliberately does not reveal whether read access was
      // granted or denied. authorizationStatus(for:) reports sharing/write
      // status, so an iOS request must remain indeterminate until records are
      // actually returned. Never present it as granted from that snapshot.
      final granted =
          explicitlyRequested &&
          !_isIos &&
          _androidReadTypes?.isNotEmpty == true;
      final lastSyncRaw = stored?['lastSyncAt'] as String?;
      return ConnectedHealthSnapshot(
        status: cachedOnly && hasVerifiedNativeEvidence
            ? ConnectedHealthStatus.degraded
            : _isIos && explicitlyRequested
            ? (signals.isNotEmpty || stepHistory.isNotEmpty
                  ? ConnectedHealthStatus.synchronized
                  : ConnectedHealthStatus.authorizationRequested)
            : granted
            ? (lastSyncRaw == null
                  ? ConnectedHealthStatus.ready
                  : ConnectedHealthStatus.synchronized)
            : ConnectedHealthStatus.permissionRequired,
        platformSource: source,
        availableSources: <String>[source],
        signals: signals,
        importedCount: removedOutOfScopeSignal
            ? signals.length
            : stored?['importedCount'] as int? ?? signals.length,
        lastSyncAt: lastSyncRaw == null
            ? null
            : DateTime.parse(lastSyncRaw).toLocal(),
        failureCode: cachedOnly && hasVerifiedNativeEvidence
            ? 'health_cached_snapshot_pending_refresh'
            : null,
        availabilityStatus: availability['status']?.toString(),
        deviceVerified: hasVerifiedNativeEvidence,
        stepHistory: List<ConnectedHealthSignalView>.unmodifiable(stepHistory),
        signalHistory: projectConnectedDailyHistory(
          ConnectedDailyHistoryInput(
            samples: [
              for (final row in retainedSignalHistoryMaps)
                GlobalHealthSignal.fromMap(row),
            ],
            asOf: DateTime.now(),
          ),
        ).map(ConnectedHealthSignalView.fromSignal).toList(growable: false),
        bilReadRequestRecorded: explicitlyRequested,
        androidReadPermissionGranted: _isAndroid
            ? _androidReadTypes?.isNotEmpty
            : null,
      );
    } catch (_) {
      if (!_store.isOwnerCurrent) {
        return const ConnectedHealthSnapshot.unavailable();
      }
      if (!cachedOnly) {
        return (await loadCachedSnapshot()).copyWith(
          status: ConnectedHealthStatus.degraded,
          failureCode: 'native_health_status_unavailable',
        );
      }
      if (_isAndroid) _androidReadTypes = null;
      return ConnectedHealthSnapshot(
        status: ConnectedHealthStatus.degraded,
        platformSource: source,
        availableSources: <String>[source],
        signals: const <ConnectedHealthSignalView>[],
        importedCount: 0,
        lastSyncAt: null,
        failureCode: 'native_health_status_unavailable',
        bilReadRequestRecorded: bilReadRequestRecorded,
      );
    }
  }

  Future<List<GlobalHealthSignal>> _retainedProjection(
    String field, {
    ConnectedHealthTombstoneIndex? tombstones,
  }) async {
    final consent = await _store.get('connected_health_consent', _source!);
    if (consent?['readRequested'] != true) return const [];
    final stored = await _store.get('connected_health_ui', 'snapshot');
    final allowed = connectedHealthReadTypesForPlatform(
      defaultTargetPlatform,
    ).map((type) => type.name).toSet();
    final deletedIds = tombstones ?? await _loadTombstones();
    final result = <GlobalHealthSignal>[];
    for (final raw in stored?[field] as List<Object?>? ?? const []) {
      if (raw is! Map) continue;
      try {
        final signal = GlobalHealthSignal.fromMap(
          Map<String, Object?>.from(raw),
        );
        if (!signal.deleted &&
            allowed.contains(signal.key) &&
            _mayProjectType(signal.key) &&
            _isEvidenceFromNativeBridge(signal) &&
            !await _isTombstoned(signal, tombstones: deletedIds)) {
          result.add(signal);
        }
      } on Object {
        // A malformed cache row is not permission to invent a reading.
      }
    }
    return result;
  }

  NativeHealthBridge get _bridge =>
      _isIos ? _flows.appleHealth.bridge : _flows.healthConnect.bridge;

  bool _isEvidenceFromNativeBridge(GlobalHealthSignal signal) =>
      signal.provenance.providerId == _bridge.id;

  // Snapshot tombstones once per projection, not once per contributing sample.
  // A daily mean may represent thousands of readings. Keep deletions honored
  // without introducing thousands of serial SQLite calls on dashboard resume.
  Future<ConnectedHealthTombstoneIndex> _loadTombstones() =>
      ConnectedHealthTombstoneIndex.load(_store);

  Future<bool> _isTombstoned(
    GlobalHealthSignal signal, {
    ConnectedHealthTombstoneIndex? tombstones,
  }) async {
    final index = tombstones ?? await _loadTombstones();
    final provider = signal.provenance.providerId;
    final parent = signal.attributes['parentRecordId'];
    final sourceSessionIds = signal.attributes['sourceSessionIds'];
    return index.containsAny(<String>{
      '$provider:${signal.provenance.recordId}',
      if (parent is String) '$provider:$parent',
      if (sourceSessionIds is List)
        for (final id in sourceSessionIds.whereType<String>()) '$provider:$id',
    });
  }

  List<GlobalHealthSignal> _selectRepresentativeSignals(
    List<GlobalHealthSignal> records,
  ) {
    const priority = <String>[
      'steps',
      'sleep',
      'heartRate',
      'restingHeartRate',
      'activeEnergy',
      'weight',
    ];
    final byKey = <String, GlobalHealthSignal>{};
    for (final signal in records) {
      if (BilHealthScope.excludesKey(signal.key)) continue;
      byKey.update(
        signal.key,
        (current) => _preferRepresentativeSignal(current, signal),
        ifAbsent: () => signal,
      );
    }
    final selected = <GlobalHealthSignal>[];
    for (final key in priority) {
      final signal = byKey[key];
      if (signal != null) selected.add(signal);
    }
    for (final entry in byKey.entries) {
      if (!priority.contains(entry.key)) selected.add(entry.value);
    }
    return selected.take(8).toList(growable: false);
  }

  GlobalHealthSignal _preferRepresentativeSignal(
    GlobalHealthSignal current,
    GlobalHealthSignal candidate,
  ) {
    // Refresh only metadata for the exact same measured sleep projection.
    // Legacy cached projections dropped native device evidence. A timestamp
    // tie must not keep that incomplete cache over the canonical store's
    // freshly reconstructed attributes. Different identities, device/source
    // provenance, confidence, units or measurements retain the existing rule.
    if (current.key == 'sleep' &&
        current.identity == candidate.identity &&
        current.canonicalValue == candidate.canonicalValue &&
        current.canonicalUnit == candidate.canonicalUnit &&
        current.deleted == candidate.deleted &&
        current.provenance.sourceId == candidate.provenance.sourceId &&
        current.provenance.deviceId == candidate.provenance.deviceId &&
        current.provenance.timeZoneId == candidate.provenance.timeZoneId &&
        current.provenance.observedAt == candidate.provenance.observedAt &&
        current.provenance.confidence == candidate.provenance.confidence) {
      return candidate;
    }
    return HealthSignalConflictResolver.prefer(current, candidate);
  }
}
