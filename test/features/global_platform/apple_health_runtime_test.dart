import 'dart:async';

import 'package:body_intelligence_log/features/global_platform/health_data/apple_health_platform.dart';

import 'global_platform_test_support.dart';

final class _BurstAppleBridge implements NativeHealthBridge {
  _BurstAppleBridge(this.recordCount);

  final int recordCount;
  final receivedAnchors = <String?>[];

  @override
  String get id => 'bil/apple_health';

  @override
  Future<void> delete(List<String> recordIds) async {}

  @override
  Future<Map<String, bool>> permissions() async => const {};

  @override
  Future<NativeHealthPage> readChanges({
    required String? anchor,
    required DateTime asOf,
    required Set<String> types,
  }) async {
    receivedAnchors.add(anchor);
    return NativeHealthPage(
      records: [
        for (var index = 0; index < recordCount; index++)
          NativeHealthRecord(
            id: 'weight-$index',
            type: HealthDataType.weight,
            value: 80 + (index / 1000),
            unit: 'kg',
            observedAt: asOf.subtract(Duration(minutes: index + 1)),
            sourceId: 'healthkit',
            deviceId: 'watch',
            confidence: 1,
            providerId: id,
          ),
      ],
      deletedIds: const [],
      nextAnchor: 'burst-complete',
      hasMore: false,
    );
  }

  @override
  Future<void> request(Set<String> types, {required bool write}) async {}

  @override
  Future<void> write(List<GlobalHealthSignal> signals) async {}
}

final class _HangingCancellableAppleBridge
    implements NativeHealthBridge, NativeHealthCancellableReadBridge {
  final Completer<NativeHealthPage> pendingRead = Completer<NativeHealthPage>();
  int cancellations = 0;

  @override
  String get id => 'bil/apple_health';

  @override
  Future<void> cancelReadChanges() async {
    cancellations++;
  }

  @override
  Future<void> delete(List<String> recordIds) async {}

  @override
  Future<Map<String, bool>> permissions() async => const {};

  @override
  Future<NativeHealthPage> readChanges({
    required String? anchor,
    required DateTime asOf,
    required Set<String> types,
  }) => pendingRead.future;

  @override
  Future<void> request(Set<String> types, {required bool write}) async {}

  @override
  Future<void> write(List<GlobalHealthSignal> signals) async {}
}

final class _RecordingAppleBridge implements NativeHealthBridge {
  int writes = 0;
  @override
  String get id => 'bil/apple_health';
  @override
  Future<void> delete(List<String> recordIds) async {}
  @override
  Future<Map<String, bool>> permissions() async => const {};
  @override
  Future<NativeHealthPage> readChanges({
    required String? anchor,
    required DateTime asOf,
    required Set<String> types,
  }) async => const NativeHealthPage(
    records: [],
    deletedIds: [],
    nextAnchor: null,
    hasMore: false,
  );
  @override
  Future<void> request(Set<String> types, {required bool write}) async {}
  @override
  Future<void> write(List<GlobalHealthSignal> signals) async {
    writes++;
  }
}

final class _InterruptAfterSignalStore implements GlobalDurableStore {
  final _store = InMemoryGlobalStore();
  final String signalKey;
  _InterruptAfterSignalStore(this.signalKey);
  bool interruptAfterSignal = true;
  bool cancelled = false;

  @override
  Future<void> put(
    String bucket,
    String key,
    Map<String, Object?> value,
  ) async {
    await _store.put(bucket, key, value);
    if (interruptAfterSignal &&
        bucket == 'health_signals' &&
        key == signalKey) {
      cancelled = true;
    }
  }

  @override
  Future<Map<String, Object?>?> get(String bucket, String key) =>
      _store.get(bucket, key);

  @override
  Future<List<Map<String, Object?>>> list(String bucket) => _store.list(bucket);

  @override
  Future<void> remove(String bucket, String key) => _store.remove(bucket, key);

  @override
  Future<void> clear(String bucket) => _store.clear(bucket);
}

void main() {
  test('health bridge performs permissioned anchored normalization', () async {
    final store = InMemoryGlobalStore();
    final runtime = UnifiedHealthDataRuntime(
      bridges: [TestHealthBridge()],
      store: store,
      audit: InMemoryGlobalAuditSink(),
    );
    final out = await runtime.synchronize(
      asOf: DateTime.utc(2026),
      consent: GlobalConsentGrant(
        scope: 'health.read',
        state: GlobalConsentState.granted,
        updatedAt: DateTime.utc(2026),
      ),
    );
    expect(out.single.canonicalValue, closeTo(100, 0.001));
    expect((await store.get('health_anchor', 'test-health'))?['anchor'], 'a1');
  });

  test(
    'health persistence yields an event turn before a large sync completes',
    () async {
      final runtime = UnifiedHealthDataRuntime(
        bridges: [_BurstAppleBridge(32)],
        store: InMemoryGlobalStore(),
        audit: InMemoryGlobalAuditSink(),
      );
      var completed = false;
      var uiTurnObservedBeforeCompletion = false;
      Timer.run(() {
        uiTurnObservedBeforeCompletion = !completed;
      });

      await runtime
          .synchronize(
            asOf: DateTime.utc(2026, 9, 13, 20),
            consent: GlobalConsentGrant(
              scope: 'apple_health_read',
              state: GlobalConsentState.granted,
              updatedAt: DateTime.utc(2026, 9, 13, 20),
            ),
            types: const {HealthDataType.weight},
          )
          .whenComplete(() => completed = true);
      await Future<void>.delayed(Duration.zero);

      expect(uiTurnObservedBeforeCompletion, isTrue);
    },
  );

  test(
    'stalled Apple Health reads hit a foreground deadline and cancel natively',
    () async {
      final bridge = _HangingCancellableAppleBridge();
      final runtime = UnifiedHealthDataRuntime(
        bridges: [bridge],
        store: InMemoryGlobalStore(),
        audit: InMemoryGlobalAuditSink(),
        appleReadTimeout: const Duration(milliseconds: 25),
      );

      await expectLater(
        runtime.synchronize(
          asOf: DateTime.utc(2026, 9, 14, 8),
          consent: GlobalConsentGrant(
            scope: 'apple_health_read',
            state: GlobalConsentState.granted,
            updatedAt: DateTime.utc(2026, 9, 14, 8),
          ),
          types: const {HealthDataType.weight},
        ),
        throwsA(isA<TimeoutException>()),
      );

      expect(bridge.cancellations, 1);
    },
  );

  test(
    'cancelled Apple Health write leaves the old anchor and replays safely',
    () async {
      final asOf = DateTime.utc(2026, 9, 14, 8);
      final bridge = _BurstAppleBridge(1);
      final identity = '${bridge.id}:weight-0:weight';
      final store = _InterruptAfterSignalStore(identity);
      final runtime = UnifiedHealthDataRuntime(
        bridges: [bridge],
        store: store,
        audit: InMemoryGlobalAuditSink(),
      );
      final consent = GlobalConsentGrant(
        scope: 'apple_health_read',
        state: GlobalConsentState.granted,
        updatedAt: asOf,
      );
      const previousAnchor = {'anchor': 'prior-page', 'scope': 'weight'};
      await store.put('health_anchor', bridge.id, previousAnchor);
      final cachedSignal = GlobalHealthSignal(
        key: 'steps',
        canonicalValue: 731,
        canonicalUnit: 'count',
        provenance: GlobalProvenance(
          providerId: bridge.id,
          sourceId: 'healthkit',
          recordId: 'cached-steps',
          observedAt: asOf.subtract(const Duration(hours: 1)),
          confidence: 1,
        ),
      );
      await store.put(
        'health_signals',
        cachedSignal.identity,
        cachedSignal.toMap(),
      );
      Future<List<GlobalHealthSignal>> synchronize() => runtime.synchronize(
        asOf: asOf,
        consent: consent,
        types: const {HealthDataType.weight},
        canContinue: () async => !store.cancelled,
      );

      await expectLater(synchronize(), throwsStateError);
      expect(store.cancelled, isTrue);
      expect(await store.get('health_anchor', bridge.id), previousAnchor);
      expect(await store.get('health_seen', identity), isNull);
      expect(
        (await store.get('health_signals', identity))?['canonicalValue'],
        80,
      );
      expect(
        await store.get('health_signals', cachedSignal.identity),
        cachedSignal.toMap(),
      );

      store
        ..interruptAfterSignal = false
        ..cancelled = false;
      final replay = await synchronize();
      expect(replay.single.identity, identity);
      expect(await store.get('health_seen', identity), isNotNull);
      expect(await store.list('health_signals'), hasLength(2));
      expect(
        (await store.get('health_anchor', bridge.id))?['anchor'],
        'burst-complete',
      );
      expect(await synchronize(), isEmpty);
      expect(bridge.receivedAnchors, [
        'prior-page',
        'prior-page',
        'burst-complete',
      ]);
    },
  );

  for (final missing in [true, false]) {
    test(
      'replayed Apple Health records repair a legacy ${missing ? 'missing' : 'stale'} signal',
      () async {
        final asOf = DateTime.utc(2026, 9, 14, 8);
        final bridge = _BurstAppleBridge(1);
        final store = InMemoryGlobalStore();
        final runtime = UnifiedHealthDataRuntime(
          bridges: [bridge],
          store: store,
          audit: InMemoryGlobalAuditSink(),
        );
        final consent = GlobalConsentGrant(
          scope: 'apple_health_read',
          state: GlobalConsentState.granted,
          updatedAt: asOf,
        );
        final observedAt = asOf.subtract(const Duration(minutes: 1));
        final identity = '${bridge.id}:weight-0:weight';
        await store.put('health_seen', identity, {
          'identity': identity,
          'fingerprint': '80.0:kg:${observedAt.toIso8601String()}:false',
          'updatedAt': observedAt.toIso8601String(),
        });
        if (!missing) {
          final stale = GlobalHealthSignal(
            key: 'weight',
            canonicalValue: 79,
            canonicalUnit: 'kg',
            provenance: GlobalProvenance(
              providerId: bridge.id,
              sourceId: 'healthkit',
              recordId: 'weight-0',
              deviceId: 'watch',
              observedAt: observedAt,
              confidence: 1,
            ),
          );
          await store.put('health_signals', identity, stale.toMap());
        }
        final result = await runtime.synchronize(
          asOf: asOf,
          consent: consent,
          types: const {HealthDataType.weight},
        );
        expect(result.single.identity, identity);
        expect(
          (await store.get('health_signals', identity))?['canonicalValue'],
          80,
        );
        final duplicate = await runtime.synchronize(
          asOf: asOf,
          consent: consent,
          types: const {HealthDataType.weight},
        );
        expect(duplicate, isEmpty);
      },
    );
  }

  test(
    'Apple export fails closed before native bridge for nutrition',
    () async {
      final bridge = _RecordingAppleBridge();
      final runtime = AppleHealthRuntime(
        bridge: bridge,
        store: InMemoryGlobalStore(),
        audit: InMemoryGlobalAuditSink(),
      );
      final signal = GlobalHealthSignal(
        key: HealthDataType.nutrition.name,
        canonicalValue: 450,
        canonicalUnit: 'kcal',
        provenance: GlobalProvenance(
          providerId: 'manual',
          sourceId: 'bil_diary',
          recordId: 'meal-1',
          observedAt: DateTime.utc(2026),
          confidence: 1,
        ),
      );

      await expectLater(
        runtime.export(
          signals: [signal],
          consent: GlobalConsentGrant(
            scope: 'health.write',
            state: GlobalConsentState.granted,
            updatedAt: DateTime.utc(2026),
          ),
        ),
        throwsStateError,
      );
      expect(bridge.writes, 0);
    },
  );
}
