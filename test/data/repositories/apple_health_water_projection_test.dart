import 'dart:async';

import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/apple_health_water_projection.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/connected_health/providers/connected_health_provider.dart';
import 'package:body_intelligence_log/features/connected_health/services/apple_water_export_access.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/apple_water_export_control.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/apple_water_export_copy.dart';
import 'package:body_intelligence_log/features/global_platform/core/global_platform_core.dart';
import 'package:body_intelligence_log/features/global_platform/health_data/unified_health_data_integration.dart';
import 'package:body_intelligence_log/features/global_platform/persistence/owner_scoped_health_store.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 11, 3, 8, 15);
  final past = DateTime(2026, 11, 2);
  late AppDatabase database;
  late _WaterNative native;
  late OwnerScopedAppleWaterExport gateway;
  late AppleHealthWaterProjection projection;
  late WaterRepository water;
  var owner = 'alice';

  setUp(() {
    owner = 'alice';
    database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: owner,
    );
    native = _WaterNative();
    final store = OwnerScopedHealthStore(
      inner: InMemoryGlobalStore(),
      ownerId: owner,
      readCurrentOwnerId: () => owner,
    );
    gateway = OwnerScopedAppleWaterExport(store, native, () => true);
    projection = AppleHealthWaterProjection(
      database,
      gateway,
      () => owner == 'alice',
    );
    water = WaterRepository(database, projection);
  });

  tearDown(() async {
    await projection.flush();
    await database.close();
  });

  Future<int> log(int ml, {bool current = true}) => water.recordManualWater(
    occurredAt: today,
    amountMl: ml,
    diaryDate: current ? today : past,
    evidence: null,
    exportCurrentEvent: current,
  );

  test('no grant or a different owner cannot admit or send water', () async {
    await log(125);
    expect(native.permissionRequests, 0);
    expect(native.writes, isEmpty);
    expect(await water.totalForDay(today), 125);
    native.allowRequest = false;
    expect(await gateway.requestWaterExport(), isFalse);
    expect(await gateway.activeWaterExportEpoch(), isNull);

    final signedIn = DeferredConnectedHealthGateway(
      ownerId: 'alice',
      currentOwnerId: () => owner,
    );
    expect(appleWaterExportGatewayFor(signedIn, 'bob'), isNull);
    expect(appleWaterExportGatewayFor(signedIn, null), isNull);
    owner = 'bob';
    expect(await gateway.requestWaterExport(), isFalse);
    await expectLater(log(200), throwsStateError);
    expect(await water.totalForDay(today), 125);
  });

  test(
    'grant exports only the new current-day event and deletes its own sample',
    () async {
      final beforeGrant = await log(140);
      expect(await gateway.requestWaterExport(), isTrue);
      final historical = await log(150, current: false);
      final admitted = await log(200);
      await projection.flush();
      final sample = native.writes.single;
      expect(sample.amount, 200);
      expect(sample.instant, today);
      expect(sample.version, 1);
      expect(sample.id, matches(r'^com\.bilhealth\.water\.v1\.[a-f0-9]{64}$'));
      expect(await water.totalForDay(today), 340);
      expect(await water.totalForDay(past), 150);

      native.saved['other-source-water'] = sample;
      await water.delete(beforeGrant);
      await water.delete(historical);
      await projection.flush();
      expect(native.deletes, isEmpty);
      await water.delete(admitted);
      await projection.flush();
      expect(native.deletes, [sample.id]);
      expect(native.saved.keys, ['other-source-water']);
    },
  );

  test(
    'stopping and OS revocation retire pending exports across regrant',
    () async {
      expect(await gateway.requestWaterExport(), isTrue);
      final firstEpoch = await gateway.activeWaterExportEpoch();
      native.failWrites = true;
      await log(200);
      await projection.flush();
      expect(native.writes.map((row) => row.amount).toSet(), {200});

      expect(await gateway.stopWaterExport(), isTrue);
      expect(await gateway.waterExportConfigured(), isFalse);
      expect(await gateway.activeWaterExportEpoch(), isNull);
      final beforeRetry = native.writes.length;
      await log(250);
      await projection.flush();
      expect(native.writes, hasLength(beforeRetry));

      expect(await gateway.requestWaterExport(), isTrue);
      expect(await gateway.activeWaterExportEpoch(), isNot(firstEpoch));
      native.failWrites = false;
      await log(300);
      await projection.flush();
      expect(native.writes.skip(beforeRetry).map((row) => row.amount), [300]);

      native.authorized = false;
      expect(await gateway.activeWaterExportEpoch(), isNull);
      native.authorized = true;
      expect(await gateway.activeWaterExportEpoch(), isNull);
      await log(400);
      await projection.flush();
      expect(native.saved.values.map((row) => row.amount), [300]);
    },
  );

  test(
    'editing replaces the admitted sample at the same instant and ID',
    () async {
      expect(await gateway.requestWaterExport(), isTrue);
      final id = await log(200);
      await projection.flush();
      final original = await water
          .watchForDay(today)
          .first
          .then((rows) => rows.single);
      final originalSample = native.writes.single;
      expect(original.id, id);

      await water.updateAmount(entry: original, amountMl: 350);
      await projection.flush();
      final edited = await water
          .watchForDay(today)
          .first
          .then((rows) => rows.single);
      expect(edited.uuid, original.uuid);
      expect(edited.dayKey, original.dayKey);
      expect(edited.occurredAt, original.occurredAt);
      expect(edited.amountMl, 350);
      expect(edited.revision, original.revision + 1);
      expect(native.writes.map((row) => row.id).toSet(), {originalSample.id});
      expect(native.saved.values.single.amount, 350);
      expect(native.saved.values.single.version, 2);
      expect(native.saved.values.single.instant, today);

      await expectLater(
        water.updateAmount(entry: original, amountMl: 400),
        throwsStateError,
      );
      await water.delete(edited.id);
      await projection.flush();
      expect(native.deletes, [originalSample.id]);
      expect(native.saved, isEmpty);
    },
  );

  test('a new opt-in and an edit do not backfill old water', () async {
    final beforeConsent = await log(120);
    expect(await gateway.requestWaterExport(), isTrue);
    final exported = await log(200);
    await projection.flush();
    final firstSample = native.saved.values.single;

    final rows = await water.watchForDay(today).first;
    final before = rows.singleWhere((row) => row.id == beforeConsent);
    await water.updateAmount(entry: before, amountMl: 140);
    expect(await gateway.stopWaterExport(), isTrue);
    expect(await gateway.requestWaterExport(), isTrue);
    final prior = rows.singleWhere((row) => row.id == exported);
    await water.updateAmount(entry: prior, amountMl: 250);
    await projection.flush();
    expect(native.writes, [firstSample]);
    expect(await water.totalForDay(today), 390);
    expect(native.saved.values.single.amount, 200);

    await water.delete(exported);
    await projection.flush();
    expect(native.deletes, [firstSample.id]);
  });

  test('a replaced snapshot or completed day cannot be edited', () async {
    final id = await log(200);
    final original = (await water.watchForDay(today).first).single;
    await (database.update(database.waterEntries)
          ..where((row) => row.id.equals(id)))
        .write(const WaterEntriesCompanion(amountMl: Value(250)));
    await expectLater(
      water.updateAmount(entry: original, amountMl: 300),
      throwsStateError,
    );
    final current = (await water.watchForDay(today).first).single;
    final dailyLog = DailyLogRepository(database);
    await dailyLog.startDay(today);
    await dailyLog.closeDay(today);
    await expectLater(
      water.updateAmount(entry: current, amountMl: 300),
      throwsStateError,
    );
    expect(await water.totalForDay(today), 250);
    expect(native.writes, isEmpty);
  });

  test(
    'stopping while the permission prompt is open invalidates the reply',
    () async {
      native.releaseRequest = Completer<void>();
      final pending = gateway.requestWaterExport();
      expect(native.permissionRequests, 1);
      expect(await gateway.stopWaterExport(), isTrue);
      native.releaseRequest!.complete();
      expect(await pending, isFalse);
      expect(await gateway.activeWaterExportEpoch(), isNull);
    },
  );

  testWidgets(
    'water export control reflects denied, approved and stopped states',
    (tester) async {
      expect(
        appleWaterExportCopy.keys.toSet(),
        BilLocalePolicy.productionTags.toSet(),
      );
      native.allowRequest = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AppleWaterExportControl(gateway: gateway)),
        ),
      );
      await tester.pumpAndSettle();
      final setting = find.byKey(const Key('connected-health-water-export'));
      final controller = find.descendant(
        of: setting,
        matching: find.byType(Switch),
      );
      final action = find.descendant(
        of: setting,
        matching: find.widgetWithText(OutlinedButton, 'Continue'),
      );
      expect(action, findsOneWidget);
      expect(controller, findsNothing);
      expect(native.permissionRequests, 0);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      expect(controller, findsNothing);
      expect(native.permissionRequests, 1);
      native.allowRequest = true;
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(controller).value, isTrue);
      expect(native.permissionRequests, 2);
      await tester.tap(controller);
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      expect(controller, findsNothing);
      expect(native.permissionRequests, 2);
      expect(native.writes, isEmpty);
    },
  );
}

typedef _Row = ({String id, int version, int amount, DateTime instant});

final class _WaterNative implements NativeOwnedWaterBridge {
  bool allowRequest = true;
  bool authorized = false;
  bool failWrites = false;
  int permissionRequests = 0;
  Completer<void>? releaseRequest;
  final writes = <_Row>[];
  final deletes = <String>[];
  final saved = <String, _Row>{};

  @override
  Future<bool> requestOwnedWaterWrite() async {
    permissionRequests++;
    await releaseRequest?.future;
    authorized = allowRequest;
    return authorized;
  }

  @override
  Future<bool> ownedWaterWriteAuthorized() async => authorized;

  @override
  Future<bool> writeOwnedWater({
    required String recordId,
    required int version,
    required int amountMl,
    required DateTime observedAt,
  }) async {
    final entry = (
      id: recordId,
      version: version,
      amount: amountMl,
      instant: observedAt,
    );
    writes.add(entry);
    if (failWrites) return false;
    saved[recordId] = entry;
    return true;
  }

  @override
  Future<bool> deleteOwnedWater(String recordId) async {
    deletes.add(recordId);
    saved.remove(recordId);
    return true;
  }
}
