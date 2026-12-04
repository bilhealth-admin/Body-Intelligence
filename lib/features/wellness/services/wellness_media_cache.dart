import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../../../app/services/health_storage_directory_native.dart';

import '../domain/wellness_content_pack.dart';
import 'wellness_access_token.dart';
import 'wellness_video_stream.dart';

enum WellnessMediaCacheStatus { ready, unavailableOffline }

class WellnessMediaCacheResult {
  const WellnessMediaCacheResult._({
    required this.status,
    this.file,
    this.fromCache = false,
  });

  const WellnessMediaCacheResult.ready(File file, {required bool fromCache})
    : this._(
        status: WellnessMediaCacheStatus.ready,
        file: file,
        fromCache: fromCache,
      );

  const WellnessMediaCacheResult.unavailableOffline()
    : this._(status: WellnessMediaCacheStatus.unavailableOffline);

  final WellnessMediaCacheStatus status;
  final File? file;
  final bool fromCache;

  bool get isReady => status == WellnessMediaCacheStatus.ready;
}

/// Digest-verifying media resolution surface.
///
/// Consumers depend on this narrow contract so their selection/fallback logic
/// can be tested independently from filesystem and HTTP implementations.
abstract interface class WellnessMediaResolver {
  Future<WellnessMediaCacheResult> resolve(
    WellnessMediaAsset asset, {
    required bool online,
  });
}

/// Verifies licensed wellness media before exposing a local playback file.
///
/// Cache names are content-addressed SHA-256 digests plus a MIME-derived safe
/// extension required by native media players. Downloads remain in a sibling
/// temporary file until HTTPS transfer, exact length, and digest have passed;
/// corrupt cache entries fail closed and are removed.
class WellnessMediaCache implements WellnessMediaResolver {
  WellnessMediaCache({
    HttpClient? client,
    Directory? directory,
    WellnessAccessTokenLoader? accessTokenLoader,
    this.idleTimeout = const Duration(seconds: 30),
  }) : _client = client ?? HttpClient(),
       _ownsClient = client == null,
       _injectedDirectory = directory,
       _accessTokenLoader =
           accessTokenLoader ?? loadCurrentWellnessAccessToken {
    if (idleTimeout <= Duration.zero) {
      throw ArgumentError.value(idleTimeout, 'idleTimeout', 'Must be positive');
    }
    if (_ownsClient) _client.connectionTimeout = idleTimeout;
  }

  /// Bounds silence, not total video duration: a progressing slow download is
  /// allowed to finish, while a stalled connection cannot strand Play/Retry.
  final Duration idleTimeout;
  final HttpClient _client;
  final bool _ownsClient;
  final Directory? _injectedDirectory;
  final WellnessAccessTokenLoader _accessTokenLoader;
  final Map<String, Future<WellnessMediaCacheResult>> _inFlight = {};

  /// An online playback ticket is not an offline, digest-verified cache file.
  /// The stream resolver restricts delivery to BIL's canonical HTTPS runtime
  /// and pins the object's strong ETag for the native player's range requests.
  Future<WellnessVideoStream?> resolveStream(
    WellnessMediaAsset asset, {
    required bool online,
  }) {
    _validateAsset(asset);
    if (!online) return Future.value(null);
    return WellnessVideoStreamResolver(
      client: _client,
      accessTokenLoader: _accessTokenLoader,
      idleTimeout: idleTimeout,
    ).resolve(asset);
  }

  @override
  Future<WellnessMediaCacheResult> resolve(
    WellnessMediaAsset asset, {
    required bool online,
  }) {
    _validateAsset(asset);
    if (!online || wellnessLocalMediaOnly) return _peekVerified(asset);
    final identity = _operationIdentity(asset);
    return _inFlight.putIfAbsent(identity, () {
      final operation = _resolve(asset, online: online);
      return operation.whenComplete(() {
        _inFlight.remove(identity);
      });
    });
  }

  Future<WellnessMediaCacheResult> _peekVerified(
    WellnessMediaAsset asset,
  ) async {
    final target = _fileFor(await _directory(), asset);
    // Do not remove a partial online transfer or its target during a peek.
    if (await _isVerified(target, asset)) {
      return WellnessMediaCacheResult.ready(target, fromCache: true);
    }
    return const WellnessMediaCacheResult.unavailableOffline();
  }

  Future<WellnessMediaCacheResult> _resolve(
    WellnessMediaAsset asset, {
    required bool online,
  }) async {
    final directory = await _directory();
    final target = _fileFor(directory, asset);
    final temporary = _temporaryFor(directory, asset);
    if (await _isVerified(target, asset)) {
      return WellnessMediaCacheResult.ready(target, fromCache: true);
    }
    await _safeDelete(target, directory);
    await _safeDelete(temporary, directory);
    if (!online) return const WellnessMediaCacheResult.unavailableOffline();

    HttpClientRequest? activeRequest;
    var abandoned = false;
    try {
      final request = await _client
          .getUrl(asset.url)
          .then((request) {
            // Future.timeout cannot cancel getUrl. Abort a late connection too,
            // so an expired attempt cannot survive behind a user-triggered retry.
            if (abandoned) _abort(request);
            return request;
          })
          .timeout(idleTimeout);
      activeRequest = request;
      request.followRedirects = false;
      applyWellnessBearer(request, _accessTokenLoader, asset.url);
      final response = await request.close().timeout(idleTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Wellness media returned ${response.statusCode}.',
          uri: asset.url,
        );
      }
      for (final redirect in response.redirects) {
        if (redirect.location.scheme != 'https') {
          throw const FormatException(
            'Wellness media redirect must preserve HTTPS.',
          );
        }
      }
      await _writeExact(
        response.timeout(idleTimeout),
        temporary,
        asset.sizeBytes,
      );
      if (!await _isVerified(temporary, asset)) {
        throw const FormatException(
          'Wellness media integrity verification failed.',
        );
      }
      await temporary.rename(target.path);
      if (!await _isVerified(target, asset)) {
        throw const FormatException(
          'Wellness media cache verification failed after install.',
        );
      }
      return WellnessMediaCacheResult.ready(target, fromCache: false);
    } catch (_) {
      abandoned = true;
      if (activeRequest != null) _abort(activeRequest);
      await _safeDelete(temporary, directory);
      await _safeDelete(target, directory);
      rethrow;
    }
  }

  static void _abort(HttpClientRequest request) {
    try {
      request.abort();
    } catch (_) {
      // Best-effort transport cleanup must not mask the original failure.
    }
  }

  Future<void> remove(WellnessMediaAsset asset) async {
    _validateAsset(asset);
    final active = _inFlight[_operationIdentity(asset)];
    if (active != null) {
      try {
        await active;
      } catch (_) {
        // The failed operation cleans its own temporary and target files.
      }
    }
    final directory = await _directory();
    await _safeDelete(_fileFor(directory, asset), directory);
    await _safeDelete(_temporaryFor(directory, asset), directory);
  }

  void dispose() {
    if (_ownsClient) _client.close(force: false);
  }

  Future<Directory> _directory() async {
    final directory =
        _injectedDirectory ??
        Directory(
          p.join(
            (await getProtectedApplicationSupportDirectory()).path,
            'wellness_media_cache',
          ),
        );
    await directory.create(recursive: true);
    return directory;
  }

  static void _validateAsset(WellnessMediaAsset asset) {
    if (asset.url.scheme != 'https' || asset.url.host.isEmpty) {
      throw const FormatException('Wellness media URL must use HTTPS.');
    }
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(asset.sha256) ||
        asset.sizeBytes <= 0) {
      throw const FormatException('Invalid wellness media cache identity.');
    }
    _extensionFor(asset.mimeType);
  }

  static File _fileFor(Directory directory, WellnessMediaAsset asset) {
    final file = File(
      p.join(
        directory.absolute.path,
        '${asset.sha256}${_extensionFor(asset.mimeType)}',
      ),
    );
    _assertWithin(directory, file.path);
    return file;
  }

  static File _temporaryFor(Directory directory, WellnessMediaAsset asset) {
    final file = File(
      p.join(
        directory.absolute.path,
        '${asset.sha256}${_extensionFor(asset.mimeType)}.download',
      ),
    );
    _assertWithin(directory, file.path);
    return file;
  }

  static String _extensionFor(String mimeType) => switch (mimeType
      .toLowerCase()) {
    'video/mp4' => '.mp4',
    'video/webm' => '.webm',
    'image/jpeg' => '.jpg',
    'image/png' => '.png',
    'image/webp' => '.webp',
    _ => throw const FormatException('Unsupported wellness media MIME type.'),
  };

  static String _operationIdentity(WellnessMediaAsset asset) =>
      '${asset.sha256}:${_extensionFor(asset.mimeType)}';

  static void _assertWithin(Directory directory, String path) {
    final root = p.normalize(directory.absolute.path);
    final candidate = p.normalize(File(path).absolute.path);
    if (!p.isWithin(root, candidate)) {
      throw StateError('Unsafe wellness media cache path.');
    }
  }

  static Future<void> _safeDelete(File file, Directory directory) async {
    _assertWithin(directory, file.path);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.file ||
        type == FileSystemEntityType.link) {
      await file.delete();
    }
  }

  static Future<bool> _isVerified(File file, WellnessMediaAsset asset) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.file) return false;
    if (await file.length() != asset.sizeBytes) return false;
    return (await sha256.bind(file.openRead()).first).toString() ==
        asset.sha256;
  }

  static Future<void> _writeExact(
    Stream<List<int>> source,
    File target,
    int expectedBytes,
  ) async {
    final sink = target.openWrite(mode: FileMode.writeOnly);
    var received = 0;
    try {
      await for (final chunk in source) {
        received += chunk.length;
        if (received > expectedBytes) {
          throw const FormatException('Wellness media exceeds declared size.');
        }
        sink.add(chunk);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received != expectedBytes) {
      throw const FormatException(
        'Wellness media size does not match catalog.',
      );
    }
  }
}
