import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/features/recipe_import/services/account_recipe_link_reader.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_link_reader_contract.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_link_reader_io.dart';
import 'package:test/test.dart';

import '../../../tool/recipe_link_relay.dart';

const _testKey = 'synthetic-recipe-relay-test-key-1234';
const _ownerA = '00000000-0000-4000-8000-000000000001';
const _ownerB = '00000000-0000-4000-8000-000000000002';
final _publicAddress = InternetAddress('8.8.8.8');

void main() {
  late HttpServer relay;
  late HttpClient caller;
  late List<Uri> originRequests;
  late List<String> dnsRequests;

  setUp(() async {
    originRequests = [];
    dnsRequests = [];
    final reader = NativeRecipeLinkReader.forRelay(
      lookup: (host) async {
        dnsRequests.add(host);
        return [
          if (host == 'private.example.test')
            InternetAddress.loopbackIPv4
          else
            _publicAddress,
        ];
      },
      openPeer: (url, peer, _) async {
        originRequests.add(url);
        final redirect = switch (url.path) {
          '/start' => '/recipe',
          '/upgrade' => 'https://recipes.example.test/recipe',
          '/downgrade' => 'http://recipes.example.test/recipe',
          '/blocked' => 'http://private.example.test/recipe',
          _ => null,
        };
        return RecipeLinkPeerResponse(
          status: redirect == null ? 200 : 302,
          peer: peer,
          port: url.port,
          headers: {
            'content-type': ['text/html; charset=utf-8'],
            if (redirect != null) 'location': [redirect],
          },
          body: Stream.value(
            utf8.encode('''
<html><script type="application/ld+json">
{"@type":"Recipe","name":"Stew","recipeYield":"4 servings",
 "prepTime":"PT0M","recipeIngredient":["200 g carrots"],
 "recipeInstructions":["Cook gently."]}
</script><script>pageScriptNotReturned();</script></html>'''),
          ),
          close: () {},
        );
      },
    );
    relay = await startRecipeLinkRelay(
      port: 0,
      internalKey: _testKey,
      reader: reader,
      now: () => DateTime.utc(2026, 12, 3, 12),
    );
    caller = HttpClient()..findProxy = (_) => 'DIRECT';
  });

  tearDown(() async {
    caller.close(force: true);
    await relay.close(force: true);
  });

  Future<({int status, String body})> post(
    Object input, {
    String? key = _testKey,
    String? owner = _ownerA,
    String path = '/read-recipe',
  }) async {
    final request = await caller.postUrl(
      Uri.parse('http://127.0.0.1:${relay.port}$path'),
    );
    request.persistentConnection = false;
    request.headers.contentType = ContentType.json;
    if (key != null) request.headers.set('x-bil-recipe-relay-key', key);
    if (owner != null) request.headers.set('x-bil-recipe-relay-owner', owner);
    final bytes = utf8.encode(jsonEncode(input));
    request.contentLength = bytes.length;
    request.add(bytes);
    final response = await request.close();
    expect(response.headers.value('cache-control'), 'no-store');
    expect(response.headers.contentType?.mimeType, 'application/json');
    return (
      status: response.statusCode,
      body: await utf8.decoder.bind(response).join(),
    );
  }

  test(
    'only the authenticated ingress can read and receives recipe fields only',
    () async {
      final input = {'url': 'http://recipes.example.test/start#ignored'};
      expect((await post(input, key: null)).status, 401);
      expect((await post(input, key: 'wrong')).status, 401);
      expect((await post(input, owner: null)).status, 401);
      expect(
        (await post(input, path: '/read-recipe?url=elsewhere')).status,
        404,
      );
      expect(originRequests, isEmpty);

      final result = await post(input);
      expect(result.status, 200);
      expect(result.body, isNot(contains('pageScriptNotReturned')));
      final payload = jsonDecode(result.body) as Map<String, dynamic>;
      expect(payload.keys, unorderedEquals(['source', 'recipes']));
      expect(payload['source'], 'http://recipes.example.test/recipe');
      final recipes = payload['recipes'] as List<dynamic>;
      final recipe = recipes.single as Map<String, dynamic>;
      expect(recipe['name'], 'Stew');
      expect(recipe['servings'], 4);
      expect(recipe['ingredients'], [
        {
          'original': '200 g carrots',
          'name': 'carrots',
          'quantity': 200,
          'unit': 'g',
        },
      ]);
      expect(recipe['steps'], ['Cook gently.']);
      expect(originRequests.map((uri) => uri.port), [80, 80]);
      expect(dnsRequests, ['recipes.example.test', 'recipes.example.test']);
    },
  );

  test('HTTP can upgrade but HTTPS refuses a cleartext redirect', () async {
    final upgraded = await post({'url': 'http://recipes.example.test/upgrade'});
    expect(upgraded.status, 200);
    expect(originRequests.map((uri) => uri.scheme), ['http', 'https']);
    originRequests.clear();

    final downgrade = await post({
      'url': 'https://recipes.example.test/downgrade',
    });
    expect(downgrade.status, 403);
    expect(jsonDecode(downgrade.body), {'error': 'unsafe_redirect'});
    expect(originRequests.map((uri) => uri.scheme), ['https']);
  });

  test(
    'rejects invalid requests and validates DNS again before redirecting',
    () async {
      expect((await post({'url': 'not a URL'})).status, 400);
      expect(
        (await post({
          'url': 'http://recipes.example.test/recipe',
          'token': 'extra',
        })).status,
        400,
      );
      expect((await post({'url': 'a' * 9000})).status, 413);
      expect(dnsRequests, isEmpty);

      final redirected = await post({
        'url': 'http://recipes.example.test/blocked',
      });
      expect(redirected.status, 403);
      expect(jsonDecode(redirected.body), {'error': 'blocked_destination'});
      expect(dnsRequests, ['recipes.example.test', 'private.example.test']);
      expect(originRequests, hasLength(1));
    },
  );

  test('quota is independent for authenticated account identities', () async {
    final input = {'url': 'http://recipes.example.test/recipe'};
    for (var i = 0; i < 30; i++) {
      expect((await post(input)).status, 200);
    }
    expect((await post(input)).status, 429);
    expect((await post(input, owner: _ownerB)).status, 200);
    expect(originRequests, hasLength(31));
  });

  test(
    'the application decoder accepts zero prep and the final source',
    () async {
      final reader = AccountRecipeLinkReader(
        direct: const NativeRecipeLinkReader(),
        relayAllLinks: false,
        invoke: (url) async {
          final result = await post({'url': url.toString()});
          expect(result.status, 200);
          return jsonDecode(result.body);
        },
      );
      final result = await reader.fetch(
        Uri.parse('http://recipes.example.test/upgrade#ignored'),
      );
      expect(result.url, Uri.parse('https://recipes.example.test/recipe'));
      expect(result.html, isEmpty);
      final recipe = result.recipes!.single;
      expect(recipe.prepMinutes, 0);
      expect(recipe.ingredients.single.quantity, 200);
      expect(recipe.ingredients.single.unit, 'g');
    },
  );

  test('the HTTPS web path rejects a downgraded relay result', () async {
    final reader = AccountRecipeLinkReader(
      direct: const NativeRecipeLinkReader(),
      relayAllLinks: true,
      invoke: (_) async => {
        'source': 'http://recipes.example.test/recipe',
        'recipes': [],
      },
    );
    await expectLater(
      reader.fetch(Uri.parse('https://recipes.example.test/recipe')),
      throwsA(isA<RecipeLinkReadException>()),
    );
    expect(originRequests, isEmpty);
  });
}
