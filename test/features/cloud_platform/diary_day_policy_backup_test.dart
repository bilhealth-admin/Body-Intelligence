import 'dart:collection';
import 'dart:convert';

import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_account_key_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_platform_ports.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_day_policy_backup.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/supabase_diary_day_policy_backup.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

const _owner = '25cc0000-0000-4000-8000-000000000001';
const _other = '25cc0000-0000-4000-8000-000000000002';
const _epoch = '25cc0000-0000-4000-8000-000000000101';
const _renewed = '25cc0000-0000-4000-8000-000000000102';
const _operation = '25cc0000-0000-4000-8000-000000000201';
const _sealed = <String, Object?>{
  '_bil_cipher_v': 1,
  'alg': 'A256GCM',
  'nonce': 'ZZZZZZZZZZZZZZZZ',
  'ciphertext': 'zzzzzzzzzzzzzzzzzzzzzzzz',
};
const _custom = <String, Object?>{
  'version': 1,
  'mode': 'customCutoff',
  'zoneId': 'America/New_York',
  'cutoffMinutes': 240,
};

Map<String, Object?> _state({
  int consentRevision = 1,
  String? epoch = _epoch,
  int recordRevision = 0,
  Map<String, Object?>? payload,
}) => {
  'protocol_version': 1,
  'scope': 'diary_day_policy',
  'consent_policy_version': '1',
  'granted': epoch != null,
  'consent_revision': consentRevision,
  'consent_epoch': epoch,
  'record_revision': recordRevision,
  'payload': payload,
};

Map<String, Object?> _opened({
  String owner = _owner,
  String epoch = _epoch,
  int revision = 2,
  Map<String, Object?> policy = _custom,
}) => {
  'schema': 'bil.diary-day-policy.backup.v1',
  'owner_id': owner,
  'consent_epoch': epoch,
  'record_revision': revision,
  'policy': policy,
};

final class _FixtureCipher implements CloudPayloadCipher {
  int encryptions = 0, decryptions = 0;
  Map<String, Object?>? cleartext;
  Map<String, Object?> opened = _opened();

  @override
  bool get isAvailable => true;

  @override
  Future<Map<String, Object?>> encrypt(Map<String, Object?> value) async {
    encryptions++;
    cleartext = value;
    return _sealed;
  }

  @override
  Future<Map<String, Object?>> decrypt(Map<String, Object?> ciphertext) async {
    decryptions++;
    expect(ciphertext, _sealed);
    return opened;
  }
}

final class _Fixture {
  final cipher = _FixtureCipher();
  final replies = Queue<Object?>();
  final calls = <(String, Map<String, Object?>)>[];
  bool keyAvailable = true;

  DiaryDayPolicyBackupClient client([String owner = _owner]) =>
      DiaryDayPolicyBackupClient(
        ownerId: owner,
        rpc: (name, params) async {
          calls.add((name, params));
          return replies.removeFirst();
        },
        withOwner: _withOwner,
        resolveCipher: () async => keyAvailable ? cipher : null,
        locationForId: tz.getLocation,
      );

  Future<T> _withOwner<T>(Future<T> Function() action) => action();
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  test(
    'backup retains recorded-wake mode and manual fallback without sleep observations',
    () async {
      final fixture = _Fixture();
      final client = fixture.client();
      final policy = DiaryDayPolicy.custom(
        zoneId: 'America/New_York',
        cutoffMinutes: 240,
        followsRecordedWake: true,
      ).withObservedWakeTimes([DateTime.utc(2025, 11, 2, 11)]);
      fixture.replies.addAll([_state(), _state()]);
      final state = await client.readState();
      await client.prepareWrite(
        expected: state,
        confirmedPolicy: policy,
        operationId: _operation,
      );
      final saved = {..._custom, 'mode': 'recordedWake'};
      expect(fixture.cipher.cleartext?['policy'], saved);
      fixture.cipher.opened = _opened(policy: saved);
      fixture.replies.addAll([
        _state(recordRevision: 2, payload: _sealed),
        _state(recordRevision: 2, payload: _sealed),
      ]);
      final restored = (await client.restore()).policy!;
      expect(restored.followsRecordedWake, isTrue);
      expect(
        restored.resolve(occurredAt: DateTime.utc(2025, 11, 2, 11)).source,
        DiaryDaySource.wakeFallback,
      );
    },
  );

  test(
    'Supabase transport only calls the independent RPC for a current owner',
    () async {
      final calls = <String>[];
      final supabase = SupabaseClient(
        'https://diary-policy.invalid',
        'synthetic-publishable-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: CommunityOwnerHttpClient(
          MockClient((request) async {
            calls.add(request.url.path);
            final isRead = request.url.path.endsWith(
              '/bil_diary_day_policy_state_v1',
            );
            return http.Response(
              jsonEncode(
                isRead
                    ? _state()
                    : {
                        'message': 'diary_policy_consent_conflict',
                        'code': '40001',
                      },
              ),
              isRead ? 200 : 409,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );
      addTearDown(supabase.dispose);
      var visitCurrent = true;
      final client = supabaseDiaryDayPolicyBackupClient(
        client: supabase,
        ownerId: _owner,
        isCurrent: () => visitCurrent,
        keys: CloudAccountKeyRepository(client: supabase),
        crypto: const MethodChannelSystemAesGcmPrimitive(),
        locationForId: tz.getLocation,
      );
      await expectLater(client.readState(), throwsA(isA<AuthException>()));
      final claims = base64Url
          .encode(utf8.encode(jsonEncode({'sub': _owner, 'exp': 4102444800})))
          .replaceAll('=', '');
      await supabase.auth.setInitialSession(
        jsonEncode({
          'access_token': 'e30.$claims.synthetic',
          'refresh_token': 'synthetic-diary-refresh',
          'token_type': 'bearer',
          'expires_in': 3600,
          'user': {
            'id': _owner,
            'aud': 'authenticated',
            'app_metadata': <String, Object?>{},
            'user_metadata': <String, Object?>{},
            'created_at': '2026-10-12T00:00:00Z',
          },
        }),
      );
      final state = await client.readState();
      expect(state.granted, isTrue);
      await expectLater(
        client.setConsent(expected: state, granted: false),
        throwsA(isA<DiaryDayPolicyBackupConflict>()),
      );
      visitCurrent = false;
      await expectLater(client.readState(), throwsA(isA<AuthException>()));
      expect(calls, [
        '/rest/v1/rpc/bil_diary_day_policy_state_v1',
        '/rest/v1/rpc/bil_record_diary_day_policy_consent_v1',
      ]);
    },
  );

  test(
    'one sealed operation is reused for retry and bound to normalized owner policy',
    () async {
      final f = _Fixture();
      final client = f.client();
      f.replies.addAll([
        _state(consentRevision: 0, epoch: null),
        _state(),
        _state(),
        {'record_revision': 1},
        {'record_revision': 1},
      ]);
      final initial = await client.readState();
      final consent = await client.setConsent(expected: initial, granted: true);
      expect(f.calls[1].$1, 'bil_record_diary_day_policy_consent_v1');
      expect(f.calls[1].$2, {
        'p_granted': true,
        'p_policy_version': '1',
        'p_expected_consent_revision': 0,
      });
      final pending = await client.prepareWrite(
        expected: consent,
        confirmedPolicy: DiaryDayPolicy.custom(
          zoneId: 'America/New_York',
          cutoffMinutes: 240,
        ),
        operationId: _operation,
      );
      expect(f.cipher.cleartext, _opened(revision: 1));
      expect(await client.submit(pending), 1);
      expect(await client.submit(pending), 1);
      expect(f.cipher.encryptions, 1);
      expect(f.calls[3].$1, 'bil_write_diary_day_policy_v1');
      expect(f.calls[3].$2, {
        'p_consent_epoch': _epoch,
        'p_operation_id': _operation,
        'p_expected_revision': 0,
        'p_payload': _sealed,
      });
      expect(f.calls[4], f.calls[3]);
      final callsBeforeWrongOwner = f.calls.length;
      await expectLater(f.client(_other).submit(pending), throwsStateError);
      expect(f.calls, hasLength(callsBeforeWrongOwner));
    },
  );

  test(
    'a replaced consent epoch retires a proposal before key access',
    () async {
      final f = _Fixture();
      final client = f.client();
      f.replies.addAll([_state(), _state(consentRevision: 3, epoch: _renewed)]);
      final stale = await client.readState();
      await expectLater(
        client.prepareWrite(
          expected: stale,
          confirmedPolicy: const DiaryDayPolicy.calendar(),
          operationId: _operation,
        ),
        throwsA(isA<DiaryDayPolicyBackupConflict>()),
      );
      expect(f.cipher.encryptions, 0);
      expect(f.calls.map((call) => call.$1), [
        'bil_diary_day_policy_state_v1',
        'bil_diary_day_policy_state_v1',
      ]);
    },
  );

  test(
    'restore validates plaintext before giving the verified owner its policy',
    () async {
      final f = _Fixture();
      final client = f.client();
      final saved = _state(recordRevision: 2, payload: _sealed);
      for (final invalid in [
        _opened(owner: _other),
        _opened(epoch: _renewed),
        _opened(revision: 1),
        _opened(policy: {..._custom, 'rawSleep': 'fixture'}),
        _opened(policy: {'version': 1, 'mode': 'unrecognized'}),
      ]) {
        f.cipher.opened = invalid;
        f.replies.add(saved);
        await expectLater(client.restore(), throwsFormatException);
      }
      f.cipher.opened = _opened();
      f.replies.addAll([saved, saved]);
      final restored = await client.restore();
      expect(restored.state.recordRevision, 2);
      expect(restored.policy?.cutoffMinutes, 240);
      expect(restored.policy?.zoneId, 'America/New_York');

      f.replies.addAll([saved, _state(consentRevision: 2, epoch: null)]);
      await expectLater(
        client.restore(),
        throwsA(isA<DiaryDayPolicyBackupConflict>()),
      );
    },
  );

  test(
    'missing capability, malformed envelope and missing key have no fallback',
    () async {
      final f = _Fixture();
      final client = f.client();
      f.replies.addAll([
        {..._state(), 'protocol_version': 2},
        _state(recordRevision: 1, payload: {..._sealed, 'nonce': 'bad'}),
        _state(recordRevision: 2, payload: _sealed),
        _state(consentRevision: 2, epoch: null),
      ]);
      await expectLater(client.readState(), throwsFormatException);
      await expectLater(client.restore(), throwsFormatException);
      f.keyAvailable = false;
      await expectLater(client.restore(), throwsStateError);
      final declined = await client.restore();
      expect(declined.state.granted, isFalse);
      expect(declined.policy, isNull);
      expect(f.cipher.decryptions, 0);
    },
  );
}
