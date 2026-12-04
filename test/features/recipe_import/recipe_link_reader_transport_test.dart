import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/features/recipe_import/services/recipe_link_reader_contract.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_link_reader_io.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_link_reader_stub.dart'
    as stub;
import 'package:test/test.dart';

final _public4 = InternetAddress('8.8.8.8');
final _public6 = InternetAddress('2606:4700:4700::1111');
final _original = Uri.parse('https://recipes.example.test/dinner');

Matcher _failure(String code) =>
    throwsA(isA<RecipeLinkReadException>().having((e) => e.code, 'code', code));

RecipeLinkPeerResponse _response(
  InternetAddress peer, {
  int status = 200,
  int port = 443,
  Map<String, List<String>> headers = const {
    HttpHeaders.contentTypeHeader: ['text/html; charset=UTF-8'],
  },
  Stream<List<int>>? body,
  int contentLength = -1,
  void Function()? onClose,
}) => RecipeLinkPeerResponse(
  status: status,
  peer: peer,
  port: port,
  headers: headers,
  body: body ?? Stream.value('<html>recipe</html>'.codeUnits),
  close: onClose ?? () {},
  contentLength: contentLength,
);

void main() {
  test(
    'HTTP input upgrades before connection and redirects resolve independently',
    () async {
      final lookups = <String>[];
      final connected = <(Uri, InternetAddress)>[];
      var closed = 0;
      final redirect = Uri.parse('https://cookbook.example.test/soup');
      final reader = NativeRecipeLinkReader(
        lookup: (host) async {
          lookups.add(host);
          return [host == _original.host ? _public4 : _public6];
        },
        openPeer: (url, address, _) async {
          connected.add((url, address));
          if (url.host == _original.host) {
            return _response(
              address,
              status: 302,
              headers: {
                HttpHeaders.locationHeader: [redirect.toString()],
              },
              onClose: () => closed++,
            );
          }
          return _response(address, onClose: () => closed++);
        },
      );

      final result = await reader.fetch(
        Uri.parse('http://recipes.example.test/dinner#ignored'),
      );
      expect(result.url, redirect);
      expect(result.html, '<html>recipe</html>');
      expect(lookups, [_original.host, redirect.host]);
      expect(connected, [(_original, _public4), (redirect, _public6)]);
      expect(closed, 2);
    },
  );

  test(
    'a redirect to a new path on the same host rechecks its addresses',
    () async {
      var lookups = 0;
      var connections = 0;
      var closed = false;
      final reader = NativeRecipeLinkReader(
        lookup: (_) async => [
          if (++lookups == 1) _public4 else InternetAddress.loopbackIPv4,
        ],
        openPeer: (_, address, _) async {
          connections++;
          return _response(
            address,
            status: 307,
            headers: const {
              HttpHeaders.locationHeader: ['/redirect'],
            },
            onClose: () => closed = true,
          );
        },
      );

      await expectLater(
        reader.fetch(_original),
        _failure('blocked_destination'),
      );
      expect(lookups, 2);
      expect(connections, 1);
      expect(closed, isTrue);
    },
  );

  test(
    'a mixed or nonpublic DNS answer never reaches a peer connector',
    () async {
      final resolverAnswers = <List<InternetAddress>>[
        [],
        [InternetAddress.loopbackIPv4],
        [InternetAddress('10.1.2.3'), _public4],
        [InternetAddress('169.254.12.3')],
        [InternetAddress('192.0.2.1')],
        [InternetAddress('fc00::1')],
        [InternetAddress('2001:db8::1')],
        [InternetAddress('::ffff:8.8.8.8')],
        [InternetAddress('64:ff9b::808:808')],
      ];
      for (final addresses in resolverAnswers) {
        final reader = NativeRecipeLinkReader(
          lookup: (_) async => addresses,
          openPeer: (_, _, _) async => fail('Do not connect for these answers'),
        );
        await expectLater(
          reader.fetch(_original),
          _failure('blocked_destination'),
        );
      }
    },
  );

  test('invalid input does not resolve or dial', () async {
    final reader = NativeRecipeLinkReader(
      lookup: (_) async => fail('Do not resolve invalid input'),
      openPeer: (_, _, _) async => fail('Do not connect invalid input'),
    );
    for (final url in [
      'file:///recipe.html',
      'https://recipes.example.test:8443/',
      'https://user:password@recipes.example.test/',
      'https://localhost/',
      'https://127.0.0.1/',
    ]) {
      await expectLater(reader.fetch(Uri.parse(url)), _failure('invalid_url'));
    }
  });

  test(
    'downgrades and redirect cycles stop without another connection',
    () async {
      for (final location in [
        'http://recipes.example.test/dinner',
        '/dinner',
      ]) {
        var connects = 0;
        final reader = NativeRecipeLinkReader(
          lookup: (_) async => [_public4],
          openPeer: (_, address, _) async {
            connects++;
            return _response(
              address,
              status: 301,
              headers: {
                HttpHeaders.locationHeader: [location],
              },
            );
          },
        );
        await expectLater(reader.fetch(_original), _failure('unsafe_redirect'));
        expect(connects, 1);
      }
    },
  );

  test(
    'a response with an unexpected actual address or port is discarded',
    () async {
      for (final (peer, port) in [(_public6, 443), (_public4, 8443)]) {
        var closed = false;
        final reader = NativeRecipeLinkReader(
          lookup: (_) async => [_public4],
          openPeer: (_, _, _) async =>
              _response(peer, port: port, onClose: () => closed = true),
        );
        await expectLater(
          reader.fetch(_original),
          _failure('blocked_destination'),
        );
        expect(closed, isTrue);
      }
    },
  );

  test(
    'network reachability may fall back to another validated address',
    () async {
      final attempts = <InternetAddress>[];
      final reader = NativeRecipeLinkReader(
        lookup: (_) async => [_public6, _public4],
        openPeer: (_, address, _) async {
          attempts.add(address);
          if (address == _public6) throw const SocketException('No IPv6 route');
          return _response(address);
        },
      );
      expect((await reader.fetch(_original)).url, _original);
      expect(attempts, [_public6, _public4]);
    },
  );

  test(
    'rejects unsupported media and overly large bodies with cleanup',
    () async {
      final errors =
          <(String, RecipeLinkPeerResponse Function(void Function()))>[
            (
              'unsupported_content',
              (close) => _response(
                _public4,
                headers: const {
                  HttpHeaders.contentTypeHeader: ['image/jpeg'],
                },
                onClose: close,
              ),
            ),
            (
              'unsupported_content',
              (close) => _response(
                _public4,
                headers: const {
                  HttpHeaders.contentTypeHeader: ['text/html'],
                  HttpHeaders.contentEncodingHeader: ['gzip'],
                },
                onClose: close,
              ),
            ),
            (
              'response_too_large',
              (close) => _response(
                _public4,
                contentLength: NativeRecipeLinkReader.maxResponseBytes + 1,
                onClose: close,
              ),
            ),
            (
              'response_too_large',
              (close) => _response(
                _public4,
                body: Stream.fromIterable([
                  List<int>.filled(NativeRecipeLinkReader.maxResponseBytes, 32),
                  [32],
                ]),
                onClose: close,
              ),
            ),
          ];
      for (final (code, response) in errors) {
        var closed = false;
        final reader = NativeRecipeLinkReader(
          lookup: (_) async => [_public4],
          openPeer: (_, _, _) async => response(() => closed = true),
        );
        await expectLater(reader.fetch(_original), _failure(code));
        expect(closed, isTrue);
      }
    },
  );

  test('the deadline closes a peer delivered after timeout', () async {
    final response = Completer<RecipeLinkPeerResponse>();
    final starting = Completer<void>();
    final closed = Completer<void>();
    final reader = NativeRecipeLinkReader(
      timeout: const Duration(milliseconds: 60),
      lookup: (_) async => [_public4],
      openPeer: (_, _, _) {
        starting.complete();
        return response.future;
      },
    );

    final failure = expectLater(reader.fetch(_original), _failure('timeout'));
    await starting.future;
    await failure;
    response.complete(_response(_public4, onClose: closed.complete));
    await closed.future;
  });

  test(
    'the web fallback reports unsupported without starting a request',
    () async {
      await expectLater(
        stub.createRecipeLinkReader().fetch(_original),
        _failure('unsupported_platform'),
      );
    },
  );
}
