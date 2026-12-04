import 'dart:io';

import 'package:body_intelligence_log/features/wellness/domain/wellness_content_pack.dart';
import 'package:body_intelligence_log/features/wellness/services/wellness_access_token.dart';
import 'package:body_intelligence_log/features/wellness/services/wellness_content_pack_manager.dart';
import 'package:body_intelligence_log/features/wellness/services/wellness_media_cache.dart';
import 'package:body_intelligence_log/features/wellness/services/wellness_video_stream.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final privateProfile =
      appFlavor?.toLowerCase() == 'admobqa' ||
      const String.fromEnvironment('BIL_ADMOB_QA_MODE').isNotEmpty;
  final url = Uri.https(
    'workouts.bilhealth.com',
    '/v2/objects/workouts/v1/home/movements/test.mp4',
  );
  final bytes = [11, 22, 33];
  final asset = WellnessMediaAsset(
    url: url,
    mimeType: 'video/mp4',
    sha256: sha256.convert(bytes).toString(),
    sizeBytes: bytes.length,
  );

  test('workout delivery follows the compiled QA identity or mode', () {
    expect(wellnessLocalMediaOnly, privateProfile);
  });

  if (!privateProfile) {
    test('the ordinary build still opens the canonical workout HEAD', () async {
      final client = _RequestTrap();
      final resolver = WellnessVideoStreamResolver(client: client);
      await expectLater(resolver.resolve(asset), throwsStateError);
      expect(client.opens, [#headUrl]);
    });
    return;
  }

  test(
    'private QA blocks playback and token reads before opening HTTP',
    () async {
      final client = _RequestTrap();
      var tokenReads = 0;
      String? token() {
        tokenReads++;
        return 'test-placeholder';
      }

      final resolver = WellnessVideoStreamResolver(
        client: client,
        accessTokenLoader: token,
      );
      expect(await resolver.resolve(asset), isNull);
      applyWellnessBearer(_UntouchedRequest(), token, url);
      expect(tokenReads, 0);
      expect(client.opens, isEmpty);
    },
  );

  test('online private QA can use only a digest-verified local file', () async {
    final client = _RequestTrap();
    final dir = await Directory.systemTemp.createTemp('wellness-qa-');
    addTearDown(() => dir.delete(recursive: true));
    final cache = WellnessMediaCache(
      client: client,
      directory: dir,
      accessTokenLoader: () => throw StateError('Unexpected token read'),
    );
    expect(await cache.resolveStream(asset, online: true), isNull);
    expect((await cache.resolve(asset, online: true)).isReady, isFalse);
    final file = File(p.join(dir.path, '${asset.sha256}.mp4'));
    await file.writeAsBytes([0, 0, 0]);
    expect((await cache.resolve(asset, online: true)).isReady, isFalse);
    await file.writeAsBytes(bytes);
    final result = await cache.resolve(asset, online: true);
    expect(result.fromCache, isTrue);
    expect(await result.file!.readAsBytes(), bytes);
    expect(client.opens, isEmpty);
  });

  test(
    'private catalog and paid pack stop before HTTP, entitlement and session',
    () async {
      final client = _RequestTrap();
      final dir = await Directory.systemTemp.createTemp('pack-qa-');
      addTearDown(() => dir.delete(recursive: true));
      var entitlementReads = 0;
      final manager = WellnessContentPackManager(
        client: client,
        packsDirectory: dir,
        entitlementLoader: () async {
          entitlementReads++;
          throw StateError('Unexpected entitlement read');
        },
        accessTokenLoader: () => throw StateError('Unexpected token read'),
      );
      expect(await manager.fetchCatalog(), isEmpty);
      final pack = WellnessContentPack(
        id: 'qa-workout',
        version: 1,
        type: WellnessContentType.workouts,
        title: 'Workout',
        description: '',
        locale: 'en',
        downloadUrl: url.resolve('../packs/test.json'),
        sizeBytes: bytes.length,
        sha256: asset.sha256,
        itemCount: 1,
        minimumAccess: WellnessContentAccess.pro,
      );
      await expectLater(
        manager.install(pack),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'reason',
            contains('private QA'),
          ),
        ),
      );
      expect(entitlementReads, 0);
      expect(client.opens, isEmpty);
      expect(dir.listSync(), isEmpty);
      expect(await manager.installedPacks(), isEmpty);
    },
  );
}

class _RequestTrap implements HttpClient {
  final opens = <Symbol>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    opens.add(invocation.memberName);
    throw StateError('Unexpected transport call');
  }
}

class _UntouchedRequest implements HttpClientRequest {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected request access');
}
