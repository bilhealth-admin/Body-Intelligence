import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/recipe_share_link.dart';
import '../domain/trusted_recipe.dart';
import 'trusted_recipe_parser.dart';

enum RecipeShareFailure {
  unavailable,
  retry,
  invalid,
  ownerChanged,
  capacity,
  requestRetired,
}

final class RecipeShareException implements Exception {
  const RecipeShareException(this.reason);
  final RecipeShareFailure reason;
}

typedef RecipeShareRemote = ({
  String id,
  String name,
  DateTime createdAt,
  DateTime expiresAt,
});

final class RecipeShareClient {
  const RecipeShareClient({
    required this.configuration,
    required this.httpClient,
    required this.publishableKey,
    required this.accessToken,
  });

  static const _maximumJsonBytes = 65664;
  static final _uuid = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
  );

  final RecipeShareConfiguration configuration;
  final http.Client httpClient;
  final String publishableKey;
  final String? Function(String owner) accessToken;

  static bool isReceiptId(String id) => _uuid.hasMatch(id) && id.length == 36;

  Future<String> create({
    required String owner,
    required String requestId,
    required RecipeShareLink link,
    required Map<String, Object?> snapshot,
  }) async {
    final response = await _post({
      'action': 'create',
      'requestId': requestId,
      'token': link.token,
      'recipe': snapshot,
    }, owner: owner);
    final id = response['id'];
    if (id is! String || !isReceiptId(id)) {
      throw const RecipeShareException(RecipeShareFailure.retry);
    }
    return id;
  }

  Future<void> revoke(String id, {required String owner}) async {
    final response = await _post({'action': 'revoke', 'id': id}, owner: owner);
    if (response['revoked'] != true) {
      throw const RecipeShareException(RecipeShareFailure.retry);
    }
  }

  Future<({List<RecipeShareRemote> shares, String? next})> list({
    required String owner,
    String? after,
  }) async {
    final response = await _post({
      'action': 'list',
      'after': ?after,
    }, owner: owner);
    final rows = response['shares'];
    final next = response['next'];
    if (rows is! List ||
        (next != null && (next is! String || !isReceiptId(next)))) {
      throw const RecipeShareException(RecipeShareFailure.retry);
    }
    final shares = <RecipeShareRemote>[];
    for (final row in rows) {
      final id = row is Map ? row['id'] : null;
      final name = row is Map ? row['name'] : null;
      final timestamp = row is Map ? row['createdAt'] : null;
      final createdAt = timestamp is String
          ? DateTime.tryParse(timestamp)
          : null;
      final expiration = row is Map ? row['expiresAt'] : null;
      final expiresAt = expiration is String
          ? DateTime.tryParse(expiration)
          : null;
      if (id is! String ||
          !isReceiptId(id) ||
          name is! String ||
          createdAt == null ||
          expiresAt == null ||
          !expiresAt.isAfter(createdAt)) {
        throw const RecipeShareException(RecipeShareFailure.retry);
      }
      shares.add((
        id: id,
        name: name,
        createdAt: createdAt,
        expiresAt: expiresAt,
      ));
    }
    return (shares: shares, next: next as String?);
  }

  Future<TrustedRecipeDraft> resolve(RecipeShareLink link) async {
    final response = await _post({'action': 'resolve', 'token': link.token});
    try {
      return TrustedRecipeParser.parse(jsonEncode(response['recipe']));
    } on Object {
      throw const RecipeShareException(RecipeShareFailure.invalid);
    }
  }

  Future<Map<String, Object?>> _post(
    Map<String, Object?> payload, {
    String? owner,
  }) async {
    final body = utf8.encode(jsonEncode(payload));
    if (body.length > _maximumJsonBytes) {
      throw const RecipeShareException(RecipeShareFailure.invalid);
    }
    final bearer = owner == null ? null : accessToken(owner);
    if (owner != null && (bearer == null || bearer.isEmpty)) {
      throw const RecipeShareException(RecipeShareFailure.ownerChanged);
    }
    final request = http.Request('POST', configuration.endpoint)
      ..followRedirects = false
      ..headers.addAll({
        'apikey': publishableKey,
        if (bearer != null) 'Authorization': 'Bearer $bearer',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Cache-Control': 'no-store',
      })
      ..bodyBytes = body;
    try {
      return await _read(request).timeout(const Duration(seconds: 15));
    } on RecipeShareException {
      rethrow;
    } on Object {
      throw const RecipeShareException(RecipeShareFailure.retry);
    }
  }

  Future<Map<String, Object?>> _read(http.Request request) async {
    final response = await httpClient.send(request);
    if (response.statusCode != 200 && response.statusCode != 410) {
      response.stream.listen(null).cancel().ignore();
      throw RecipeShareException(switch (response.statusCode) {
        404 => RecipeShareFailure.unavailable,
        400 || 409 || 413 => RecipeShareFailure.invalid,
        401 || 403 => RecipeShareFailure.ownerChanged,
        _ => RecipeShareFailure.retry,
      });
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maximumJsonBytes) {
        throw const RecipeShareException(RecipeShareFailure.invalid);
      }
      bytes.addAll(chunk);
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, Object?>) {
      throw const RecipeShareException(RecipeShareFailure.invalid);
    }
    if (response.statusCode == 410) {
      throw RecipeShareException(
        decoded['error'] == 'recipe_share_request_retired'
            ? RecipeShareFailure.requestRetired
            : RecipeShareFailure.retry,
      );
    }
    return decoded;
  }
}
