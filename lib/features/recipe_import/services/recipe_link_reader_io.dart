import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'recipe_link_reader_contract.dart';

RecipeLinkReader createRecipeLinkReader() => const NativeRecipeLinkReader();

typedef RecipeLinkDnsLookup =
    Future<List<InternetAddress>> Function(String host);
typedef RecipeLinkOpenPeer =
    Future<RecipeLinkPeerResponse> Function(
      Uri url,
      InternetAddress address,
      Duration timeout,
    );

final class RecipeLinkPeerResponse {
  const RecipeLinkPeerResponse({
    required this.status,
    required this.peer,
    required this.port,
    required this.headers,
    required this.body,
    required this.close,
    this.contentLength = -1,
  });

  final int status;
  final InternetAddress peer;
  final int port;
  final Map<String, List<String>> headers;
  final Stream<List<int>> body;
  final void Function() close;
  final int contentLength;

  String? singleHeader(String name) {
    final values = headers[name];
    return values?.length == 1 ? values!.single : null;
  }
}

/// Reads public HTML on an isolated native connection for each redirect hop.
final class NativeRecipeLinkReader implements RecipeLinkReader {
  const NativeRecipeLinkReader({
    this.lookup = InternetAddress.lookup,
    this.openPeer = _openPeer,
    this.timeout = const Duration(seconds: 12),
  }) : _allowLegacyHttp = false;

  /// Use on the recipe relay. The app connects to the relay over HTTPS;
  /// only the relay may make a credential-free request to an HTTP origin.
  const NativeRecipeLinkReader.forRelay({
    this.lookup = InternetAddress.lookup,
    this.openPeer = _openPeer,
    this.timeout = const Duration(seconds: 12),
  }) : _allowLegacyHttp = true;

  static const maxResponseBytes = 2 * 1024 * 1024;
  static const _redirectLimit = 4;
  static const _addressAttemptLimit = 4;
  static const _redirectStatuses = {301, 302, 303, 307, 308};
  static final _hostLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
  static final _suffix = RegExp(r'^[a-z]');

  final RecipeLinkDnsLookup lookup;
  final RecipeLinkOpenPeer openPeer;
  final Duration timeout;
  final bool _allowLegacyHttp;

  @override
  Future<RecipeLinkPage> fetch(Uri url) async {
    final elapsed = Stopwatch()..start();
    Duration remaining() {
      final left = timeout - elapsed.elapsed;
      if (left <= Duration.zero) {
        throw const RecipeLinkReadException('timeout');
      }
      return left;
    }

    var next = _checkedUrl(url);
    final visited = <Uri>{};
    try {
      for (var count = 0; count <= _redirectLimit; count++) {
        if (!visited.add(next)) {
          throw const RecipeLinkReadException('unsafe_redirect');
        }
        final addresses = await lookup(next.host).timeout(remaining());
        final publicAddresses = addresses.toSet();
        if (publicAddresses.isEmpty ||
            publicAddresses.any((address) => !_isPublicAddress(address))) {
          throw const RecipeLinkReadException('blocked_destination');
        }
        final response = await _connectToPublicPeer(
          next,
          publicAddresses,
          remaining,
        );
        try {
          if (_redirectStatuses.contains(response.status)) {
            final location = response.singleHeader(HttpHeaders.locationHeader);
            if (count == _redirectLimit ||
                location == null ||
                location.trim().isEmpty ||
                location.length > 4096) {
              throw const RecipeLinkReadException('unsafe_redirect');
            }
            final target = Uri.tryParse(location);
            if (target == null) {
              throw const RecipeLinkReadException('unsafe_redirect');
            }
            next = _checkedUrl(next.resolveUri(target), previous: next);
            continue;
          }
          if (response.status != HttpStatus.ok) {
            throw const RecipeLinkReadException('unavailable');
          }
          return RecipeLinkPage(
            url: next,
            html: await _readHtml(response, remaining),
          );
        } finally {
          response.close();
        }
      }
    } on TimeoutException {
      throw const RecipeLinkReadException('timeout');
    } on RecipeLinkReadException {
      rethrow;
    } on FormatException {
      throw const RecipeLinkReadException('unsupported_content');
    } on IOException {
      throw const RecipeLinkReadException('unavailable');
    }
    throw const RecipeLinkReadException('unsafe_redirect');
  }

  Future<RecipeLinkPeerResponse> _connectToPublicPeer(
    Uri url,
    Set<InternetAddress> addresses,
    Duration Function() remaining,
  ) async {
    for (final address in addresses.take(_addressAttemptLimit)) {
      final budget = remaining();
      try {
        var expired = false;
        final response = await openPeer(url, address, budget)
            .then((response) {
              if (expired) response.close();
              return response;
            })
            .timeout(
              budget,
              onTimeout: () {
                expired = true;
                throw TimeoutException('Recipe link connection timed out.');
              },
            );
        if (!_matchesPeer(response.peer, address) ||
            response.port != url.port) {
          response.close();
          throw const RecipeLinkReadException('blocked_destination');
        }
        return response;
      } on SocketException {
        // The next attempt uses another vetted address in the same DNS result.
        // Certificate failures are not retried as network reachability errors.
      }
    }
    throw const RecipeLinkReadException('unavailable');
  }

  Uri _checkedUrl(Uri url, {Uri? previous}) {
    final host = url.host.toLowerCase();
    final labels = host.split('.');
    final first = previous == null;
    final validScheme =
        url.scheme == 'https' ||
        (url.scheme == 'http' &&
            (first || (_allowLegacyHttp && previous.scheme == 'http')));
    if (!validScheme ||
        !url.hasAuthority ||
        url.authority.contains('@') ||
        url.toString().length > 4096 ||
        host.length > 253 ||
        InternetAddress.tryParse(host) != null ||
        labels.length < 2 ||
        !_suffix.hasMatch(labels.last) ||
        !labels.every(_hostLabel.hasMatch) ||
        (url.scheme == 'https' && url.port != 443) ||
        (url.scheme == 'http' && url.port != 80)) {
      throw RecipeLinkReadException(first ? 'invalid_url' : 'unsafe_redirect');
    }
    if (url.scheme == 'http' && !_allowLegacyHttp) {
      return url
          .replace(scheme: 'https', host: host, port: 443)
          .removeFragment();
    }
    return url.replace(host: host).removeFragment();
  }

  static Future<String> _readHtml(
    RecipeLinkPeerResponse response,
    Duration Function() remaining,
  ) async {
    final rawType = response.singleHeader(HttpHeaders.contentTypeHeader);
    final rawEncodings = response.headers[HttpHeaders.contentEncodingHeader];
    if (rawType == null ||
        (rawEncodings != null &&
            (rawEncodings.length != 1 ||
                rawEncodings.single.trim().toLowerCase() != 'identity'))) {
      throw const RecipeLinkReadException('unsupported_content');
    }
    final type = ContentType.parse(rawType);
    if (type.mimeType != 'text/html' &&
        type.mimeType != 'application/xhtml+xml') {
      throw const RecipeLinkReadException('unsupported_content');
    }
    final charset = type.charset?.toLowerCase();
    final encoding = charset == null ? utf8 : Encoding.getByName(charset);
    if (encoding == null) {
      throw const RecipeLinkReadException('unsupported_content');
    }
    if (response.contentLength > maxResponseBytes) {
      throw const RecipeLinkReadException('response_too_large');
    }
    final bytes = BytesBuilder(copy: false);
    final chunks = StreamIterator(response.body);
    try {
      while (await chunks.moveNext().timeout(remaining())) {
        final chunk = chunks.current;
        if (chunk.length > maxResponseBytes - bytes.length) {
          throw const RecipeLinkReadException('response_too_large');
        }
        bytes.add(chunk);
      }
      return encoding.decode(bytes.takeBytes());
    } finally {
      await chunks.cancel();
    }
  }
}

bool _matchesPeer(InternetAddress peer, InternetAddress expected) =>
    peer.type == expected.type && peer.address == expected.address;

bool _isPublicAddress(InternetAddress address) {
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    final a = bytes[0];
    final b = bytes[1];
    final c = bytes[2];
    // Exclude IANA special-purpose networks as well as multicast and reserved.
    return a > 0 &&
        a < 224 &&
        a != 10 &&
        a != 127 &&
        !(a == 100 && b >= 64 && b <= 127) &&
        !(a == 169 && b == 254) &&
        !(a == 172 && b >= 16 && b <= 31) &&
        !(a == 192 &&
            ((b == 0 && (c == 0 || c == 2)) ||
                (b == 31 && c == 196) ||
                (b == 52 && c == 193) ||
                (b == 88 && c == 99) ||
                b == 168 ||
                (b == 175 && c == 48))) &&
        !(a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) &&
        !(a == 203 && b == 0 && c == 113);
  }
  if (address.type != InternetAddressType.IPv6 ||
      address.address.contains('%')) {
    return false;
  }
  final a = bytes[0];
  final b = bytes[1];
  final c = bytes[2];
  final d = bytes[3];
  // Use native global unicast only. This deliberately excludes mapped,
  // translation, link-local, scoped, multicast and non-unicast forms.
  return (a & 0xe0) == 0x20 &&
      !(a == 0x20 && b == 0x01 && (c < 2 || (c == 0x0d && d == 0xb8))) &&
      !(a == 0x20 && b == 0x02) &&
      !(a == 0x26 &&
          b == 0x20 &&
          c == 0 &&
          d == 0x4f &&
          bytes[4] == 0x80 &&
          bytes[5] == 0) &&
      !(a == 0x3f && b == 0xff && c < 0x10);
}

Future<RecipeLinkPeerResponse> _openPeer(
  Uri url,
  InternetAddress address,
  Duration timeout,
) async {
  final client = HttpClient()
    ..autoUncompress = false
    ..connectionTimeout = timeout
    ..findProxy = (_) => 'DIRECT';
  var closed = false;
  InternetAddress? connectedPeer;
  int? connectedPort;

  void close() {
    if (closed) return;
    closed = true;
    client.close(force: true);
  }

  client.connectionFactory = (target, proxyHost, proxyPort) async {
    if (closed || target != url || proxyHost != null || proxyPort != null) {
      throw const RecipeLinkReadException('blocked_destination');
    }
    final task = await Socket.startConnect(address, url.port);
    if (closed) {
      task.cancel();
      throw const RecipeLinkReadException('timeout');
    }
    Socket? socket;
    var cancelled = false;
    final secured = task.socket.then((raw) async {
      socket = raw;
      try {
        if (closed || cancelled) {
          throw const RecipeLinkReadException('timeout');
        }
        final peer = raw.remoteAddress;
        final port = raw.remotePort;
        if (!_matchesPeer(peer, address) || port != url.port) {
          throw const RecipeLinkReadException('blocked_destination');
        }
        connectedPeer = peer;
        connectedPort = port;
        if (url.scheme == 'http') return raw;
        // A direct HttpClient connection factory must supply the TLS socket.
        // Keep the URL host for SNI and certificate checks on this exact peer.
        final tls = await SecureSocket.secure(raw, host: url.host);
        socket = tls;
        if (closed || cancelled) {
          throw const RecipeLinkReadException('timeout');
        }
        return tls;
      } on Object {
        socket?.destroy();
        rethrow;
      }
    });
    return ConnectionTask.fromSocket(secured, () {
      cancelled = true;
      task.cancel();
      socket?.destroy();
    });
  };

  Future<HttpClientResponse> send() async {
    final request = await client.getUrl(url);
    request.followRedirects = false;
    request.persistentConnection = false;
    request.headers
      ..set(HttpHeaders.acceptHeader, 'text/html, application/xhtml+xml')
      ..set(HttpHeaders.acceptEncodingHeader, 'identity');
    return request.close();
  }

  try {
    final response = await send().timeout(timeout);
    final peer = connectedPeer;
    final port = connectedPort;
    if (peer == null || port == null) {
      throw const RecipeLinkReadException('blocked_destination');
    }
    final headers = <String, List<String>>{};
    response.headers.forEach((name, values) {
      headers[name.toLowerCase()] = List.unmodifiable(values);
    });
    return RecipeLinkPeerResponse(
      status: response.statusCode,
      peer: peer,
      port: port,
      headers: headers,
      body: response,
      contentLength: response.contentLength,
      close: close,
    );
  } on Object {
    close();
    rethrow;
  }
}
