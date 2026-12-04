import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/features/wellness/domain/wellness_content_pack.dart';
import 'package:body_intelligence_log/features/wellness/repositories/workout_release_catalog_repository.dart';
import 'package:body_intelligence_log/features/wellness/services/wellness_content_pack_manager.dart';
import 'package:body_intelligence_log/features/wellness/services/workout_release_verifier.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const root = 'artifacts/workout_media/cloudflare_runtime_v2';
  final summary = _readMap(File('$root/runtime_build_summary_v2.json'));
  final catalogSha = summary['catalogSha256'] as String;
  final catalogUrl = summary['catalogUrl'] as String;
  final catalogBytes = File(
    '$root/catalog/wellness-workouts-v2-$catalogSha.json',
  ).readAsBytesSync();
  test(
    'both pinned packs match the owner-approved workout runtime catalog',
    () async {
      final verifier = WorkoutReleaseVerifier(
        const WorkoutReleaseCatalogRepository().load,
      );
      expect(sha256.convert(catalogBytes).toString(), catalogSha);
      final catalog =
          jsonDecode(utf8.decode(catalogBytes)) as Map<String, dynamic>;
      expect(catalog['schema_version'], 2);

      final counts = <String, int>{};
      for (final rawDescriptor in catalog['packs'] as List) {
        final descriptor = WellnessContentPack.fromJson({
          'schema_version': 2,
          ...(rawDescriptor as Map<String, dynamic>),
        });
        expect(descriptor.minimumAccess, WellnessContentAccess.pro);
        expect(descriptor.downloadUrl.host, 'workouts.bilhealth.com');
        final packFile = File(
          '$root/packs/${descriptor.id}-v${descriptor.version}.json',
        );
        await verifier.validatePayload(packFile, descriptor);
        final packBytes = packFile.readAsBytesSync();
        expect(packBytes.length, descriptor.sizeBytes);
        expect(sha256.convert(packBytes).toString(), descriptor.sha256);
        final pack = jsonDecode(utf8.decode(packBytes)) as Map<String, dynamic>;
        final items = pack['items'] as List;
        counts[descriptor.id] = items.length;
        for (final rawItem in items) {
          final item = WellnessContentItem.fromJson(
            rawItem as Map<String, dynamic>,
            expectedType: WellnessContentType.workouts,
            schemaVersion: 2,
          );
          expect(item.imageMedia, isNotNull);
          expect(item.videoMedia, isNotNull);
          expect(item.imageMedia!.url.host, 'workouts.bilhealth.com');
          expect(item.videoMedia!.url.host, 'workouts.bilhealth.com');
          expect(item.imageMedia!.sha256, hasLength(64));
          expect(item.videoMedia!.sha256, hasLength(64));
          expect(item.rights!.mobile, isTrue);
          expect(item.rights!.paid, isTrue);
          expect(item.rights!.offline, isTrue);
        }
      }

      expect(counts, {
        'bil-workouts-home-v1': 200,
        'bil-workouts-gym-six-month-v1': 102,
      });
    },
  );

  test(
    'first-party catalog validates exact advertised SHA-256 and refuses redirect',
    () async {
      final valid = _ManifestClient(catalogBytes);
      final result = await WellnessContentPackManager(
        client: valid,
        catalogManifestUrl: catalogUrl,
      ).fetchCatalog();
      expect(result.map((pack) => pack.itemCount), [200, 102]);
      expect(valid.opens, [Uri.parse(catalogUrl)]);
      expect(valid.request.followRedirects, isFalse);

      final altered = _ManifestClient([...catalogBytes, 32]);
      await expectLater(
        WellnessContentPackManager(
          client: altered,
          catalogManifestUrl: catalogUrl,
        ).fetchCatalog(),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'reason',
            contains('SHA-256 pin'),
          ),
        ),
      );

      final redirected = _ManifestClient(
        catalogBytes,
        status: HttpStatus.found,
      );
      await expectLater(
        WellnessContentPackManager(
          client: redirected,
          catalogManifestUrl: catalogUrl,
        ).fetchCatalog(),
        throwsA(isA<HttpException>()),
      );
      expect(redirected.request.followRedirects, isFalse);
      expect(redirected.opens, [Uri.parse(catalogUrl)]);
    },
  );

  test('only canonical first-party catalog URLs may open a request', () async {
    for (final altered in [
      '$catalogUrl?alias=1',
      catalogUrl.replaceFirst(
        'workouts.bilhealth.com',
        'workouts.bilhealth.com.',
      ),
      catalogUrl.replaceFirst(catalogSha, 'unpinned'),
    ]) {
      final client = _ManifestClient(catalogBytes);
      await expectLater(
        WellnessContentPackManager(
          client: client,
          catalogManifestUrl: altered,
        ).fetchCatalog(),
        throwsA(isA<FormatException>()),
      );
      expect(client.opens, isEmpty);
    }

    final legacy = _ManifestClient(catalogBytes);
    final restored = await WellnessContentPackManager(
      client: legacy,
      catalogManifestUrl: 'https://staged-catalog.example.invalid/catalog.json',
    ).fetchCatalog();
    expect(restored.length, 2);
    expect(legacy.request.followRedirects, isTrue);
  });
}

Map<String, dynamic> _readMap(File file) =>
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

class _ManifestClient implements HttpClient {
  _ManifestClient(List<int> bytes, {int status = HttpStatus.ok})
    : request = _ManifestRequest(_ManifestResponse(bytes, status));

  final _ManifestRequest request;
  final opens = <Uri>[];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    opens.add(url);
    return request;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ManifestRequest implements HttpClientRequest {
  _ManifestRequest(this.response);

  final HttpClientResponse response;

  @override
  bool followRedirects = true;

  @override
  Future<HttpClientResponse> close() async => response;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ManifestResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _ManifestResponse(this.bytes, this.statusCode);

  final List<int> bytes;

  @override
  final int statusCode;

  @override
  int get contentLength => bytes.length;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
