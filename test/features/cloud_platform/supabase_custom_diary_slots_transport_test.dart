import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/features/cloud_platform/services/cloud_custom_diary_slots_transport.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/supabase_cloud_restore_v2_transport.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_operation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../community/support/community_rewards_rpc_fixture.dart';

const _customRpc = 'bil_sync_custom_diary_slots_v1';
const _capabilities = {
  'protocol_version': 1,
  'scope': 'nutrition',
  'consent_policy_version': '1',
  'record_kinds': ['slot_layout', 'slot_meal'],
  'max_batch_size': 100,
  'max_batch_bytes': 4194304,
  'max_page_size': 100,
  'max_record_bytes': 65536,
};
const _deviceId = 'custom-slot-test-device';
final _keyId = List.filled(64, 'a').join();

http.Response _json(http.Request request, Object body, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

Future<SupabaseCloudRestoreV2Transport> _open(
  Future<http.Response> Function(http.Request) handle, {
  bool Function()? isCurrent,
}) async {
  final client = SupabaseClient(
    'https://custom-slot-transport.invalid',
    'synthetic-public-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: CommunityOwnerHttpClient(MockClient(handle)),
  );
  addTearDown(client.dispose);
  await client.auth.recoverSession(
    jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
  );
  return SupabaseCloudRestoreV2Transport(
    client,
    ownerId: rewardsOwnerA,
    isCurrent: isCurrent,
  );
}

void main() {
  test(
    'discovers limits and sends a keyed batch without altering legacy RPCs',
    () async {
      final requests = <http.Request>[];
      const batch = [
        {
          'operation_id': 'layout-op',
          'record': {'record_kind': 'slot_layout'},
        },
        {
          'operation_id': 'meal-op',
          'record': {'record_kind': 'slot_meal'},
        },
      ];
      const page = {
        'protocol_version': 1,
        'scope': 'nutrition',
        'key_version': 2,
        'receipts': [],
        'records': [],
        'cursor': 17,
        'has_more': true,
      };
      final transport = await _open((request) async {
        requests.add(request);
        final params = jsonDecode(request.body) as Map;
        return switch (request.url.pathSegments.last) {
          _customRpc =>
            params['p_device_id'] == null
                ? _json(request, _capabilities)
                : _json(request, page),
          'bil_sync_records_v2' => _json(request, {
            'scope': 'nutrition',
            'cursor': 3,
          }),
          'bil_sync_nutrition_sidecars_v1' => _json(request, {'cursor': 7}),
          _ => throw StateError('Unexpected RPC ${request.url.path}'),
        };
      });
      final CloudCustomDiarySlotsTransport custom = transport;
      expect(await custom.customDiarySlotsCapabilities(), _capabilities);
      expect(
        await custom.syncCustomDiarySlots(
          deviceId: _deviceId,
          cursor: 12,
          operations: batch,
          limit: 40,
          keyId: _keyId,
        ),
        page,
      );
      await transport.exchange(
        deviceId: _deviceId,
        scope: 'nutrition',
        cursor: 2,
        operations: const [],
        limit: 100,
      );
      await transport.exchangeNutritionSidecars(
        deviceId: _deviceId,
        cursor: 6,
        operations: const [],
        limit: 100,
      );

      expect(requests.map((request) => request.url.path), [
        '/rest/v1/rpc/$_customRpc',
        '/rest/v1/rpc/$_customRpc',
        '/rest/v1/rpc/bil_sync_records_v2',
        '/rest/v1/rpc/bil_sync_nutrition_sidecars_v1',
      ]);
      final token = RewardsRpcFixture.session(rewardsOwnerA)['access_token'];
      expect(
        requests.map((request) => request.headers['authorization']),
        everyElement('Bearer $token'),
      );
      expect(requests.map((request) => jsonDecode(request.body)), [
        {'p_key_id': null},
        {
          'p_device_id': _deviceId,
          'p_cursor': 12,
          'p_operations': batch,
          'p_limit': 40,
          'p_key_id': _keyId,
        },
        {
          'p_device_id': _deviceId,
          'p_scope': 'nutrition',
          'p_cursor': 2,
          'p_operations': [],
          'p_limit': 100,
        },
        {
          'p_device_id': _deviceId,
          'p_cursor': 6,
          'p_operations': [],
          'p_limit': 100,
        },
      ]);
    },
  );

  for (final code in ['PGRST202', '42883', '42501']) {
    test(
      'only missing RPC is treated as unavailable during discovery ($code)',
      () async {
        final transport = await _open(
          (request) async => _json(request, {
            'code': code,
            'message': 'fixture',
          }, status: code == '42501' ? 403 : 404),
        );
        final call = transport.customDiarySlotsCapabilities();
        if (code == '42501') {
          await expectLater(
            call,
            throwsA(
              isA<PostgrestException>().having(
                (error) => error.code,
                'code',
                code,
              ),
            ),
          );
        } else {
          expect(await call, isEmpty);
        }
      },
    );
  }

  for (final override in <Map<String, Object?>>[
    {
      'record_kinds': ['slot_layout', 'slot_layout'],
    },
    {'max_record_bytes': 65537},
    {'max_record_bytes': 0},
    {'protocol_version': 1.0},
    {'max_page_size': null},
  ]) {
    test('discovery rejects invalid capabilities $override', () async {
      final transport = await _open(
        (request) async => _json(request, {..._capabilities, ...override}),
      );
      await expectLater(
        transport.customDiarySlotsCapabilities(),
        throwsFormatException,
      );
    });
  }

  test('discovers smaller positive server limits', () async {
    final capability = {..._capabilities, 'max_record_bytes': 32768};
    final transport = await _open(
      (request) async => _json(request, capability),
    );
    expect(await transport.customDiarySlotsCapabilities(), capability);
  });

  for (final (code, message, isMismatch) in [
    ('42501', 'cloud_key_revision_mismatch', true),
    ('42501', 'cloud_restore_scope_consent_required', false),
    ('22023', 'cloud_key_revision_mismatch', false),
  ]) {
    test('sync only maps exact SQL key mismatch ($code, $message)', () async {
      final transport = await _open(
        (request) async =>
            _json(request, {'code': code, 'message': message}, status: 403),
      );
      await expectLater(
        transport.syncCustomDiarySlots(
          deviceId: _deviceId,
          cursor: 0,
          operations: const [],
          limit: 100,
          keyId: _keyId,
        ),
        throwsA(
          isMismatch
              ? isA<CloudCustomDiaryKeyMismatch>()
              : isA<PostgrestException>()
                    .having((error) => error.code, 'code', code)
                    .having((error) => error.message, 'message', message),
        ),
      );
    });
  }

  test('discards a sync response after the owner binding is retired', () async {
    final entered = Completer<void>();
    final response = Completer<http.Response>();
    late http.Request capturedRequest;
    var isCurrent = true;
    final transport = await _open((request) {
      capturedRequest = request;
      entered.complete();
      return response.future;
    }, isCurrent: () => isCurrent);
    final result = expectLater(
      transport.syncCustomDiarySlots(
        deviceId: _deviceId,
        cursor: 0,
        operations: const [],
        limit: 100,
        keyId: _keyId,
      ),
      throwsA(isA<CommunityOwnerOperationCancelled>()),
    );
    await entered.future.timeout(const Duration(seconds: 10));
    isCurrent = false;
    response.complete(_json(capturedRequest, {'cursor': 1}));
    await result;
  });
}
