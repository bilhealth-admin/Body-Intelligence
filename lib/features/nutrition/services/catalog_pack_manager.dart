import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../../app/services/health_storage_directory_native.dart';

import '../domain/catalog_pack.dart';
import 'catalog_file_safety.dart';
import 'catalog_pack_digest_coalescer.dart';
import 'food_search_request_scope.dart';

typedef CatalogSupportRootResolver = Future<Directory> Function();

class CatalogPackManager {
  CatalogPackManager({
    CatalogSupportRootResolver? rootResolver,
    String? manifestUrlOverride,
    this.allowLoopbackHttpForTesting = false,
    this.transferTimeout = const Duration(minutes: 2),
  }) : _rootResolver = rootResolver ?? getProtectedApplicationSupportDirectory,
       _manifestUrl = manifestUrlOverride ?? manifestUrl;

  final CatalogSupportRootResolver _rootResolver;
  final String _manifestUrl;
  @visibleForTesting
  final bool allowLoopbackHttpForTesting;
  final Duration transferTimeout;
  static final _rootMutations = <String, Future<void>>{};
  static final _lookupDigests = CatalogPackDigestCoalescer();
  static const maximumManifestBytes = 1024 * 1024;
  static const productionManifestUrl =
      'https://tgmanzhqulksykhslrzb.supabase.co/storage/v1/object/public/'
      'catalogs/manifest.json';
  static const manifestUrl = String.fromEnvironment(
    'BIL_CATALOG_MANIFEST_URL',
    defaultValue: productionManifestUrl,
  );

  bool get downloadsConfigured => _manifestUrl.trim().isNotEmpty;

  Future<List<CatalogPack>> fetchAvailable() async {
    if (!downloadsConfigured) return const [];
    final json = await _getJson(Uri.parse(_manifestUrl));
    final rawPacks = json['packs'];
    if (rawPacks is! List || rawPacks.length > 200) {
      throw const FormatException('Invalid packs list');
    }
    return rawPacks
        .map((value) {
          if (value is! Map<String, dynamic>) {
            throw const FormatException('Invalid pack entry');
          }
          return CatalogPack.fromJson(value);
        })
        .toList(growable: false);
  }

  Future<List<InstalledCatalogPack>> installed() async {
    final root = await _rootResolver();
    if (!await root.exists()) return const [];
    final File registry;
    try {
      registry = await safeCatalogFile(root, ['catalog_packs.json']);
    } on StateError {
      return const [];
    }
    if (!await registry.exists() ||
        await registry.length() > maximumManifestBytes) {
      return const [];
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(await registry.readAsString());
    } on FormatException {
      return const [];
    }
    if (decoded is! Map<String, dynamic> || decoded['packs'] is! List) {
      return const [];
    }
    final entries = decoded['packs'] as List;
    if (entries.length > 200) return const [];
    final packs = <InstalledCatalogPack>[];
    for (final entry in entries) {
      _checkLookupCurrent();
      // Invalid optional-pack metadata cannot escape the app root or disable core.
      if (entry is! Map<String, dynamic>) continue;
      try {
        final file = await _packFile(
          root,
          entry['id'] as String,
          entry['version'] as String,
        );
        if (p.normalize(p.absolute(entry['path'] as String)) != file.path) {
          continue;
        }
        final size = entry['size_bytes'] as int;
        if (size <= 0 || size > CatalogPack.maximumInstalledBytes) {
          continue;
        }
        final expectedHash = entry['database_sha256'];
        if (entry.containsKey('database_sha256')) {
          // A damaged receipt must never fall back to the legacy size check.
          if (expectedHash is! String ||
              !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expectedHash)) {
            continue;
          }
          await _verify(file, size, expectedHash, lookup: true);
        } else {
          // Keep historical installs readable without inventing an integrity
          // attestation for bytes whose original digest was not persisted.
          await _fileIdentity(file, size);
        }
        packs.add(
          InstalledCatalogPack(
            id: entry['id'] as String,
            version: entry['version'] as String,
            path: file.path,
            sizeBytes: size,
            installedAt: DateTime.parse(entry['installed_at'] as String),
            databaseSha256: (expectedHash as String?)?.toLowerCase(),
          ),
        );
      } on CatalogPackVerificationCancelled {
        rethrow;
      } on Object {
        // Preserve untrusted entries on disk; never read or delete their paths.
      }
    }
    return packs;
  }

  Future<T> _mutate<T>(Future<T> Function(Directory root) action) async {
    final requestedRoot = await _rootResolver();
    await requestedRoot.create(recursive: true);
    final root = Directory(await requestedRoot.resolveSymbolicLinks());
    final key = p.normalize(p.absolute(root.path));
    final previous = _rootMutations[key] ?? Future<void>.value();
    final result = previous.then((_) => action(root));
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _rootMutations[key] = tail;
    unawaited(
      tail.whenComplete(() {
        if (identical(_rootMutations[key], tail)) _rootMutations.remove(key);
      }),
    );
    return result;
  }

  Future<InstalledCatalogPack> install(CatalogPack pack) =>
      _mutate((root) => _install(pack, root));

  Future<InstalledCatalogPack> _install(
    CatalogPack pack,
    Directory root,
  ) async {
    pack.validate(allowLoopbackHttp: allowLoopbackHttpForTesting);
    final databaseSize = pack.compression == 'gzip'
        ? pack.installedSizeBytes!
        : pack.sizeBytes;
    final databaseHash =
        (pack.compression == 'gzip' ? pack.databaseSha256! : pack.sha256)
            .toLowerCase();
    final destination = await _packFile(
      root,
      pack.id,
      pack.version,
      createParents: true,
    );
    final temporary = await _packFile(
      root,
      pack.id,
      pack.version,
      suffix: '.download',
    );
    final expanded = await _packFile(
      root,
      pack.id,
      pack.version,
      suffix: '.installing',
    );
    try {
      await _download(pack.downloadUri, temporary, pack.sizeBytes);
      await _verify(temporary, pack.sizeBytes, pack.sha256);
      File ready = temporary;
      if (pack.compression == 'gzip') {
        await _writeBounded(
          gzip.decoder.bind(temporary.openRead()),
          expanded,
          pack.installedSizeBytes!,
        );
        await _verify(expanded, pack.installedSizeBytes!, pack.databaseSha256!);
        ready = expanded;
      }
      await replaceCatalogFile(ready, destination);
      // The persisted expectation comes from the verified manifest, never
      // from observing potentially changed destination bytes after an await.
      await _verify(destination, databaseSize, databaseHash);
      final installedPack = InstalledCatalogPack(
        id: pack.id,
        version: pack.version,
        path: destination.path,
        sizeBytes: databaseSize,
        installedAt: DateTime.now().toUtc(),
        databaseSha256: databaseHash,
      );
      await _writeRegistry(root, [
        installedPack,
      ], replaces: (entry) => entry['id'] == pack.id);
      // Publish awaits cannot turn a replaced file into a successful install.
      // Enumeration independently checks the same expectation on every reopen.
      await _verify(destination, databaseSize, databaseHash);
      return installedPack;
    } finally {
      for (final file in [temporary, expanded]) {
        if (await file.exists()) await file.delete();
      }
    }
  }

  Future<File> _packFile(
    Directory root,
    String id,
    String version, {
    String suffix = '',
    bool createParents = false,
  }) => safeCatalogFile(root, [
    'catalog_packs',
    id,
    version,
    'catalog.sqlite$suffix',
  ], createParents: createParents);

  void _checkLookupCurrent() {
    if (FoodSearchRequestScope.current?.isRetired ?? false) {
      throw const CatalogPackVerificationCancelled();
    }
  }

  Future<void> _verify(
    File file,
    int size,
    String expectedHash, {
    bool lookup = false,
  }) async {
    final scope = lookup ? FoodSearchRequestScope.current : null;
    if (lookup) _checkLookupCurrent();
    final before = await _fileIdentity(file, size);
    final digest = lookup
        ? await _lookupDigests.read(
            file,
            canonicalPath: before.path,
            identity: before,
            size: size,
            expectedSha256: expectedHash,
            retired: scope?.retired,
            isRetired: scope == null ? null : () => scope.isRetired,
          )
        : await sha256.bind(file.openRead()).first;
    if (lookup) _checkLookupCurrent();
    final after = await _fileIdentity(file, size);
    if (lookup) _checkLookupCurrent();
    if (before != after || digest.toString() != expectedHash.toLowerCase()) {
      throw StateError('Catalog integrity verification failed');
    }
  }

  Future<
    ({String path, int size, DateTime modified, DateTime changed, int mode})
  >
  _fileIdentity(File file, int size) async {
    final expectedPath = p.normalize(p.absolute(file.path));
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw StateError('Catalog is not a regular file');
    }
    final canonical = p.normalize(await file.resolveSymbolicLinks());
    final stat = await file.stat();
    if (!p.equals(expectedPath, canonical) ||
        stat.type != FileSystemEntityType.file ||
        stat.size != size) {
      throw StateError('Catalog path or size verification failed');
    }
    // This stamp only detects changes during this one digest read. It is not
    // cached across opens and is never persisted as proof of file contents.
    return (
      path: canonical,
      size: stat.size,
      modified: stat.modified,
      changed: stat.changed,
      mode: stat.mode,
    );
  }

  Future<void> remove(InstalledCatalogPack pack) => _mutate((root) async {
    final file = await _packFile(root, pack.id, pack.version);
    if (p.normalize(p.absolute(pack.path)) != file.path) {
      throw StateError('Unsafe installed catalog path');
    }
    final removed = await _writeRegistry(
      root,
      const [],
      replaces: (entry) {
        final path = entry['path'];
        final installedAt = entry['installed_at'];
        final digest = entry['database_sha256'];
        return entry['id'] == pack.id &&
            entry['version'] == pack.version &&
            path is String &&
            p.normalize(p.absolute(path)) == file.path &&
            entry['size_bytes'] == pack.sizeBytes &&
            installedAt is String &&
            DateTime.tryParse(
                  installedAt,
                )?.isAtSameMomentAs(pack.installedAt) ==
                true &&
            (digest is String ? digest.toLowerCase() : digest) ==
                pack.databaseSha256;
      },
    );
    if (removed && await file.exists()) await file.delete();
  });

  Future<HttpClientResponse> _response(HttpClient client, Uri uri) async {
    if (!CatalogPack.isSecureUri(
      uri,
      allowLoopbackHttp: allowLoopbackHttpForTesting,
    )) {
      throw const FormatException('Catalog transport requires HTTPS');
    }
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 20));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, 'BIL/1.0 catalog-packs');
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Catalog request failed: ${response.statusCode}');
    }
    return response;
  }

  Future<void> _download(Uri uri, File file, int size) async {
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final response = await _response(client, uri);
      if (response.contentLength > size) {
        throw StateError('Catalog response exceeds declared size');
      }
      final transfer = _writeBounded(response, file, size);
      try {
        await transfer.timeout(
          transferTimeout,
          onTimeout: () {
            client.close(force: true);
            throw TimeoutException('Catalog download timed out');
          },
        );
      } catch (_) {
        client.close(force: true);
        // A timeout must finish cancellation before callers remove the file.
        await transfer.catchError((Object _) {});
        rethrow;
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _writeBounded(
    Stream<List<int>> stream,
    File file,
    int limit,
  ) async {
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final bytes in stream.timeout(transferTimeout)) {
        received += bytes.length;
        if (received > limit) {
          throw StateError('Catalog stream exceeds declared size');
        }
        sink.add(bytes);
        await sink.flush();
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final response = await _response(client, uri);
      if (response.contentLength > maximumManifestBytes) {
        throw const FormatException('Catalog manifest too large');
      }
      final encoding =
          response.headers
              .value(HttpHeaders.contentEncodingHeader)
              ?.trim()
              .toLowerCase() ??
          '';
      if (!const {'', 'identity', 'gzip'}.contains(encoding)) {
        throw const FormatException('Unsupported catalog manifest encoding');
      }
      final builder = BytesBuilder(copy: false);
      final output = _BoundedCatalogManifestSink(
        builder,
        maximumManifestBytes,
        trackCrc: encoding == 'gzip',
      );
      // A synchronous sink rejects oversized decoded chunks before a stream
      // transformer can enqueue the rest of a large compressed input event.
      final Sink<List<int>> input = encoding == 'gzip'
          ? gzip.decoder.startChunkedConversion(output)
          : output;
      var wireBytes = 0;
      var gzipFooter = <int>[];
      var inputClosed = false;
      try {
        await (() async {
          await for (final bytes in response.timeout(transferTimeout)) {
            wireBytes += bytes.length;
            if (wireBytes > maximumManifestBytes) {
              throw const FormatException('Catalog manifest too large');
            }
            if (encoding == 'gzip') {
              final tail = bytes.length >= 8
                  ? bytes.sublist(bytes.length - 8)
                  : <int>[...gzipFooter, ...bytes];
              gzipFooter = tail.length <= 8
                  ? tail
                  : tail.sublist(tail.length - 8);
            }
            input.add(bytes);
          }
          inputClosed = true;
          input.close();
          if (encoding == 'gzip') {
            // The native Dart decoder can accept a missing gzip trailer even
            // after close(). Require a complete, coherent manifest member.
            if (gzipFooter.length != 8) {
              throw const FormatException('Incomplete catalog manifest gzip');
            }
            final footer = ByteData.sublistView(Uint8List.fromList(gzipFooter));
            if (footer.getUint32(0, Endian.little) != output.crc32 ||
                footer.getUint32(4, Endian.little) != builder.length) {
              throw const FormatException(
                'Invalid catalog manifest gzip trailer',
              );
            }
          }
        })().timeout(
          transferTimeout,
          onTimeout: () {
            client.close(force: true);
            throw TimeoutException('Catalog manifest timed out');
          },
        );
      } finally {
        if (!inputClosed) {
          inputClosed = true;
          try {
            input.close();
          } on Object {
            // Cleanup of an interrupted/corrupt stream must not replace its
            // original failure. The partial bytes are never parsed or saved.
          }
        }
        output.close();
      }
      final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid catalog manifest');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _writeRegistry(
    Directory root,
    List<InstalledCatalogPack> packs, {
    required bool Function(Map<String, dynamic>) replaces,
  }) async {
    final registry = await safeCatalogFile(root, [
      'catalog_packs.json',
    ], createParents: true);
    final temporary = await safeCatalogFile(root, [
      'catalog_packs.json.writing',
    ]);
    // An unrelated install/removal must not erase a legacy or rejected entry.
    // Preserve its raw metadata without treating it as an installed catalog.
    final retained = <Object?>[];
    var replaced = false;
    if (await registry.exists()) {
      if (await registry.length() > maximumManifestBytes) {
        throw StateError('Catalog registry requires recovery');
      }
      final decoded = jsonDecode(await registry.readAsString());
      if (decoded is! Map<String, dynamic> ||
          decoded['packs'] is! List ||
          (decoded['packs'] as List).length > 200) {
        throw const FormatException('Invalid catalog registry');
      }
      for (final entry in decoded['packs'] as List) {
        if (entry is Map<String, dynamic> && replaces(entry)) {
          replaced = true;
        } else {
          retained.add(entry);
        }
      }
    }
    if (!replaced && packs.isEmpty) return false;
    if (retained.length + packs.length > 200) {
      throw StateError('Too many installed catalog entries');
    }
    final encoded = jsonEncode({
      'schema_version': 1,
      'packs': [
        ...retained,
        for (final pack in packs)
          {
            'id': pack.id,
            'version': pack.version,
            'path': pack.path,
            'size_bytes': pack.sizeBytes,
            'installed_at': pack.installedAt.toIso8601String(),
            if (pack.databaseSha256 != null)
              'database_sha256': pack.databaseSha256,
          },
      ],
    });
    if (utf8.encode(encoded).length > maximumManifestBytes) {
      throw StateError('Catalog registry is too large');
    }
    await temporary.writeAsString(encoded, flush: true);
    await replaceCatalogFile(temporary, registry);
    return replaced;
  }
}

// Used only by the HTTP JSON manifest path. Binary downloads retain their
// existing compressed-byte verification and separate expansion contracts.
final class _BoundedCatalogManifestSink implements Sink<List<int>> {
  _BoundedCatalogManifestSink(
    this._builder,
    this._maximumBytes, {
    required this.trackCrc,
  });

  final BytesBuilder _builder;
  final int _maximumBytes;
  final bool trackCrc;
  int _crc32 = 0;
  int get crc32 => _crc32;
  bool _closed = false;

  @override
  void add(List<int> bytes) {
    if (_closed) throw StateError('Catalog manifest stream is closed');
    if (_builder.length + bytes.length > _maximumBytes) {
      throw const FormatException('Catalog manifest too large');
    }
    if (trackCrc) _crc32 = getCrc32(bytes, _crc32);
    _builder.add(bytes);
  }

  @override
  void close() => _closed = true;
}
