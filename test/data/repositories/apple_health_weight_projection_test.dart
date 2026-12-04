import 'dart:async';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/apple_health_weight_projection.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/connected_health/providers/connected_health_provider.dart';
import 'package:body_intelligence_log/features/global_platform/health_data/unified_health_data_integration.dart';
import 'package:body_intelligence_log/features/global_platform/platform/native_platform_bridges.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final first = DateTime(2026, 11, 2, 9, 30);
  final second = DateTime(2026, 11, 3, 8, 15);
  late AppDatabase database;
  late _OwnedWeightBridge native;
  late AppleHealthWeightProjection projection;
  late WeightRepository weights;
  var current = true;

  setUp(() {
    database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'synthetic-weight-owner',
    );
    current = true;
    native = _OwnedWeightBridge();
    projection = AppleHealthWeightProjection(database, native, () => current);
    weights = WeightRepository(database, projection);
  });

  tearDown(() async {
    await projection.flush();
    await database.close();
  });

  test('only a gateway owned by the weight database can be attached', () {
    final signedIn = DeferredConnectedHealthGateway(
      ownerId: 'alice',
      currentOwnerId: () => 'alice',
    );
    final guest = DeferredConnectedHealthGateway(
      ownerId: 'local-device',
      currentOwnerId: () => 'local-device',
    );
    expect(ownedAppleWeightBridgeFor(signedIn, 'alice'), same(signedIn));
    expect(ownedAppleWeightBridgeFor(signedIn, null), isNull);
    expect(ownedAppleWeightBridgeFor(signedIn, 'bob'), isNull);
    expect(ownedAppleWeightBridgeFor(guest, 'alice'), isNull);
    expect(ownedAppleWeightBridgeFor(guest, null), same(guest));
  });

  test(
    'only manual measurements project and their exact identity survives edits',
    () async {
      final legacy = await weights.addWeight(
        79,
        date: first,
        note: 'private note',
      );
      await projection.flush();
      expect(native.writes, isEmpty);

      final manual = await weights.recordManualWeight(78.5, date: second);
      await projection.flush();
      final sample = native.writes.single;
      expect(sample.kilograms, 78.5);
      expect(sample.date, second);
      expect(sample.version, 1);
      expect(
        sample.key,
        matches(r'^com\.bilhealth\.weight\.v1\.[a-f0-9]{64}$'),
      );
      final persisted = await weights.getForDay(second);
      expect(sample.key, isNot(contains(persisted!.uuid)));
      expect(sample.key, isNot(contains('synthetic-weight-owner')));

      await weights.editManualWeight(id: manual, weight: 77.25, date: second);
      await projection.flush();
      expect(native.writes, hasLength(2));
      expect(native.writes.last.key, sample.key);
      expect(native.writes.last.version, 2);
      expect(native.writes.last.kilograms, 77.25);

      await weights.deleteWeight(legacy);
      await projection.flush();
      expect(native.deletes, isEmpty);
      await weights.deleteWeight(manual);
      await projection.flush();
      expect(native.deletes, [sample.key]);
      expect(native.samples, isEmpty);
      expect(await weights.getAll(), isEmpty);
    },
  );

  test(
    'denial commits locally and only admitted pending work can be retried',
    () async {
      native.authorized = false;
      await weights.recordManualWeight(80, date: first);
      expect((await weights.getForDay(first))?.weight, 80);
      expect(native.writes, isEmpty);

      native.authorized = true;
      native.failsWrites = true;
      await weights.recordManualWeight(79, date: second);
      await projection.flush();
      expect(native.writes, isNotEmpty);
      final pending = native.writes.first;
      expect(native.writes, everyElement(pending));
      final reloaded = AppleHealthWeightProjection(
        database,
        native,
        () => current,
      );
      current = false;
      final beforeSwitch = native.writes.length;
      await reloaded.flush();
      expect(native.writes, hasLength(beforeSwitch));

      current = true;
      native.failsWrites = false;
      await reloaded.flush();
      expect(native.writes.last, pending);
      expect(native.samples.keys, [pending.key]);
      expect(native.writes.map((row) => row.date).toSet(), {second});
    },
  );

  test(
    'deletion serialized behind an already dispatched save cannot resurrect it',
    () async {
      native.releaseWrite = Completer<void>();
      final id = await weights.recordManualWeight(75, date: first);
      await native.writeStarted.future;
      await weights.deleteWeight(id);
      expect(await weights.getForDay(first), isNull);
      native.releaseWrite!.complete();
      await projection.flush();
      expect(native.writes, hasLength(1));
      expect(native.deletes, [native.writes.single.key]);
      expect(native.samples, isEmpty);
    },
  );

  test(
    'Apple method channel sends exact private payload and checks its receipt',
    () async {
      const channel = MethodChannel('bil.test.owned_weight');
      final messages = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (request) async {
        messages.add(request);
        return request.method != 'deleteOwnedWeight';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final bridge = MethodChannelHealthBridge(channelName: channel.name);
      const id = 'com.bilhealth.weight.v1.fixture';
      expect(await bridge.ownedWeightWriteAuthorized(), isTrue);
      expect(
        await bridge.writeOwnedWeight(
          recordId: id,
          version: 2,
          kilograms: 74,
          observedAt: first,
        ),
        isTrue,
      );
      expect(await bridge.deleteOwnedWeight(id), isFalse);
      expect(messages.map((call) => call.method), [
        'ownedWeightWriteAuthorized',
        'writeOwnedWeight',
        'deleteOwnedWeight',
      ]);
      expect(messages[1].arguments, {
        'recordId': id,
        'version': 2,
        'kilograms': 74.0,
        'observedAtMs': first.millisecondsSinceEpoch,
      });
      expect(messages[2].arguments, {'recordId': id});
    },
  );
}

typedef _Sample = ({String key, int version, double kilograms, DateTime date});

class _OwnedWeightBridge implements NativeOwnedWeightBridge {
  bool authorized = true;
  bool failsWrites = false;
  final writes = <_Sample>[];
  final deletes = <String>[];
  final samples = <String, _Sample>{};
  final writeStarted = Completer<void>();
  Completer<void>? releaseWrite;

  @override
  Future<bool> ownedWeightWriteAuthorized() async => authorized;

  @override
  Future<bool> writeOwnedWeight({
    required String recordId,
    required int version,
    required double kilograms,
    required DateTime observedAt,
  }) async {
    final sample = (
      key: recordId,
      version: version,
      kilograms: kilograms,
      date: observedAt,
    );
    writes.add(sample);
    if (!writeStarted.isCompleted) writeStarted.complete();
    await releaseWrite?.future;
    if (failsWrites) return false;
    samples[recordId] = sample;
    return true;
  }

  @override
  Future<bool> deleteOwnedWeight(String recordId) async {
    deletes.add(recordId);
    samples.remove(recordId);
    return true;
  }
}
