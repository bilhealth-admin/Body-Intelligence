import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/catalog_pack_digest_coalescer.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_search_request_scope.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _bytes = [1, 2, 3];
final _hash = sha256.convert(_bytes).toString();

Future<Digest> _read(
  CatalogPackDigestCoalescer reads,
  _GatedFile file, {
  FoodSearchRequestScope? scope,
  Object identity = 'same-file-snapshot',
}) => reads.read(
  file,
  canonicalPath: file.path,
  identity: identity,
  size: _bytes.length,
  expectedSha256: _hash,
  retired: scope?.retired,
  isRetired: scope == null ? null : () => scope.isRetired,
);

void main() {
  test(
    'overlapping digest reads share only live work and one retirement preserves the other caller',
    () async {
      final reads = CatalogPackDigestCoalescer();
      final file = _GatedFile();
      final first = FoodSearchRequestScope();
      final second = FoodSearchRequestScope();
      final a = _read(reads, file, scope: first);
      final b = _read(reads, file, scope: second);
      expect(file.streams, hasLength(1));
      final retired = expectLater(
        a,
        throwsA(isA<CatalogPackVerificationCancelled>()),
      );
      first.cancel();
      await retired;
      expect(file.cancelled, 0);
      file.streams.single.add(_bytes);
      await file.streams.single.close();
      expect((await b).toString(), _hash);
      second.cancel();
    },
  );

  test(
    'last caller retirement cancels private I/O and a later lookup starts a fresh stream',
    () async {
      final reads = CatalogPackDigestCoalescer();
      final file = _GatedFile();
      final first = FoodSearchRequestScope();
      final second = FoodSearchRequestScope();
      final a = _read(reads, file, scope: first);
      final b = _read(reads, file, scope: second);
      final rejected = Future.wait([
        expectLater(a, throwsA(isA<CatalogPackVerificationCancelled>())),
        expectLater(b, throwsA(isA<CatalogPackVerificationCancelled>())),
      ]);
      first.cancel();
      second.cancel();
      await rejected;
      expect(file.cancelled, 1);
      expect(file.streams.single.hasListener, isFalse);
      final fresh = _read(reads, file);
      expect(file.streams, hasLength(2));
      file.streams.last.add(_bytes);
      await file.streams.last.close();
      expect((await fresh).toString(), _hash);
    },
  );

  test(
    'finished digests are not cached and same-size corruption cannot reuse success',
    () async {
      final reads = CatalogPackDigestCoalescer();
      final file = _GatedFile();
      final first = _read(reads, file);
      file.streams.single.add(_bytes);
      await file.streams.single.close();
      await first;
      final changed = _read(reads, file);
      final rejected = expectLater(changed, throwsStateError);
      expect(file.streams, hasLength(2));
      file.streams.last.add([9, 2, 3]);
      await file.streams.last.close();
      await rejected;
      final restored = _read(reads, file);
      expect(file.streams, hasLength(3));
      file.streams.last.add(_bytes);
      await file.streams.last.close();
      expect((await restored).toString(), _hash);
    },
  );

  test('different file snapshots do not join an old in-flight read', () async {
    final reads = CatalogPackDigestCoalescer();
    final file = _GatedFile();
    final old = _read(reads, file, identity: 'original');
    final replacement = _read(reads, file, identity: 'replaced');
    final rejected = expectLater(replacement, throwsStateError);
    expect(file.streams, hasLength(2));
    file.streams.first.add(_bytes);
    file.streams.last.add([9, 2, 3]);
    await Future.wait(file.streams.map((stream) => stream.close()));
    expect((await old).toString(), _hash);
    await rejected;
  });

  test(
    'superseding an actual local picker input retires its catalog lookup scope',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final entered = Completer<FoodSearchRequestScope>();
      final exited = Completer<void>();
      final authority = FoodRuntimeSearchAuthority(
        FoodRepository(database),
        requireDeferredPickerDetails: true,
        catalogResolver: () async {
          final scope = FoodSearchRequestScope.current!;
          entered.complete(scope);
          try {
            await scope.retired;
            throw const CatalogPackVerificationCancelled();
          } finally {
            exited.complete();
          }
        },
      );
      final subscription = authority
          .searchWithPreviewsProgressively(
            'rice',
            remoteDebounce: const Duration(minutes: 1),
          )
          .listen((_) {});
      try {
        final scope = await entered.future.timeout(const Duration(seconds: 5));
        expect(scope.isRetired, isFalse);
        await subscription.cancel();
        await exited.future.timeout(const Duration(seconds: 5));
        expect(scope.isRetired, isTrue);
      } finally {
        await subscription.cancel();
        await database.close();
      }
    },
  );
}

final class _GatedFile implements File {
  final streams = <StreamController<List<int>>>[];
  var cancelled = 0;
  @override
  String get path => '/synthetic-public-catalog.sqlite';
  @override
  Stream<List<int>> openRead([int? start, int? end]) {
    final stream = StreamController<List<int>>(onCancel: () => cancelled++);
    streams.add(stream);
    return stream.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
