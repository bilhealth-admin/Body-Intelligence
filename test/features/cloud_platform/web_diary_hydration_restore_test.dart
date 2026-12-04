import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/web_diary_hydration_restore.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../community/support/community_rewards_rpc_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Harness harness;

  setUp(() async {
    harness = _Harness();
    await harness.recover(rewardsOwnerA);
    await LocalDataAccountBoundary(
      harness.database,
    ).bindAuthenticatedOwner(rewardsOwnerA);
  });

  tearDown(() async {
    await harness.client.dispose();
    await harness.database.close();
  });

  test(
    'bounded hydration-only selects restore all pages and stored civil day',
    () async {
      for (var id = 1; id <= 129; id++) {
        harness.rows.add(await harness.row(id));
      }

      final report = await harness.service.run();
      expect(report.complete, isTrue, reason: report.reason);
      expect(report.pulled, 129);
      expect(report.applied, 129);
      expect(harness.pageQueries, 3);
      expect(harness.lowerBounds, [null, 'gt.${_id(64)}', 'gt.${_id(128)}']);
      final repository = WaterRepository(harness.database);
      expect(await repository.totalForDay(DateTime(2026, 12, 1)), 129 * 250);
      expect(await repository.totalForDay(DateTime(2026, 12, 2)), 0);
      expect(
        (await repository.watchAll().first).first.occurredAt.toUtc(),
        DateTime.utc(2026, 12, 2, 2),
      );
      expect(harness.resolvedKey, everyElement(0));

      harness.rows.insert(0, await harness.row(0));
      final next = await harness.service.run();
      expect(next.complete, isTrue, reason: next.reason);
      expect(next.applied, 1);
      expect(await repository.totalForDay(DateTime(2026, 12, 1)), 130 * 250);
    },
  );

  test(
    'protects exact same-second updates, then applies encrypted deletion',
    () async {
      harness.rows.add(await harness.row(1, second: '01.750', amount: 750));
      final repository = WaterRepository(harness.database);
      expect((await harness.service.run()).applied, 1);

      harness.rows[0] = await harness.row(1, second: '01.250', amount: 250);
      expect((await harness.service.run()).applied, 0);
      expect(await repository.totalForDay(DateTime(2026, 12, 1)), 750);

      harness.rows[0] = await harness.row(1, second: '01.900', amount: 900);
      expect((await harness.service.run()).applied, 1);
      expect(await repository.totalForDay(DateTime(2026, 12, 1)), 900);

      harness.rows[0] = await harness.row(1, second: '02', deleted: true);
      expect((await harness.service.run()).applied, 1);
      expect(await repository.totalForDay(DateTime(2026, 12, 1)), 0);
      harness.rows[0] = await harness.row(1, second: '01.990', amount: 900);
      expect((await harness.service.run()).applied, 0);
      expect(await repository.totalForDay(DateTime(2026, 12, 1)), 0);
    },
  );

  test('remembers deletion received before any local parent', () async {
    harness.rows.add(await harness.row(1, deleted: true, second: '02'));
    expect((await harness.service.run()).complete, isTrue);
    harness.rows[0] = await harness.row(1);
    expect((await harness.service.run()).applied, 0);
    expect(
      await harness.database.select(harness.database.waterEntries).get(),
      isEmpty,
    );
  });

  test(
    'explicit progress and a verified Free entitlement precede record reads',
    () async {
      harness.rows.add(await harness.row(1));
      harness.progressGranted = false;
      expect((await harness.service.run()).reason, 'progress_consent_required');
      expect(harness.upperQueries, 0);
      expect(harness.resolvedKey, isNull);
      harness.progressGranted = true;
      harness.verifiedEntitlement = false;
      expect((await harness.service.run()).reason, 'entitlement_unverified');
      expect(harness.upperQueries, 0);
      expect(harness.resolvedKey, isNull);
    },
  );

  test('malformed and wrong-owner records reject their whole page', () async {
    harness.rows.addAll([await harness.row(1), await harness.row(2)]);
    harness.rows[1]['owner_id'] = rewardsOwnerB;
    expect((await harness.service.run()).reason, 'invalid_hydration_record');
    expect(
      await harness.database.select(harness.database.waterEntries).get(),
      isEmpty,
    );

    harness.rows[1] = await harness.row(2, day: '2026-02-31');
    expect((await harness.service.run()).reason, 'invalid_hydration_record');
    expect(
      await harness.database.select(harness.database.waterEntries).get(),
      isEmpty,
    );

    harness.rows[1] = await harness.row(2);
    final payload = harness.rows[1]['payload']! as Map<String, Object?>;
    final sealed = base64Url.decode(payload['ciphertext']! as String);
    sealed[0] ^= 1;
    payload['ciphertext'] = base64Url.encode(sealed);
    expect((await harness.service.run()).complete, isFalse);
    expect(
      await harness.database.select(harness.database.waterEntries).get(),
      isEmpty,
    );
  });

  test(
    'withdrawal between fetch and local apply prevents importing the page',
    () async {
      harness.rows.add(await harness.row(1));
      harness.pageEntered = Completer<void>();
      harness.pageRelease = Completer<void>();
      final restore = harness.service.run();
      await harness.pageEntered!.future;
      harness.cloudConsentGranted = false;
      harness.pageRelease!.complete();
      expect((await restore).reason, 'progress_consent_required');
      expect(
        await harness.database.select(harness.database.waterEntries).get(),
        isEmpty,
      );
    },
  );

  test(
    'A to B to A retires a pending request and keeps local data empty',
    () async {
      harness.rows.add(await harness.row(1));
      harness.pageEntered = Completer<void>();
      harness.pageRelease = Completer<void>();
      final restore = harness.service.run();
      await harness.pageEntered!.future;
      await harness.recover(rewardsOwnerB);
      await harness.recover(rewardsOwnerA);
      harness.pageRelease!.complete();
      expect((await restore).reason, 'context_changed');
      expect(
        await harness.database.select(harness.database.waterEntries).get(),
        isEmpty,
      );
    },
  );
}

String _id(int number) =>
    '00000000-0000-4000-8000-${number.toString().padLeft(12, '0')}';

final class _Harness {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: rewardsOwnerA,
  );
  final rows = <Map<String, Object?>>[];
  final lowerBounds = <String?>[];
  bool progressGranted = true;
  bool cloudConsentGranted = true;
  bool verifiedEntitlement = true;
  Uint8List? resolvedKey;
  int upperQueries = 0;
  int pageQueries = 0;
  Completer<void>? pageEntered;
  Completer<void>? pageRelease;

  static const _primitive = _AuthenticatedFixturePrimitive();
  static Uint8List _key() => Uint8List.fromList(List.filled(32, 51));

  late final client = SupabaseClient(
    'https://hydration-fixture.invalid',
    'synthetic-public-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: CommunityOwnerHttpClient(MockClient(_respond)),
  );

  late final service = WebDiaryHydrationRestore(
    client: client,
    database: database,
    ownerId: rewardsOwnerA,
    pageIsCurrent: () => true,
    primitive: _primitive,
    resolveExistingKey: () async => resolvedKey = _key(),
    progressIsGranted: () async => progressGranted,
    readEntitlement: () async => verifiedEntitlement
        ? SubscriptionState(
            plan: CommercePlan.free,
            entitlements: FreePlan.entitlements,
            authority: EntitlementAuthority.verifiedServer,
            isPurchasable: false,
            canRestorePurchases: false,
          )
        : FreePlan.createState(),
  );

  Future<void> recover(String owner) =>
      client.auth.recoverSession(jsonEncode(RewardsRpcFixture.session(owner)));

  Future<Map<String, Object?>> row(
    int index, {
    int amount = 250,
    String day = '2026-12-01',
    String second = '01',
    bool deleted = false,
  }) async {
    final date = '2026-12-02T03:44:${second}Z';
    return {
      'owner_id': rewardsOwnerA,
      'entity_kind': 'hydration',
      'record_id': _id(index),
      'revision_device_id': 'mobile-hydration-device',
      'revision_sequence': 2,
      'updated_at': date,
      'deleted_at': deleted ? date : null,
      'schema_version': 1,
      'payload': await AesGcmCloudPayloadCipher(_key(), primitive: _primitive)
          .encrypt(
            deleted
                ? {}
                : {
                    'occurredAt': '2026-12-02T02:00:00.000Z',
                    'createdAt': '2026-12-02T02:00:00.000Z',
                    'dayKey': day,
                    'amountMl': amount,
                  },
          ),
    };
  }

  Future<http.Response> _respond(http.Request request) async {
    expect(request.method, 'GET');
    final parameters = request.url.queryParametersAll;
    if (request.url.path == '/rest/v1/bil_consent_receipts') {
      expect(parameters['user_id'], ['eq.$rewardsOwnerA']);
      expect(parameters['purpose'], ['eq.cloud_sync']);
      return _json(request, [
        {
          'granted': cloudConsentGranted,
          'recorded_at': '2026-12-02T00:00:01Z',
          'policy_version': '1',
        },
      ]);
    }
    expect(request.url.path, '/rest/v1/bil_cloud_records');
    expect(parameters['owner_id'], ['eq.$rewardsOwnerA']);
    expect(parameters['entity_kind'], ['eq.hydration']);
    expect(parameters.containsKey('deleted_at'), isFalse);
    if (parameters['order']!.single.startsWith('record_id.desc')) {
      upperQueries++;
      expect(parameters['limit'], ['1']);
      if (rows.isEmpty) return _json(request, []);
      return _json(request, [
        {
          'owner_id': rewardsOwnerA,
          'entity_kind': 'hydration',
          'record_id': rows.last['record_id'],
        },
      ]);
    }

    pageQueries++;
    expect(parameters['limit'], ['64']);
    final restrictions = parameters['record_id']!;
    final upper = restrictions.firstWhere((value) => value.startsWith('lte.'));
    final lower = restrictions.length == 1 ? null : restrictions.last;
    lowerBounds.add(lower);
    final result = rows
        .where((row) {
          final id = row['record_id']! as String;
          return id.compareTo(upper.substring(4)) <= 0 &&
              (lower == null || id.compareTo(lower.substring(3)) > 0);
        })
        .take(64)
        .toList();
    if (pageEntered != null && !pageEntered!.isCompleted) {
      pageEntered!.complete();
      await pageRelease!.future;
    }
    return _json(request, result);
  }

  static http.Response _json(http.Request request, Object body) =>
      http.Response(
        jsonEncode(body),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
}

/// Test authentication for the envelope adapter. The browser uses Web Crypto.
final class _AuthenticatedFixturePrimitive implements SystemAesGcmPrimitive {
  const _AuthenticatedFixturePrimitive();

  @override
  bool get isSupported => true;

  static List<int> _tag(Uint8List key, List<int> bytes) =>
      Hmac(sha256, key).convert(bytes).bytes.take(16).toList();

  @override
  Future<SystemAesGcmSealedPayload> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
  }) async => SystemAesGcmSealedPayload(
    nonce: Uint8List(12),
    protectedBytes: Uint8List.fromList([...plaintext, ..._tag(key, plaintext)]),
  );

  @override
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List protectedBytes,
  }) async {
    final end = protectedBytes.length - 16;
    final clear = protectedBytes.sublist(0, end);
    if (base64Url.encode(_tag(key, clear)) !=
        base64Url.encode(protectedBytes.sublist(end))) {
      throw const FormatException('Invalid fixture authentication.');
    }
    return clear;
  }
}
