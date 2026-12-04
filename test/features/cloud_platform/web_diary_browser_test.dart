@TestOn('browser')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_nutrition_snapshot_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/web_diary_configuration.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/web_diary_crypto.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/web_diary_sync.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_app.dart';
import 'package:body_intelligence_log/web_diary_main.dart' as entry;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'diary_event_sync_codec_browser_cases.dart';

void main() {
  _diaryEventSyncCodecCases();
  testWidgets(
    'default web entry stays disabled without isolated configuration',
    (tester) async {
      await entry.main();
      await tester.pump();
      expect(find.text('Private diary unavailable'), findsOneWidget);
      expect(find.text('Send sign-in code'), findsNothing);
    },
  );

  test(
    'isolated browser profile requires an exact approved origin and backend',
    () {
      bool allowed({
        bool enabled = true,
        EnvironmentProfile profile = EnvironmentProfile.testing,
        String page = 'https://diary.example.test/log',
        String backend = 'https://cloud.example.test',
        String? approvedBackend,
      }) => WebDiaryConfiguration.permits(
        optedIn: enabled,
        profile: profile,
        page: Uri.parse(page),
        approvedPage: 'https://diary.example.test',
        backend: backend,
        approvedBackend: approvedBackend ?? backend,
      );
      expect(allowed(), isTrue);
      expect(allowed(enabled: false), isFalse);
      expect(allowed(profile: EnvironmentProfile.production), isFalse);
      expect(allowed(page: 'https://diary.example.test.evil'), isFalse);
      expect(allowed(page: 'https://user@diary.example.test'), isFalse);
      expect(allowed(page: 'http://diary.example.test'), isFalse);
      expect(
        allowed(backend: 'https://${AppEnvironment.productionSupabaseHost}'),
        isFalse,
      );
      expect(
        allowed(backend: 'https://${AppEnvironment.productionSupabaseHost}.'),
        isFalse,
      );
      expect(allowed(backend: 'https://dev.bilhealth.com'), isFalse);
      expect(allowed(backend: 'https://diary.example.test'), isFalse);
      expect(allowed(approvedBackend: 'https://other.example.test'), isFalse);
    },
  );

  testWidgets('guest can see sign-in but cannot open the diary', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async =>
          SupabaseClient('https://unreachable.example.test', 'synthetic'),
    ))!;
    try {
      await tester.pumpWidget(WebDiaryApp(client: client));
      await tester.pump();
      expect(find.text('Send sign-in code'), findsOneWidget);
      expect(find.text('Sync diary'), findsNothing);
      expect(
        find.byKey(const Key('web-diary-restore-day-setting')),
        findsNothing,
      );
      expect(find.text('Search synced foods'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(client.dispose);
      await tester.pump();
    }
  });

  test('expired and anonymous sessions cannot unlock an owner database', () {
    Session session(
      String owner, {
      bool anonymous = false,
      bool expired = false,
    }) {
      final expiration = DateTime.now().toUtc().add(
        Duration(minutes: expired ? -30 : 30),
      );
      final payload = base64Url.encode(
        utf8.encode(
          jsonEncode({
            'sub': owner,
            'exp': expiration.millisecondsSinceEpoch ~/ 1000,
          }),
        ),
      );
      return Session(
        accessToken: 'eyJhbGciOiJub25lIn0.$payload.synthetic',
        tokenType: 'bearer',
        user: User(
          id: owner,
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-01-01',
          isAnonymous: anonymous,
        ),
      );
    }

    expect(signedWebDiaryOwner(null), isNull);
    expect(signedWebDiaryOwner(session('one', anonymous: true)), isNull);
    expect(signedWebDiaryOwner(session('one', expired: true)), isNull);
    expect(signedWebDiaryOwner(session('one')), 'one');
    expect(signedWebDiaryOwner(session('two')), 'two');
  });

  test(
    'browser WebCrypto reads standard AES-256-GCM and seals the BIL envelope',
    () async {
      final crypto = webDiaryCrypto();
      expect(crypto, isNotNull);
      final zeroKey = Uint8List(32);
      final sealed = Uint8List.fromList([
        0xce,
        0xa7,
        0x40,
        0x3d,
        0x4d,
        0x60,
        0x6b,
        0x6e,
        0x07,
        0x4e,
        0xc5,
        0xd3,
        0xba,
        0xf3,
        0x9d,
        0x18,
        0xd0,
        0xd1,
        0xc8,
        0xa7,
        0x99,
        0x99,
        0x6b,
        0xf0,
        0x26,
        0x5b,
        0x98,
        0xb5,
        0xd4,
        0x8a,
        0xb9,
        0x19,
      ]);
      expect(
        await crypto!.decrypt(
          key: zeroKey,
          nonce: Uint8List(12),
          protectedBytes: sealed,
        ),
        Uint8List(16),
      );
      final cipher = AesGcmCloudPayloadCipher(zeroKey, primitive: crypto);
      final diaryDay = DiaryDayEvidence.capture(
        const DiaryDayPolicy.calendar().resolve(
          occurredAt: DateTime.utc(2026, 11, 21, 1, 30),
          selectedDate: DateTime(2026, 11, 20),
        ),
        observedZoneId: 'Asia/Amman',
        observedOffset: const Duration(hours: 3),
      );
      final snapshot = CloudNutritionSnapshot(
        scope: 'nutrition',
        type: 'meal',
        id: 'test-meal',
        deleted: false,
        data: {
          'itemDiaryDayEvidenceV1': {'test-item': diaryDay.encode()},
        },
      );
      final synthetic = {
        'record_type': 'meal',
        'owner_id': 'test',
        'snapshot': snapshot.toJson(),
      };
      final payload = await cipher.encrypt(synthetic);
      expect(payload['alg'], 'A256GCM');
      expect(payload['_bil_cipher_v'], 1);
      expect(jsonEncode(payload), isNot(contains('Asia/Amman')));
      expect(jsonEncode(payload), isNot(contains('test-item')));
      expect(await cipher.decrypt(payload), synthetic);
      expect(
        (await cipher.encrypt(synthetic))['nonce'],
        isNot(payload['nonce']),
      );
      final wrong = AesGcmCloudPayloadCipher(
        Uint8List.fromList(List.filled(32, 1)),
        primitive: crypto,
      );
      await expectLater(wrong.decrypt(payload), throwsFormatException);
    },
  );
}
