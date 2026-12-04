import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_page.dart';
import 'package:body_intelligence_log/features/connected_health/providers/connected_health_provider.dart';
import 'package:body_intelligence_log/features/exercise_calorie_controls/providers/exercise_calorie_providers.dart';
import 'package:body_intelligence_log/features/global_platform/core/global_platform_core.dart';
import 'package:body_intelligence_log/features/global_platform/persistence/owner_scoped_health_store.dart';
import 'package:body_intelligence_log/features/global_platform/runtime/global_product_composition_root.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Android permission withdrawal fences cached and raw evidence by type, including full sync and reopen',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const bridge = 'bil/health_connect';
      const source = 'Health Connect';
      const owner = 'permission-scope-fixture';
      const channel = MethodChannel(bridge);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const deniedReadGrants = {
        'steps': false,
        'distance': false,
        'activeEnergy': false,
      };
      var grants = {'steps': true, 'activeEnergy': true};
      var available = true;
      var revokeWhileReading = false;
      var revokeDuringHistoryRead = false;
      var failPermissions = false;
      var imported = 0;
      var permissionRequests = 0;
      var dailyReads = 0;
      var failStatus = false;
      final now = DateTime.now();
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'availability':
            if (failStatus) throw PlatformException(code: 'status_unavailable');
            return {'available': available};
          case 'permissions':
            if (failPermissions) {
              throw PlatformException(code: 'permissions_unavailable');
            }
            return {...grants, '__history': true};
          case 'requestPermissions':
            permissionRequests++;
            expect(call.arguments['write'], isFalse);
            expect(
              call.arguments['types'],
              unorderedEquals(deniedReadGrants.keys),
            );
            return null;
          case 'readChanges':
            imported++;
            if (revokeDuringHistoryRead) {
              grants = {'steps': false, 'activeEnergy': false};
              throw PlatformException(code: 'unauthorized');
            }
            return {'records': [], 'hasMore': false, 'nextAnchor': 'checked'};
          case 'readDailyTotals':
            dailyReads++;
            if (revokeWhileReading) {
              grants = {'steps': false, 'activeEnergy': false};
            }
            return [];
          case 'enableBackgroundDelivery':
            return null;
          default:
            throw StateError('Unexpected operation ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final host = GlobalNativeIntegrationHost.instance;
      await host.initialize(
        database: sqlite3.openInMemory(),
        configuration: const GlobalProductRuntimeConfiguration(
          localeCatalogs: [],
        ),
      );
      addTearDown(host.close);
      final flows = host.productFlows!;
      final store = OwnerScopedHealthStore(
        inner: flows.store,
        ownerId: owner,
        readCurrentOwnerId: () => owner,
      );
      NativeConnectedHealthGateway connect() => NativeConnectedHealthGateway(
        flows,
        ownerId: owner,
        currentOwnerId: () => owner,
      );
      final gateway = connect();
      await store.put('connected_health_consent', source, {
        'readRequested': true,
      });
      GlobalHealthSignal sample(String key, double value, String unit) =>
          GlobalHealthSignal(
            key: key,
            canonicalValue: value,
            canonicalUnit: unit,
            provenance: GlobalProvenance(
              providerId: bridge,
              sourceId: 'Native fixture',
              recordId: 'record-$key',
              observedAt: now,
              confidence: 1,
            ),
          );
      final steps = sample('steps', 4200, 'count');
      final kcal = sample('activeEnergy', 320, 'kcal');
      for (final signal in [steps, kcal]) {
        await store.put('health_signals', signal.identity, signal.toMap());
      }
      await store.put('connected_health_ui', 'snapshot', {
        'lastSyncAt': now.toUtc().toIso8601String(),
        'importedCount': 2,
        'signals': [steps.toMap(), kcal.toMap()],
        'stepHistory': [steps.toMap()],
        'signalHistory': [kcal.toMap()],
      });
      final initial = await gateway.load();
      expect(initial.androidReadPermissionGranted, isTrue);
      expect(initial.bilReadRequestRecorded, isTrue);
      expect(authoritativeExerciseEnergyForDay(initial, now)?.kcal, 320);
      expect(initial.stepHistory.single.value, 4200);
      final previousImportsBeforeNoConsent = imported;
      final previousReadsBeforeNoConsent = dailyReads;
      await store.put('connected_health_consent', source, {
        'readRequested': false,
      });
      final withoutBilConsent = await gateway.load();
      expect(
        withoutBilConsent.status,
        ConnectedHealthStatus.permissionRequired,
      );
      expect(withoutBilConsent.bilReadRequestRecorded, isFalse);
      expect(withoutBilConsent.androidReadPermissionGranted, isTrue);
      expect(withoutBilConsent.signals, isEmpty);
      final syncWithoutBilConsent = await gateway.synchronize();
      expect(syncWithoutBilConsent.bilReadRequestRecorded, isFalse);
      expect(syncWithoutBilConsent.androidReadPermissionGranted, isTrue);
      expect(syncWithoutBilConsent.signals, isEmpty);
      expect(imported, previousImportsBeforeNoConsent);
      expect(dailyReads, previousReadsBeforeNoConsent);
      await store.put('connected_health_consent', source, {
        'readRequested': true,
      });
      grants = {'steps': true, 'activeEnergy': false};
      void onlySteps(ConnectedHealthSnapshot data) {
        expect(data.signals.map((s) => s.key), ['steps']);
        expect(
          data.signalHistory.where((s) => s.key == 'activeEnergy'),
          isEmpty,
        );
        expect(authoritativeExerciseEnergyForDay(data, now), isNull);
        expect(data.stepHistory.single.value, 4200);
        expect(data.deviceVerified, isTrue);
        expect(data.androidReadPermissionGranted, isTrue);
      }

      onlySteps(await gateway.load());
      onlySteps(await gateway.synchronize());
      onlySteps(await gateway.loadCachedSnapshot());
      failStatus = true;
      onlySteps(await gateway.load());
      final coldOffline = await connect().load();
      // The native status probe is unavailable, but the separate grant probe
      // still confirms steps access, so a new gateway may safely show its cache.
      expect(coldOffline.status, ConnectedHealthStatus.degraded);
      expect(coldOffline.failureCode, 'native_health_status_unavailable');
      expect(coldOffline.androidReadPermissionGranted, isTrue);
      onlySteps(coldOffline);
      failStatus = false;
      onlySteps(await connect().loadDailyActivity());
      grants = deniedReadGrants;
      final previousImports = imported, previousReads = dailyReads;
      final denied = await gateway.requestPermissions();
      expect(permissionRequests, 1);
      expect(denied.status, ConnectedHealthStatus.permissionDenied);
      expect(denied.androidReadPermissionGranted, isFalse);
      expect(denied.bilReadRequestRecorded, isTrue);
      expect(denied.signals, isEmpty);

      failStatus = true;
      final degradedWithDenial = await gateway.load();
      expect(degradedWithDenial.status, ConnectedHealthStatus.degraded);
      expect(
        degradedWithDenial.failureCode,
        'native_health_status_unavailable',
      );
      expect(degradedWithDenial.androidReadPermissionGranted, isFalse);
      expect(degradedWithDenial.signals, isEmpty);
      failStatus = false;

      for (final action in [
        gateway.load,
        gateway.loadCachedSnapshot,
        gateway.synchronize,
        gateway.loadDailyActivity,
      ]) {
        final state = await action();
        expect(state.status, ConnectedHealthStatus.permissionRequired);
        expect(state.androidReadPermissionGranted, isFalse);
        expect(state.deviceVerified, isFalse);
        expect(state.signals, isEmpty);
        expect(state.stepHistory, isEmpty);
        expect(state.signalHistory, isEmpty);
      }
      expect(imported, previousImports);
      expect(dailyReads, previousReads);
      failPermissions = true;
      final unreadableCache = await gateway.loadCachedSnapshot();
      expect(unreadableCache.androidReadPermissionGranted, isNull);
      expect(unreadableCache.deviceVerified, isFalse);
      expect(unreadableCache.signals, isEmpty);
      expect(unreadableCache.stepHistory, isEmpty);
      expect(unreadableCache.signalHistory, isEmpty);
      failPermissions = false;
      final reopened = await connect().loadCachedSnapshot();
      expect(reopened.deviceVerified, isFalse);
      expect(reopened.signals, isEmpty);
      expect(await store.get('health_signals', kcal.identity), kcal.toMap());
      expect(await store.get('health_signals', steps.identity), steps.toMap());
      grants = {'steps': false, 'activeEnergy': true};
      final restored = await connect().synchronize();
      expect(restored.signals.map((s) => s.key), ['activeEnergy']);
      expect(restored.stepHistory, isEmpty);
      expect(authoritativeExerciseEnergyForDay(restored, now)?.kcal, 320);
      revokeDuringHistoryRead = true;
      grants = {'steps': true, 'activeEnergy': true};
      final revokedDuringHistory = await gateway.synchronize();
      expect(
        revokedDuringHistory.status,
        ConnectedHealthStatus.permissionRequired,
      );
      expect(revokedDuringHistory.deviceVerified, isFalse);
      expect(revokedDuringHistory.signals, isEmpty);
      expect(revokedDuringHistory.stepHistory, isEmpty);
      expect(revokedDuringHistory.signalHistory, isEmpty);
      expect(
        connectedHealthCanRequestPermissions(revokedDuringHistory.status),
        isTrue,
      );
      revokeDuringHistoryRead = false;
      revokeWhileReading = true;
      for (final read in [gateway.loadDailyActivity, gateway.synchronize]) {
        grants = {'activeEnergy': true};
        final revokedDuringRead = await read();
        expect(
          revokedDuringRead.status,
          ConnectedHealthStatus.permissionRequired,
        );
        expect(revokedDuringRead.deviceVerified, isFalse);
        expect(
          authoritativeExerciseEnergyForDay(revokedDuringRead, now),
          isNull,
        );
      }
      available = false;
      final unavailable = await connect().loadDailyActivity();
      expect(unavailable.status, ConnectedHealthStatus.unavailable);
      expect(unavailable.deviceVerified, isFalse);
    },
  );
}
