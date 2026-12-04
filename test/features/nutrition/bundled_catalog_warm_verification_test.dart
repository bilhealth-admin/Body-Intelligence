import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_food_picker.dart';
import 'package:body_intelligence_log/features/nutrition/services/bundled_core_catalog_installer.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/active_mobile_catalog_resolver.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final class _OperationCounts {
  int digests = 0;
  int registryWrites = 0;
}

// File factories are observed, not production APIs. Unknown IO fails loudly.
final class _CountingFile implements File {
  _CountingFile(this.file, this.counts);
  final File file;
  final _OperationCounts counts;

  @override
  String get path => file.path;
  @override
  Uri get uri => file.uri;
  @override
  File get absolute => _CountingFile(file.absolute, counts);
  @override
  Directory get parent => file.parent;
  @override
  Future<bool> exists() => file.exists();
  @override
  Future<int> length() => file.length();
  @override
  Future<FileStat> stat() => file.stat();
  @override
  FileStat statSync() => file.statSync();
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      file.open(mode: mode);
  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      file.openSync(mode: mode);
  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      file.readAsString(encoding: encoding);
  @override
  Stream<List<int>> openRead([int? start, int? end]) {
    if (path.endsWith('bil_food_core.sqlite') ||
        path.endsWith('bil_food_core.sqlite.installing')) {
      counts.digests++;
    }
    return file.openRead(start, end);
  }

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) {
    if (path.endsWith('catalog_registry.json.writing')) counts.registryWrites++;
    return file.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
  }

  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) => file.writeAsBytes(bytes, mode: mode, flush: flush);
  @override
  Future<File> rename(String newPath) => file.rename(newPath);
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      file.delete(recursive: recursive);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnexpectedAssetRead extends CachingAssetBundle {
  int calls = 0;
  @override
  Future<ByteData> load(String key) async {
    calls++;
    throw StateError('Replacement requires a fresh verified bundled install');
  }
}

final class _NetworkMustNotStart extends TrustedFoodNetworkSearchResolver {
  int calls = 0;
  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async {
    calls++;
    throw StateError(
      'Read-only local benchmark must not issue a remote request',
    );
  }
}

final class _ObservedPrewarmResolver extends ActiveMobileCatalogResolver {
  _ObservedPrewarmResolver(Directory root)
    : super(rootResolver: () async => root);

  final _ioZone = Zone.current;
  Future<void>? preparation;
  int prepareCalls = 0;

  @override
  Future<void> prepareBundledCore() {
    prepareCalls++;
    final pending = _ioZone.run<Future<void>>(super.prepareBundledCore);
    preparation = pending;
    return pending;
  }
}

Future<({Directory root, File catalog})> _installedFixture() async {
  final root = await Directory.systemTemp.createTemp('bil-catalog-warm-qa-');
  addTearDown(() async {
    final tempRoot = p.normalize(p.absolute(Directory.systemTemp.path));
    final target = p.normalize(p.absolute(root.path));
    expect(p.isWithin(tempRoot, target), isTrue);
    expect(p.basename(target), startsWith('bil-catalog-warm-qa-'));
    await root.delete(recursive: true);
  });
  final catalog = File(
    p.join(
      root.path,
      'catalogs',
      BundledCoreCatalogInstaller.catalogVersion,
      'bil_food_core.sqlite',
    ),
  );
  await catalog.parent.create(recursive: true);
  await File(BundledCoreCatalogInstaller.assetPath).copy(catalog.path);
  return (root: root, catalog: catalog);
}

Future<T> _observeIo<T>(_OperationCounts counts, Future<T> Function() body) {
  final realIoZone = Zone.current;
  return IOOverrides.runZoned(
    body,
    createFile: (path) =>
        _CountingFile(realIoZone.run(() => File(path)), counts),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'one cold verification, no full-file digests or registry writes on warm searches',
    () async {
      final fixture = await _installedFixture();
      final counts = _OperationCounts();
      final bundle = _UnexpectedAssetRead();
      final installer = BundledCoreCatalogInstaller(bundle: bundle);
      final cold = Stopwatch()..start();
      await _observeIo(counts, () => installer.ensureInstalled(fixture.root));
      cold.stop();
      expect(
        counts.digests,
        1,
        reason: 'Initial SHA verification is mandatory',
      );
      expect(counts.registryWrites, 1);
      final warm = Stopwatch()..start();
      await _observeIo(counts, () async {
        for (var query = 0; query < 10; query++) {
          await installer.ensureInstalled(fixture.root);
        }
      });
      warm.stop();
      expect(counts.digests, 1, reason: 'Unchanged verified content is reused');
      expect(
        counts.registryWrites,
        1,
        reason: 'Identical registry is not rewritten',
      );
      expect(bundle.calls, 0);
      // This is a read-only fixture operation benchmark, not a device claim.
      debugPrint(
        jsonEncode({
          'benchmark': 'bundled_catalog_integrity_cold_then_ten_warm',
          'cold_us': cold.elapsedMicroseconds,
          'ten_warm_us': warm.elapsedMicroseconds,
          'digest_reads_total': counts.digests,
          'registry_writes_total': counts.registryWrites,
          'catalog_bytes': BundledCoreCatalogInstaller.expectedSizeBytes,
        }),
      );
    },
  );

  test(
    'concurrent first searches share a single verification and atomic registry write',
    () async {
      final fixture = await _installedFixture();
      final counts = _OperationCounts();
      final installer = BundledCoreCatalogInstaller(
        bundle: _UnexpectedAssetRead(),
      );
      await _observeIo(
        counts,
        () => Future.wait([
          installer.ensureInstalled(fixture.root),
          installer.ensureInstalled(fixture.root),
          installer.ensureInstalled(fixture.root),
        ]),
      );
      expect(counts.digests, 1);
      expect(counts.registryWrites, 1);
    },
  );

  test('changed file metadata forces SHA verification again', () async {
    final fixture = await _installedFixture();
    final counts = _OperationCounts();
    final installer = BundledCoreCatalogInstaller(
      bundle: _UnexpectedAssetRead(),
    );
    await _observeIo(counts, () => installer.ensureInstalled(fixture.root));
    await fixture.catalog.setLastModified(DateTime.utc(2025, 1, 2));
    await _observeIo(counts, () => installer.ensureInstalled(fixture.root));
    expect(counts.digests, 2);
    expect(counts.registryWrites, 1);
  });

  test(
    'same-size corrupted replacement never inherits the previous verification',
    () async {
      final fixture = await _installedFixture();
      final counts = _OperationCounts();
      final bundle = _UnexpectedAssetRead();
      final installer = BundledCoreCatalogInstaller(bundle: bundle);
      await _observeIo(counts, () => installer.ensureInstalled(fixture.root));
      final bytes = await fixture.catalog.readAsBytes();
      bytes[0] ^= 0xff;
      await fixture.catalog.writeAsBytes(bytes, flush: true);
      await fixture.catalog.setLastModified(DateTime.utc(2025, 2, 3));
      await expectLater(
        _observeIo(counts, () => installer.ensureInstalled(fixture.root)),
        throwsStateError,
      );
      expect(counts.digests, 2);
      expect(
        bundle.calls,
        1,
        reason: 'Invalid content requires a new verified asset',
      );
    },
  );

  test(
    'real Arabic local and installed phases produce a bounded cold-warm report',
    () async {
      final fixture = await _installedFixture();
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final resolver = ActiveMobileCatalogResolver(
        rootResolver: () async => fixture.root,
      );
      final network = _NetworkMustNotStart();
      final authority = FoodRuntimeSearchAuthority(
        FoodRepository(database),
        catalogResolver: resolver.openIfAvailable,
        networkSearchResolver: network,
      );
      final counts = _OperationCounts();
      final samples = <Map<String, Object?>>[];
      await _observeIo(counts, () async {
        for (final (query, name) in const [
          ('خيار', 'cucumber'),
          ('طماطم', 'tomato'),
          ('بام', 'okra'),
          ('باميه', 'okra'),
          ('خيار', 'cucumber'),
        ]) {
          final watch = Stopwatch()..start();
          final phases = <Map<String, Object?>>[];
          await for (final result
              in authority
                  .searchResultsProgressively(query, limit: 10)
                  .take(2)) {
            if (phases.isNotEmpty) {
              expect(
                result.source,
                FoodRuntimeSearchSource.catalogAndLocal,
                reason: query,
              );
              expect(
                result.foods.any(
                  (food) => food.name.toLowerCase().contains(name),
                ),
                isTrue,
                reason: query,
              );
            }
            phases.add({
              'source': result.source.name,
              'rows': result.foods.length,
              'elapsed_us': watch.elapsedMicroseconds,
            });
          }
          watch.stop();
          samples.add({'query': query, 'phases': phases});
        }
      });
      expect(
        network.calls,
        0,
        reason: 'Local phases must not wait for remote enrichment',
      );
      expect(
        counts.digests,
        1,
        reason: 'All unchanged catalog opens share verified bytes',
      );
      expect(counts.registryWrites, 1);
      debugPrint(
        jsonEncode({
          'benchmark': 'real_runtime_authority_arabic_local_installed_only',
          'samples': samples,
          'digest_reads_total': counts.digests,
          'registry_writes_total': counts.registryWrites,
          'remote_calls': network.calls,
          'device_timing_claim': false,
        }),
      );
    },
  );

  test(
    'bundled previews arrive before the full catalog lookup finishes',
    () async {
      final fixture = await _installedFixture();
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = FoodRepository(database);
      final resolver = ActiveMobileCatalogResolver(
        rootResolver: () async => fixture.root,
      );
      final fullLookupStarted = Completer<void>();
      final releaseFullLookup = Completer<void>();
      final counts = _OperationCounts();
      final authority = FoodRuntimeSearchAuthority(
        repository,
        catalogResolver: () async {
          fullLookupStarted.complete();
          await releaseFullLookup.future;
          return resolver.openIfAvailable();
        },
        bundledCoreResolver: resolver.openBundledCore,
        requireDeferredPickerDetails: true,
        networkSearchResolver: _NetworkMustNotStart(),
      );
      const query = 'rice red unenriched dry raw';
      const exactId = 'usda:2710838';

      await _observeIo(counts, () async {
        final firstCore = Completer<NutritionPreviewSearchResult>();
        final streamDone = Completer<void>();
        final seen = <NutritionPreviewSearchResult>[];
        final errors = <Object>[];
        final subscription = authority
            .searchWithPreviewsProgressively(query)
            .listen(
              (result) {
                seen.add(result);
                if (!firstCore.isCompleted &&
                    result.rows.any((row) => row.id == exactId)) {
                  firstCore.complete(result);
                }
              },
              onError: (Object error, StackTrace stack) {
                errors.add(error);
                if (!firstCore.isCompleted) {
                  firstCore.completeError(error, stack);
                }
              },
              onDone: streamDone.complete,
            );
        try {
          final first = await firstCore.future.timeout(
            const Duration(seconds: 8),
            onTimeout: () => throw StateError('Core preview was not published'),
          );
          expect(first.rows.whereType<CatalogNutritionPickerRow>(), isNotEmpty);
          await fullLookupStarted.future.timeout(
            const Duration(seconds: 8),
            onTimeout: () =>
                throw StateError('Full catalog lookup did not start'),
          );
          expect(releaseFullLookup.isCompleted, isFalse);
          expect(await repository.getFoods(), isEmpty);
        } finally {
          releaseFullLookup.complete();
          try {
            await streamDone.future.timeout(const Duration(seconds: 8));
          } finally {
            await subscription.cancel();
          }
        }
        expect(errors, isEmpty);
        expect(seen.last.rows.first.id, exactId);
        expect(counts.digests, 1);
        expect(await repository.getFoods(), isEmpty);
      });
    },
  );

  for (final (language, query) in const [('ar', 'م'), ('en', 'b')]) {
    test(
      'first $language key yields actual local compact rows cold and warm',
      () async {
        final fixture = await _installedFixture();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        final repository = FoodRepository(database);
        final resolver = ActiveMobileCatalogResolver(
          rootResolver: () async => fixture.root,
        );
        final network = _NetworkMustNotStart();
        final authority = FoodRuntimeSearchAuthority(
          repository,
          catalogResolver: resolver.openIfAvailable,
          networkSearchResolver: network,
        );
        final counts = _OperationCounts();
        final samples = await _observeIo(counts, () async {
          final reports = <Map<String, Object?>>[];
          for (final phase in const ['cold_verify', 'warm', 'warm_repeat']) {
            final stopwatch = Stopwatch()..start();
            final first = await authority
                .searchWithPreviewsProgressively(
                  query,
                  remoteDebounce: const Duration(minutes: 1),
                )
                .firstWhere((value) => value.rows.isNotEmpty)
                .timeout(const Duration(seconds: 5));
            final elapsed = stopwatch.elapsedMicroseconds;
            expect(first.source, FoodRuntimeSearchSource.catalogAndLocal);
            final rows = first.rows
                .whereType<CatalogNutritionPickerRow>()
                .toList();
            expect(rows, hasLength(first.rows.length));
            expect(rows.map((row) => row.id).toSet(), hasLength(rows.length));
            expect(rows.every((row) => row.id.startsWith('usda:')), isTrue);
            if (language == 'ar') {
              expect(rows.map((row) => row.id), contains('usda:173944'));
            }
            reports.add({
              'phase': phase,
              'query': query,
              'elapsed_us': elapsed,
              'rows': rows.length,
              'first_id': rows.first.id,
            });
          }
          return reports;
        });
        expect(counts.digests, 1);
        expect(counts.registryWrites, 1);
        expect(network.calls, 0);
        expect(await repository.getFoods(), isEmpty);
        debugPrint(
          jsonEncode({
            'benchmark': 'real_compact_catalog_first_character',
            'samples': samples,
            'remote_calls': network.calls,
            'catalog_sha256': BundledCoreCatalogInstaller.expectedSha256,
          }),
        );
      },
    );

    testWidgets('first $language key paints actual local picker rows', (
      tester,
    ) async {
      // The route still starts the real prewarm. Its fixture captures the
      // real-I/O zone so the 32 MB digest and registry write need no frame pumps.
      final (fixture, resolver) = (await tester.runAsync(() async {
        final fixture = await _installedFixture();
        return (fixture, _ObservedPrewarmResolver(fixture.root));
      }))!;
      addTearDown(() async => await resolver.preparation);
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = FoodRepository(database);
      final registry = File(p.join(fixture.root.path, 'catalog_registry.json'));
      expect(registry.existsSync(), isFalse);
      final network = _NetworkMustNotStart();
      final authority = FoodRuntimeSearchAuthority(
        repository,
        catalogResolver: resolver.openIfAvailable,
        networkSearchResolver: network,
      );
      tester.view.physicalSize = const Size(720, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final preparationWatch = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            activeMobileCatalogResolverProvider.overrideWithValue(resolver),
            foodRepositoryProvider.overrideWithValue(repository),
            foodRuntimeSearchAuthorityProvider.overrideWith((ref) => authority),
            favoriteFoodsProvider.overrideWith((ref) => Stream.value(const [])),
            recentFoodsProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: MaterialApp(
            locale: Locale(language),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const Scaffold(body: Center(child: NutritionFoodPicker())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(resolver.prepareCalls, 1);
      expect(find.byType(TextField), findsOneWidget);
      await tester.runAsync(
        () => resolver.preparation!.timeout(const Duration(seconds: 15)),
      );
      preparationWatch.stop();
      expect(registry.existsSync(), isTrue);
      await tester.showKeyboard(find.byType(TextField));
      expect(tester.testTextInput.hasAnyClients, isTrue);
      final foodTiles = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('nutrition-picker-food-usda:');
      });
      final samples = <Map<String, Object?>>[];
      for (final phase in const ['after_route_preparation', 'warm_repeat']) {
        expect(foodTiles, findsNothing);
        final stopwatch = Stopwatch()..start();
        tester.testTextInput.enterText(query);
        await tester.pump();
        while (foodTiles.evaluate().isEmpty &&
            stopwatch.elapsed < const Duration(seconds: 5)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump();
        }
        final elapsed = stopwatch.elapsedMicroseconds;
        expect(foodTiles, findsWidgets, reason: query);
        final visibleKeys = foodTiles.evaluate().map(
          (element) => (element.widget.key! as ValueKey<String>).value,
        );
        samples.add({
          'phase': phase,
          'query': query,
          'elapsed_us': elapsed,
          'built_tiles': visibleKeys.length,
          'first_tile': visibleKeys.first,
        });
        tester.testTextInput.enterText('');
        await tester.pump();
      }
      expect(network.calls, 0);
      expect(await repository.getFoods(), isEmpty);
      debugPrint(
        jsonEncode({
          'benchmark': 'real_picker_widget_first_character',
          'samples': samples,
          'route_preparation_us': preparationWatch.elapsedMicroseconds,
          'remote_calls': network.calls,
          'device_timing_claim': false,
        }),
      );
    });
  }
}
