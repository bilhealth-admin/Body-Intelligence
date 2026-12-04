import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/diary_day_sync_intents.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_v2_engine.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_v2_transport.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/supabase_cloud_restore_v2_transport.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../test/features/community/support/community_rewards_rpc_fixture.dart';

const _ownerA = '51000000-0000-4000-8000-000000000001';
const _ownerB = '51000000-0000-4000-8000-000000000002';
const _deviceA = 'closed-day-a';
const _deviceB = 'closed-day-b';
final _testKey = Uint8List.fromList(List.generate(32, (index) => index));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'ordinary encrypted closed day replays, restores and reopens through PostgreSQL',
    () async {
      final configPath = Platform.environment['BIL_LOCAL_RESTORE_CONFIG'];
      if (configPath == null) throw StateError('Use the opt-in cycle runner');
      final config = jsonDecode(File(configPath).readAsStringSync()) as Map;
      final url = Uri.parse(config['url']! as String);
      if (url.scheme != 'http' ||
          url.host != '127.0.0.1' ||
          !url.hasPort ||
          url.port < 1024 ||
          url.userInfo.isNotEmpty ||
          url.hasQuery ||
          url.hasFragment ||
          url.path.isNotEmpty ||
          config['nutrition_sidecars'] != true ||
          config['owner_a'] != _ownerA ||
          config['owner_b'] != _ownerB ||
          config['postgres_host'] != '127.0.0.1' ||
          !RegExp(
            r'^bil_qa_restore_[0-9]+$',
          ).hasMatch(config['database'] as String)) {
        throw StateError(
          'The closed-day cycle accepts only its synthetic loopback fixture',
        );
      }

      await HttpOverrides.runWithHttpOverrides(() async {
        final root = File(configPath).parent;
        final a = AppDatabase.forTesting(
          NativeDatabase(File('${root.path}/sidecar-a.sqlite')),
          localOwnerId: _ownerA,
        );
        final b = AppDatabase.forTesting(
          NativeDatabase(File('${root.path}/sidecar-b.sqlite')),
          localOwnerId: _ownerA,
        );
        final client = SupabaseClient(
          url.toString(),
          'synthetic-public-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: CommunityOwnerHttpClient(_FixtureHttp(url)),
        );
        try {
          await _signIn(client, _ownerA);
          await LocalDataAccountBoundary(a).bindAuthenticatedOwner(_ownerA);
          await LocalDataAccountBoundary(b).bindAuthenticatedOwner(_ownerA);
          await _setConsent(client, true);
          final transport = SupabaseCloudRestoreV2Transport(
            client,
            ownerId: _ownerA,
          );
          final loss = _LoseClosedDayReply(transport);
          expect(
            await transport.nutritionSidecarKinds(),
            contains('closed_day'),
          );
          final keyId = sha256.convert(_testKey).toString();
          CloudRestoreV2Engine engine(AppDatabase db, String device) =>
              CloudRestoreV2Engine(
                database: db,
                ownerId: _ownerA,
                deviceId: device,
                keyId: keyId,
                cipher: AesGcmCloudPayloadCipher(
                  _testKey,
                  primitive: _SyntheticNativeGcm(),
                ),
                transport: loss,
                ownerIsCurrent: () => client.auth.currentUser?.id == _ownerA,
                nutritionSidecarKey: _testKey,
                pageSize: 1,
              );

          final day = DateTime(2026, 6, 2, 12);
          final aDiary = DailyLogRepository(a);
          final bDiary = DailyLogRepository(b);
          await aDiary.save(date: day, notes: 'synthetic device A note');
          for (final table in ['daily_logs', 'foods', 'meals', 'meal_items']) {
            await b.customStatement(
              'INSERT INTO sqlite_sequence(name,seq) VALUES(?,?)',
              [table, 400],
            );
          }
          await bDiary.save(
            date: day,
            notes: 'synthetic device B note',
            steps: 1234,
          );
          expect(await b.select(b.meals).get(), isEmpty);
          final food = await FoodRepository(a).addFood(
            name: 'Synthetic oats',
            category: 'test',
            isCustom: true,
            calories: 360,
            protein: 13,
            carbs: 62,
            fats: 7,
            servingSize: 100,
            servingUnit: 'g',
          );
          await MealRepository(a).addReviewedFoodAtomically(
            date: day,
            mealType: 'breakfast',
            foodId: food,
            quantity: 70,
            quantityInGrams: true,
          );
          await aDiary.closeDay(day);
          final original = (await aDiary.getForDay(day))!;
          final closeWitness = (await DiaryDaySyncIntents(a).pending()).single;
          expect(original.calories, 252);
          final aEngine = engine(a, _deviceA);
          final bEngine = engine(b, _deviceB);
          final interrupted = await aEngine.run({'nutrition'});
          expect(loss.replyLost, isTrue);
          expect(interrupted.completed, isFalse);
          expect(interrupted.pending, 1);
          final committedBeforeRetry = await _readSidecar(transport);
          expect(committedBeforeRetry['server_revision'], 1);
          expect(committedBeforeRetry['mutation'], 'close');
          expect(
            committedBeforeRetry['record_id'],
            matches(RegExp(r'^[a-f0-9]{64}$')),
          );
          final payload = committedBeforeRetry['payload']! as Map;
          expect(
            payload.keys,
            unorderedEquals([
              '_bil_cipher_v',
              'alg',
              'key_id',
              'nonce',
              'ciphertext',
            ]),
          );
          expect(payload['alg'], 'A256GCM');
          expect(payload['key_id'], keyId);
          expect(payload.values, isNot(contains(closeWitness.dayKey)));

          final replay = await engine(a, _deviceA).run({'nutrition'});
          expect(replay.completed, isTrue, reason: replay.reason);
          expect(replay.pushed, 1);
          expect(loss.operations, hasLength(2));
          expect(loss.operations[1], equals(loss.operations[0]));
          expect(loss.receipts[0]['replayed'], isFalse);
          expect(loss.receipts[1]['replayed'], isTrue);
          expect(await DiaryDaySyncIntents(a).pending(), isEmpty);
          expect((await _readSidecar(transport))['server_revision'], 1);

          final pulled = await bEngine.run({'nutrition'});
          expect(pulled.completed, isTrue, reason: pulled.reason);
          final restored = (await bDiary.getForDay(day))!;
          expect(restored.id, isNot(original.id));
          expect(restored.uuid, isNot(original.uuid));
          expect(restored.lifecycleState, 'closed');
          expect(restored.closedAt?.toUtc(), original.closedAt?.toUtc());
          expect(restored.calories, original.calories);
          expect(restored.notes, 'synthetic device B note');
          expect(restored.steps, 1234);
          expect(
            (await b.select(b.mealItems).get()).single.id,
            isNot((await a.select(a.mealItems).get()).single.id),
          );
          expect((await bEngine.run({'nutrition'})).pushed, 0);

          await bDiary.reopenDay(day);
          final reopened = (await DiaryDaySyncIntents(b).pending()).single;
          expect(reopened.previousCloseTransitionId, closeWitness.transitionId);
          await _setConsent(client, false);
          await expectLater(
            transport.exchangeNutritionSidecars(
              deviceId: _deviceB,
              cursor: 0,
              operations: const [],
              limit: 1,
            ),
            throwsA(
              isA<PostgrestException>().having(
                (error) => error.message,
                'SQL consent guard',
                'cloud_restore_scope_consent_required',
              ),
            ),
          );
          final denied = await bEngine.run({'nutrition'});
          expect(denied.completed, isFalse);
          expect(denied.pushed, 0);
          expect(
            (await DiaryDaySyncIntents(b).pending()).single.transitionId,
            reopened.transitionId,
          );

          await _setConsent(client, true);
          expect((await _readSidecar(transport))['server_revision'], 1);
          final sentReopen = await bEngine.run({'nutrition'});
          expect(sentReopen.completed, isTrue, reason: sentReopen.reason);
          expect(sentReopen.pushed, 1);
          final serverReopen = await _readSidecar(transport);
          expect(serverReopen['record_id'], committedBeforeRetry['record_id']);
          expect(serverReopen['server_revision'], 2);
          expect(serverReopen['mutation'], 'reopen');

          final pulledReopen = await aEngine.run({'nutrition'});
          expect(pulledReopen.completed, isTrue, reason: pulledReopen.reason);
          final newA = (await aDiary.getForDay(day))!;
          expect(newA.lifecycleState, 'open');
          expect(newA.closedAt, isNull);
          expect(newA.notes, 'synthetic device A note');
          expect(await DiaryDaySyncIntents(a).pending(), isEmpty);
          expect(await DiaryDaySyncIntents(b).pending(), isEmpty);

          await _signIn(client, _ownerB);
          await client.rpc(
            'bil_record_consent',
            params: {
              'p_purpose': 'cloud_sync',
              'p_policy_version': '1',
              'p_granted': true,
            },
          );
          await _setConsent(client, true);
          final foreign =
              await SupabaseCloudRestoreV2Transport(
                client,
                ownerId: _ownerB,
              ).exchangeNutritionSidecars(
                deviceId: 'foreign-owner-device',
                cursor: 0,
                operations: const [],
                limit: 1,
              );
          expect(foreign['records'], isEmpty);
          expect(
            await File('${root.path}/sidecar-cycle-proof.json').writeAsString(
              jsonEncode({
                'stored_close_revision': 1,
                'replay_frozen_operation': true,
                'independent_peer_initially_without_meals': true,
                'consent_revocation_rejected': true,
                'stored_reopen_revision': 2,
                'second_synthetic_owner_reads_no_records': true,
                'scope':
                    'ordinary Dart engine, SDK loopback bridge, real PostgreSQL migration and .NET AES; synthetic auth and users',
              }),
            ),
            isA<File>(),
          );
        } finally {
          await client.dispose();
          await a.close();
          await b.close();
        }
      }, _RealFixtureNetwork());
    },
  );
}

Future<void> _signIn(
  SupabaseClient client,
  String owner,
) => client.auth.setInitialSession(
  jsonEncode({
    ...RewardsRpcFixture.session(owner),
    'access_token':
        'e30.${base64Url.encode(utf8.encode(jsonEncode({'sub': owner, 'exp': 4102444800, 'role': 'authenticated'}))).replaceAll('=', '')}.synthetic',
  }),
);

Future<void> _setConsent(SupabaseClient client, bool granted) async {
  await client.rpc(
    'bil_record_cloud_restore_consent_v2',
    params: {
      'p_scope': 'nutrition',
      'p_granted': granted,
      'p_policy_version': '1',
    },
  );
}

Future<Map> _readSidecar(SupabaseCloudRestoreV2Transport transport) async {
  final result = await transport.exchangeNutritionSidecars(
    deviceId: _deviceA,
    cursor: 0,
    operations: const [],
    limit: 2,
  );
  return (result['records']! as List).single as Map;
}

final class _RealFixtureNetwork extends HttpOverrides {}

final class _FixtureHttp extends http.BaseClient {
  _FixtureHttp(this.base);
  final Uri base;
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final uri = request.url;
    if (uri.scheme != base.scheme ||
        uri.host != base.host ||
        uri.port != base.port ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/rest/v1/rpc/')) {
      throw StateError('Unexpected non-fixture HTTP route');
    }
    request.followRedirects = false;
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

final class _SyntheticNativeGcm implements SystemAesGcmPrimitive {
  @override
  bool get isSupported => true;

  Future<String> _run(String mode, Uint8List key, String input) async {
    if (key.length != _testKey.length ||
        List.generate(key.length, (i) => key[i] == i).contains(false)) {
      throw StateError(
        'The native adapter accepts only the published synthetic key',
      );
    }
    final executable = Platform.environment['BIL_TEST_PWSH'];
    if (executable == null) {
      throw StateError('Synthetic native AES runner is required');
    }
    final process = await Process.start(executable, [
      '-NoProfile',
      '-File',
      'tools/qa/bil_synthetic_gcm_fixture.ps1',
      mode,
    ]);
    final output = process.stdout.transform(utf8.decoder).join();
    final drain = process.stderr.drain<void>();
    process.stdin.add(utf8.encode(input));
    await process.stdin.close();
    final result = await output;
    final status = await process.exitCode;
    await drain;
    if (status != 0) {
      throw const FormatException('Synthetic native AES operation failed');
    }
    return result;
  }

  @override
  Future<SystemAesGcmSealedPayload> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
  }) async {
    final reply =
        jsonDecode(await _run('encrypt', key, utf8.decode(plaintext))) as Map;
    return SystemAesGcmSealedPayload(
      nonce: base64Url.decode(reply['nonce']! as String),
      protectedBytes: base64Url.decode(reply['ciphertext']! as String),
    );
  }

  @override
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List protectedBytes,
  }) async => Uint8List.fromList(
    utf8.encode(
      await _run(
        'decrypt',
        key,
        jsonEncode({
          '_bil_cipher_v': 1,
          'alg': 'A256GCM',
          'nonce': base64Url.encode(nonce),
          'ciphertext': base64Url.encode(protectedBytes),
        }),
      ),
    ),
  );
}

final class _LoseClosedDayReply
    implements CloudRestoreV2Transport, CloudNutritionSidecarTransport {
  _LoseClosedDayReply(this.inner);
  final SupabaseCloudRestoreV2Transport inner;
  final operations = <Map<String, Object?>>[];
  final receipts = <Map>[];
  bool replyLost = false;

  @override
  Future<Map<String, Object?>> capabilities() => inner.capabilities();

  @override
  Future<Map<String, Object?>> consent() => inner.consent();

  @override
  Future<Map<String, Object?>> exchange({
    required String deviceId,
    required String scope,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
  }) => inner.exchange(
    deviceId: deviceId,
    scope: scope,
    cursor: cursor,
    operations: operations,
    limit: limit,
  );

  @override
  Future<Set<String>> nutritionSidecarKinds() => inner.nutritionSidecarKinds();

  @override
  Future<Map<String, Object?>> exchangeNutritionSidecars({
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
  }) async {
    final response = await inner.exchangeNutritionSidecars(
      deviceId: deviceId,
      cursor: cursor,
      operations: operations,
      limit: limit,
    );
    final closes = operations
        .where(
          (operation) =>
              operation['record_kind'] == 'closed_day' &&
              operation['mutation'] == 'close',
        )
        .toList();
    for (final close in closes) {
      this.operations.add(close);
      receipts.add(
        (response['receipts']! as List).cast<Map>().singleWhere(
          (receipt) => receipt['operation_id'] == close['operation_id'],
        ),
      );
    }
    if (closes.isNotEmpty && !replyLost) {
      replyLost = true;
      throw StateError(
        'Synthetic lost reply after real PostgreSQL close commit',
      );
    }
    return response;
  }
}
