import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/features/recipe_import/services/public_recipe_page_parser.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_link_reader_contract.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_link_reader_io.dart';

const _requestLimit = 8192;
const _responseLimit = 2 * 1024 * 1024;
const _maxInFlight = 8;
const _bodyTimeout = Duration(seconds: 4);
const _secretHeader = 'x-bil-recipe-relay-key';
const _ownerHeader = 'x-bil-recipe-relay-owner';
final _ownerId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

Future<void> main() async {
  final settings = Platform.environment;
  final port = int.tryParse(settings['BIL_RECIPE_RELAY_PORT'] ?? '8789');
  if (port == null || port < 1 || port > 65535) {
    stderr.writeln('BIL_RECIPE_RELAY_PORT must be a valid port.');
    exitCode = 64;
    return;
  }
  try {
    await startRecipeLinkRelay(
      port: port,
      internalKey: settings['BIL_RECIPE_RELAY_KEY'] ?? '',
    );
  } on ArgumentError {
    stderr.writeln('A valid BIL_RECIPE_RELAY_KEY is required.');
    exitCode = 64;
  }
}

/// Private loopback origin for the authenticated BIL Edge Function.
/// Keep a single ingress instance for the in-memory per-account quota.
Future<HttpServer> startRecipeLinkRelay({
  required int port,
  required String internalKey,
  RecipeLinkReader reader = const NativeRecipeLinkReader.forRelay(),
  DateTime Function() now = DateTime.now,
}) async {
  if (!RegExp(r'^[A-Za-z0-9_-]{32,128}$').hasMatch(internalKey)) {
    throw ArgumentError('Invalid recipe relay key length or encoding');
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  server.idleTimeout = const Duration(seconds: 5);
  var inFlight = 0;
  var activeHour = -1;
  final requestsByOwner = <String, int>{};
  server.listen((request) async {
    final response = request.response;
    response.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('x-content-type-options', 'nosniff');
    response.persistentConnection = false;
    try {
      if (request.method != 'POST' ||
          request.uri.toString() != '/read-recipe') {
        _error(response, HttpStatus.notFound, 'not_found');
        return;
      }
      if (!_matchesKey(request.headers[_secretHeader], internalKey)) {
        _error(response, HttpStatus.unauthorized, 'unauthorized');
        return;
      }
      final owners = request.headers[_ownerHeader];
      final owner = owners?.length == 1 ? owners!.single : null;
      if (owner == null || !_ownerId.hasMatch(owner)) {
        _error(response, HttpStatus.unauthorized, 'unauthorized');
        return;
      }
      if (request.headers.contentType?.mimeType != 'application/json') {
        _error(response, HttpStatus.unsupportedMediaType, 'invalid_request');
        return;
      }
      if (inFlight == _maxInFlight) {
        _error(response, HttpStatus.serviceUnavailable, 'unavailable');
        return;
      }
      inFlight++;
      try {
        final url = await _readUrl(request);
        final hour = now().millisecondsSinceEpoch ~/ 3600000;
        if (hour != activeHour) {
          requestsByOwner.clear();
          activeHour = hour;
        }
        final count = requestsByOwner[owner];
        if (count == null && requestsByOwner.length >= 4096) {
          _error(response, HttpStatus.serviceUnavailable, 'unavailable');
          return;
        }
        if ((count ?? 0) >= 30) {
          _error(response, HttpStatus.tooManyRequests, 'rate_limited');
          return;
        }
        requestsByOwner[owner] = (count ?? 0) + 1;
        final page = await reader.fetch(url);
        final recipes = PublicRecipePageParser.parse(page.html);
        final result = utf8.encode(
          jsonEncode({
            'source': page.url.toString(),
            'recipes': recipes.map(_encodeRecipe).toList(growable: false),
          }),
        );
        if (result.length > _responseLimit) {
          _error(response, HttpStatus.badGateway, 'response_too_large');
          return;
        }
        response.contentLength = result.length;
        response.add(result);
      } on _InvalidRequest catch (error) {
        _error(response, error.status, 'invalid_request');
      } on RecipeLinkReadException catch (error) {
        final status = switch (error.code) {
          'invalid_url' => HttpStatus.badRequest,
          'blocked_destination' || 'unsafe_redirect' => HttpStatus.forbidden,
          'timeout' => HttpStatus.gatewayTimeout,
          _ => HttpStatus.badGateway,
        };
        _error(response, status, error.code);
      } on Object {
        _error(response, HttpStatus.badGateway, 'unavailable');
      } finally {
        inFlight--;
      }
    } finally {
      try {
        await response.close();
      } on IOException {
        // A disconnected caller has no response to receive.
      }
    }
  });
  return server;
}

bool _matchesKey(List<String>? headers, String expected) {
  if (headers == null || headers.length != 1) return false;
  final actual = headers.single;
  var differences = actual.length ^ expected.length;
  for (var i = 0; i < expected.length; i++) {
    final codeUnit = i < actual.length ? actual.codeUnitAt(i) : 0;
    differences |= codeUnit ^ expected.codeUnitAt(i);
  }
  return differences == 0;
}

Future<Uri> _readUrl(HttpRequest request) async {
  if (request.contentLength > _requestLimit) {
    throw const _InvalidRequest(HttpStatus.requestEntityTooLarge);
  }
  final chunks = StreamIterator(request);
  final elapsed = Stopwatch()..start();
  final bytes = <int>[];
  try {
    while (await chunks.moveNext().timeout(_bodyTimeout - elapsed.elapsed)) {
      final chunk = chunks.current;
      if (chunk.length > _requestLimit - bytes.length) {
        throw const _InvalidRequest(HttpStatus.requestEntityTooLarge);
      }
      bytes.addAll(chunk);
    }
    final parsed = jsonDecode(utf8.decode(bytes));
    final raw = parsed is Map<String, dynamic> ? parsed['url'] : null;
    final url = raw is String ? Uri.tryParse(raw) : null;
    if (url != null && parsed is Map<String, dynamic> && parsed.length == 1) {
      return url;
    }
  } on FormatException {
    throw const _InvalidRequest(HttpStatus.badRequest);
  } on TimeoutException {
    throw const _InvalidRequest(HttpStatus.requestTimeout);
  } finally {
    await chunks.cancel();
  }
  throw const _InvalidRequest(HttpStatus.badRequest);
}

Map<String, Object?> _encodeRecipe(PublicRecipeCandidate recipe) => {
  'name': recipe.name,
  'servings': recipe.servings,
  'prep_minutes': recipe.prepMinutes,
  'cook_minutes': recipe.cookMinutes,
  'ingredients': [
    for (final entry in recipe.ingredients)
      {
        'original': entry.original,
        'name': entry.name,
        'quantity': entry.quantity,
        'unit': entry.unit,
      },
  ],
  'steps': recipe.steps,
};

void _error(HttpResponse response, int status, String code) {
  response.statusCode = status;
  response.write(jsonEncode({'error': code}));
}

final class _InvalidRequest implements Exception {
  const _InvalidRequest(this.status);

  final int status;
}
