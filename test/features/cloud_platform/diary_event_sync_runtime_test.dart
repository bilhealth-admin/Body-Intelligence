import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_capture.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_runtime.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../community/support/community_rewards_rpc_fixture.dart';

const _epoch = '11111111-1111-4111-8111-111111111111';
const _device = '22222222-2222-4222-8222-222222222222';

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('old backend leaves both diary options unavailable', () async {
    var reads = 0;
    final fixture = await _fixture((request) {
      reads++;
      expect(request.url.pathSegments.last, 'bil_diary_event_state_v1');
      return _json(404, {'code': 'PGRST202', 'message': 'fixture absent'});
    });
    expect(
      await fixture.runtime.readStatus(DiaryEventSyncScope.exerciseHistory),
      isNull,
    );
    expect(
      await fixture.runtime.syncScope(DiaryEventSyncScope.waterEvidence),
      isNull,
    );
    expect(reads, 1);
  });

  test(
    'coalesced local water is sealed only after an authoritative pull',
    () async {
      final requests = <List<Map<String, Object?>>>[];
      final fixture = await _fixture((request) {
        if (request.method == 'GET') {
          expect(request.url.pathSegments.last, 'bil_consent_receipts');
          return _json(200, [
            {
              'granted': true,
              'recorded_at': '2026-11-01T00:00:00Z',
              'policy_version': '1',
            },
          ]);
        }
        final params = _params(request);
        expect(params['p_scope'], 'water_evidence');
        switch (request.url.pathSegments.last) {
          case 'bil_diary_event_state_v1':
            return _consent(params, granted: true);
          case 'bil_diary_event_scope_key_v1':
            return _scopeKey(params);
          case 'bil_diary_event_exchange_v1':
            final operations = List<Map<String, Object?>>.from(
              params['p_operations']! as List<Object?>,
            );
            requests.add(operations);
            if (requests.length == 1) {
              expect(params['p_cursor'], 0);
              expect(operations, isEmpty);
              return _page(params);
            }
            final tombstone = operations.single;
            expect(tombstone['mutation'], 'delete');
            expect(tombstone['expected_revision'], 0);
            expect(tombstone['sealed'], isNull);
            return _page(
              params,
              cursor: 1,
              receipts: [
                {
                  'operation_id': tombstone['operation_id'],
                  'record_key': tombstone['record_key'],
                  'disposition': 'applied',
                  'record_revision': 1,
                  'change_sequence': 1,
                  'replayed': false,
                },
              ],
              records: [
                {
                  'record_key': tombstone['record_key'],
                  'record_revision': 1,
                  'change_sequence': 1,
                  'tombstone': true,
                  'sealed': null,
                },
              ],
            );
          default:
            throw StateError('Unexpected diary RPC');
        }
      });
      const scope = DiaryEventSyncScope.waterEvidence;
      expect(await fixture.runtime.readStatus(scope), (
        granted: true,
        revision: 1,
        canGrant: true,
      ));
      final water = WaterRepository(fixture.database);
      final occurred = DateTime.utc(2026, 12, 3, 2, 2);
      final evidence = DiaryDayEvidence.capture(
        const DiaryDayPolicy.calendar().resolve(occurredAt: occurred),
      );
      final local = await water.addRecorded(
        occurredAt: occurred,
        amountMl: 300,
        evidence: evidence,
      );
      await water.delete(local);

      final result = await fixture.runtime.syncScope(scope);
      expect(result?.caughtUp, isTrue);
      expect(result?.uploaded, 1);
      expect(requests, hasLength(2));
      expect(
        await DiaryEventCapture(
          fixture.database,
        ).pending(ownerId: rewardsOwnerA, scope: scope, epoch: _epoch),
        isEmpty,
      );
    },
  );

  test(
    'withdrawal fences an exchange already awaiting its HTTP reply',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      final events = <String>[];
      final fixture = await _fixture((request) async {
        final params = _params(request);
        final method = request.url.pathSegments.last;
        events.add(method);
        switch (method) {
          case 'bil_diary_event_state_v1':
            return _consent(params, granted: true);
          case 'bil_diary_event_scope_key_v1':
            return _scopeKey(params);
          case 'bil_diary_event_exchange_v1':
            entered.complete();
            await release.future;
            return _page(params);
          case 'bil_set_diary_event_consent_v1':
            expect(params['p_granted'], isFalse);
            return _consent(params, granted: false, revision: 2);
          default:
            throw StateError('Unexpected diary RPC');
        }
      });
      const scope = DiaryEventSyncScope.exerciseHistory;
      final sync = fixture.runtime.syncScope(scope);
      final expected = expectLater(sync, throwsA(isA<AuthException>()));
      await entered.future.timeout(const Duration(seconds: 3));
      final revoked = fixture.runtime.setConsent(
        scope,
        granted: false,
        expectedRevision: 1,
      );
      release.complete();
      await expected;
      expect(await revoked, (granted: false, revision: 2, canGrant: true));
      expect(events, [
        'bil_diary_event_state_v1',
        'bil_diary_event_scope_key_v1',
        'bil_diary_event_exchange_v1',
        'bil_set_diary_event_consent_v1',
      ]);
    },
  );
}

Future<({AppDatabase database, DiaryEventSyncRuntime runtime})> _fixture(
  FutureOr<http.Response> Function(http.Request request) respond,
) async {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: rewardsOwnerA,
  );
  addTearDown(database.close);
  await LocalDataAccountBoundary(
    database,
  ).bindAuthenticatedOwner(rewardsOwnerA);
  final client = SupabaseClient(
    'https://diary-event-fixture.invalid',
    'synthetic-public-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: CommunityOwnerHttpClient(
      MockClient((request) async {
        final response = await respond(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    ),
  );
  addTearDown(client.dispose);
  await client.auth.recoverSession(
    jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
  );
  final unregister = DiaryEventCapture(
    database,
  ).registerVisit(() => client.auth.currentUser?.id == rewardsOwnerA);
  addTearDown(unregister);
  return (
    database: database,
    runtime: SupabaseDiaryEventSyncRuntime(
      client: client,
      database: database,
      ownerId: rewardsOwnerA,
      crypto: const MethodChannelSystemAesGcmPrimitive(),
      resolveDeviceId: () async => _device,
      ownerIsCurrent: () => true,
    ),
  );
}

Map<String, Object?> _params(http.Request request) =>
    jsonDecode(request.body) as Map<String, Object?>;

http.Response _json(int status, Object value) => http.Response(
  jsonEncode(value),
  status,
  headers: const {'content-type': 'application/json'},
);

http.Response _consent(
  Map<String, Object?> params, {
  required bool granted,
  int revision = 1,
}) => _json(200, {
  'protocol_version': 1,
  'scope': params['p_scope'],
  'consent_policy_version': 1,
  'granted': granted,
  'consent_revision': revision,
  'consent_epoch': granted ? _epoch : null,
});

http.Response _scopeKey(Map<String, Object?> params) => _json(200, {
  'protocol_version': 1,
  'scope': params['p_scope'],
  'consent_epoch': _epoch,
  'key_material': base64Encode(List<int>.filled(32, 12)),
});

http.Response _page(
  Map<String, Object?> params, {
  int cursor = 0,
  List<Map<String, Object?>> receipts = const [],
  List<Map<String, Object?>> records = const [],
}) => _json(200, {
  'protocol_version': 1,
  'scope': params['p_scope'],
  'consent_epoch': _epoch,
  'receipts': receipts,
  'records': records,
  'next_cursor': cursor,
  'has_more': false,
});
