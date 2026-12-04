import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_engine.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_journal.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_remote.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_operation.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../community/support/community_rewards_rpc_fixture.dart';

const _epoch = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _device = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _operation = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const _event = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

void main() {
  late SupabaseClient client;
  late DiaryEventSyncRemote remote;
  late List<Map<String, Object?>> requests;
  late FutureOr<Map<String, Object?>> Function(String method) respond;

  const envelope = {'protocol_version': 1, 'scope': 'exercise_history'};
  const consent = {
    'consent_policy_version': 1,
    'granted': true,
    'consent_revision': 1,
    'consent_epoch': _epoch,
  };

  setUp(() async {
    requests = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    client = SupabaseClient(
      'https://diary-event-fixture.invalid',
      'synthetic-public-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: CommunityOwnerHttpClient(
        MockClient((request) async {
          final method = request.url.pathSegments.last;
          requests.add({
            'rpc': method,
            ...jsonDecode(request.body) as Map<String, Object?>,
          });
          return http.Response(
            jsonEncode({...envelope, ...await respond(method)}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      ),
    );
    await client.auth.recoverSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    remote = DiaryEventSyncRemote(
      client: client,
      ownerId: rewardsOwnerA,
      scope: DiaryEventSyncScope.exerciseHistory,
      isCurrent: () => true,
      primitive: const MethodChannelSystemAesGcmPrimitive(),
    );
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await client.dispose();
  });

  test(
    'consent, separate key, exact outbox bytes and ordered remote tombstone',
    () async {
      var recordKey = '';
      respond = (method) => switch (method) {
        'bil_diary_event_state_v1' => consent,
        'bil_set_diary_event_consent_v1' => consent,
        'bil_diary_event_scope_key_v1' => {
          'consent_epoch': _epoch,
          'key_material': base64Encode(List.filled(32, 12)),
        },
        'bil_diary_event_exchange_v1' => {
          'consent_epoch': _epoch,
          'receipts': [
            {
              'operation_id': _operation,
              'record_key': recordKey,
              'disposition': 'applied',
              'record_revision': 2,
              'change_sequence': 8,
              'replayed':
                  requests.where((call) => call['rpc'] == method).length == 2,
            },
          ],
          'records': [
            {
              'record_key': recordKey,
              'record_revision': 2,
              'change_sequence': 8,
              'tombstone': true,
              'sealed': null,
            },
          ],
          'next_cursor': 8,
          'has_more': false,
        },
        _ => throw StateError('Unexpected RPC'),
      };
      expect(await remote.readConsent(), (revision: 1, epoch: _epoch));
      await remote.setConsent(granted: true, currentRevision: 0);
      expect(requests[1], {
        'rpc': 'bil_set_diary_event_consent_v1',
        'p_scope': 'exercise_history',
        'p_granted': true,
        'p_policy_version': 1,
        'p_expected_consent_revision': 0,
      });
      final codec = await remote.resolveCodec(_epoch);
      recordKey = codec.recordKeyFor(_event);
      final delete = codec.delete(
        eventUuid: _event,
        operationId: _operation,
        expectedRevision: 1,
      );
      for (final retry in [false, true]) {
        final page = await remote.exchange(
          epoch: _epoch,
          deviceId: _device,
          cursor: 7,
          sealedOperations: [delete],
        );
        expect(page.nextCursor, 8);
        expect(page.records.single['tombstone'], isTrue);
        expect(page.receipts.single['replayed'], retry);
      }
      expect(requests[3], requests[4]);
      expect(requests[3]['p_operations'], [delete]);
    },
  );

  test(
    'refuses to advance a cursor past records accepted from the server',
    () async {
      respond = (_) => {
        'consent_epoch': _epoch,
        'receipts': [],
        'records': [],
        'next_cursor': 7,
        'has_more': false,
      };
      await expectLater(
        remote.exchange(
          epoch: _epoch,
          deviceId: _device,
          cursor: 6,
          sealedOperations: [],
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'bounded engine resumes at the SQLite cursor and obeys consent denial',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: rewardsOwnerA,
      );
      addTearDown(db.close);
      await LocalDataAccountBoundary(db).bindAuthenticatedOwner(rewardsOwnerA);
      final preferences = PreferencesRepository(db);
      final journal = DiaryEventSyncJournal(
        database: db,
        ownerId: rewardsOwnerA,
        scope: DiaryEventSyncScope.exerciseHistory,
        isCurrent: () => true,
      );
      final engine = DiaryEventSyncEngine(
        remote: remote,
        journal: journal,
        deviceId: _device,
        apply: (change) async {
          await preferences.set(
            'fixture.appliedSequence',
            change.sequence.toString(),
          );
          return DiaryEventApplyOutcome.applied;
        },
      );
      final cursors = <int>[];
      var consented = true;
      respond = (method) {
        if (method == 'bil_diary_event_state_v1') {
          return consented
              ? consent
              : {
                  'consent_policy_version': 1,
                  'granted': false,
                  'consent_revision': 2,
                  'consent_epoch': null,
                };
        }
        if (method == 'bil_diary_event_scope_key_v1') {
          return {
            'consent_epoch': _epoch,
            'key_material': base64Encode(List.filled(32, 12)),
          };
        }
        expect(method, 'bil_diary_event_exchange_v1');
        final cursor = requests.last['p_cursor']! as int;
        cursors.add(cursor);
        return {
          'consent_epoch': _epoch,
          'receipts': [],
          'records': [
            {
              'record_key': cursor == 0 ? 'a' * 64 : 'b' * 64,
              'record_revision': 1,
              'change_sequence': cursor + 1,
              'tombstone': true,
              'sealed': null,
            },
          ],
          'next_cursor': cursor + 1,
          'has_more': cursor == 0,
        };
      };
      final first = await engine.run(pageBudget: 1);
      expect(first.caughtUp, isFalse);
      expect(first.downloaded, 1);
      expect(await preferences.get('fixture.appliedSequence'), '1');
      final resumed = await engine.run();
      expect(resumed.caughtUp, isTrue);
      expect(resumed.downloaded, 1);
      expect(await preferences.get('fixture.appliedSequence'), '2');
      expect(cursors, [0, 1]);

      consented = false;
      final revoked = await engine.run();
      expect(revoked.consented, isFalse);
      expect(revoked.pages, 0);
      expect(cursors, [0, 1]);
    },
  );

  test(
    'an account A to B to A transition retires the original response',
    () async {
      final received = Completer<void>();
      final release = Completer<void>();
      respond = (_) async {
        received.complete();
        await release.future;
        return consent;
      };
      final inFlight = remote.readConsent();
      final cancelled = expectLater(
        inFlight,
        throwsA(isA<CommunityOwnerOperationCancelled>()),
      );
      await received.future;
      try {
        for (final owner in [rewardsOwnerB, rewardsOwnerA]) {
          await client.auth.recoverSession(
            jsonEncode(RewardsRpcFixture.session(owner)),
          );
        }
      } finally {
        release.complete();
      }
      await cancelled;
      expect(requests, hasLength(1));
    },
  );
}
