import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../domain/recipe_share_link.dart';
import '../domain/trusted_recipe.dart';
import '../repositories/trusted_recipe_repository.dart';
import 'recipe_share_client.dart';
import 'trusted_recipe_parser.dart';

final class RecipeShareReceipt {
  const RecipeShareReceipt({
    required this.requestId,
    required this.link,
    required this.name,
    this.remoteId,
    this.pending,
  });

  final String requestId;
  final RecipeShareLink link;
  final String name;
  final String? remoteId;
  final Map<String, Object?>? pending;

  static RecipeShareReceipt decode(Object? raw) {
    if (raw is! Map<String, dynamic>) throw const FormatException();
    final request = raw['requestId'];
    final token = raw['token'];
    final name = raw['name'];
    final remote = raw['remoteId'];
    final pending = raw['pending'];
    final link = token is String ? RecipeShareLink.fromToken(token) : null;
    if (request is! String ||
        !RecipeShareClient.isReceiptId(request) ||
        link == null ||
        name is! String ||
        (remote == null && pending is! Map<String, Object?>) ||
        (remote != null &&
            (remote is! String ||
                !RecipeShareClient.isReceiptId(remote) ||
                pending != null))) {
      throw const FormatException();
    }
    return RecipeShareReceipt(
      requestId: request,
      link: link,
      name: name,
      remoteId: remote as String?,
      pending: pending as Map<String, Object?>?,
    );
  }

  Map<String, Object?> toJson() => {
    'requestId': requestId,
    'token': link.token,
    'name': name,
    if (remoteId != null) 'remoteId': remoteId,
    if (pending != null) 'pending': pending,
  };
}

/// Local copy and retry state is scoped to the owner and both isolated
/// origins. The Android keystore and nonmigrating iOS Keychain are separate
/// from BIL's recipe collection, diary, and cloud backup.
final class RecipeShareOwnerStore {
  RecipeShareOwnerStore({
    required this.owner,
    required this.client,
    required this.recipes,
    required this.stillCurrent,
    required this.storage,
  });

  final String owner;
  final RecipeShareClient client;
  final TrustedRecipeRepository recipes;
  final bool Function() stillCurrent;
  final FlutterSecureStorage storage;

  static const _limit = 24;

  late final String _key =
      'bil.recipe-share.v1.${sha256.convert(utf8.encode('$owner|${client.configuration.backendOrigin}|${client.configuration.webOrigin}'))}';
  Future<void> _tail = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() body) {
    final work = _tail.then((_) async {
      _checkOwner();
      return body();
    });
    _tail = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return work;
  }

  bool get isCurrent => stillCurrent();

  void _checkOwner() {
    if (!stillCurrent()) {
      throw const RecipeShareException(RecipeShareFailure.ownerChanged);
    }
  }

  Future<List<RecipeShareReceipt>> _read() async {
    final raw = await storage.read(key: _key);
    _checkOwner();
    if (raw == null) return [];
    try {
      final json = jsonDecode(raw) as List;
      final result = json.map(RecipeShareReceipt.decode).toList();
      if (result.length > _limit ||
          result.map((row) => row.requestId).toSet().length != result.length) {
        throw const FormatException();
      }
      return result;
    } on Object {
      throw const RecipeShareException(RecipeShareFailure.retry);
    }
  }

  Future<void> _write(List<RecipeShareReceipt> rows) async {
    _checkOwner();
    await storage.write(key: _key, value: jsonEncode(rows));
    _checkOwner();
  }

  Future<List<RecipeShareReceipt>> load() => _serial(_read);

  Future<RecipeShareReceipt> create(SavedTrustedRecipe saved) =>
      _serial(() async {
        final rows = await _read();
        final current = (await recipes.load())
            .where((row) => row.id == saved.id)
            .firstOrNull;
        _checkOwner();
        if (current == null ||
            jsonEncode(current.recipe.toJson()) !=
                jsonEncode(saved.recipe.toJson())) {
          throw const RecipeShareException(RecipeShareFailure.invalid);
        }
        final snapshot = recipeShareSnapshot(current.recipe);
        final encoded = jsonEncode(snapshot);
        final existing = rows.indexWhere(
          (row) => row.pending != null && jsonEncode(row.pending) == encoded,
        );
        if (existing >= 0) return _submit(rows, existing);
        if (rows.length >= _limit) {
          throw const RecipeShareException(RecipeShareFailure.capacity);
        }
        final random = Random.secure();
        final token = base64Url
            .encode(List<int>.generate(32, (_) => random.nextInt(256)))
            .replaceAll('=', '');
        final receipt = RecipeShareReceipt(
          requestId: const Uuid().v4(),
          link: RecipeShareLink.fromToken(token)!,
          name: current.recipe.name,
          pending: snapshot,
        );
        rows.insert(0, receipt);
        // Persist the original operation first: a lost response can only
        // retry that exact snapshot/token, even after changing the recipe.
        await _write(rows);
        return _submit(rows, 0);
      });

  Future<RecipeShareReceipt> retry(String requestId) => _serial(() async {
    final rows = await _read();
    final index = rows.indexWhere((row) => row.requestId == requestId);
    if (index < 0) {
      throw const RecipeShareException(RecipeShareFailure.unavailable);
    }
    return _submit(rows, index);
  });

  Future<RecipeShareReceipt> _submit(
    List<RecipeShareReceipt> rows,
    int index,
  ) async {
    final receipt = rows[index];
    final pending = receipt.pending;
    if (pending == null) return receipt;
    _checkOwner();
    final String remoteId;
    try {
      remoteId = await client.create(
        owner: owner,
        requestId: receipt.requestId,
        link: receipt.link,
        snapshot: pending,
      );
    } on RecipeShareException catch (error) {
      if (error.reason == RecipeShareFailure.requestRetired) {
        rows.removeAt(index);
        await _write(rows);
      }
      rethrow;
    }
    final active = RecipeShareReceipt(
      requestId: receipt.requestId,
      link: receipt.link,
      name: receipt.name,
      remoteId: remoteId,
    );
    rows[index] = active;
    await _write(rows);
    return active;
  }

  Future<({List<RecipeShareRemote> shares, String? next})> listRemote({
    String? after,
  }) => _serial(() async {
    final result = await client.list(owner: owner, after: after);
    _checkOwner();
    if (after == null && result.next == null) {
      final rows = await _read();
      final active = result.shares.map((item) => item.id).toSet();
      final before = rows.length;
      rows.removeWhere(
        (row) => row.remoteId != null && !active.contains(row.remoteId),
      );
      if (before != rows.length) await _write(rows);
    }
    return result;
  });

  Future<void> revoke(String remoteId) => _serial(() async {
    final rows = await _read();
    await client.revoke(remoteId, owner: owner);
    rows.removeWhere((row) => row.remoteId == remoteId);
    await _write(rows);
  });
}

/// Build a recipe-only snapshot. Local food keys and URL credentials or
/// tracking are stripped before the member sees the disclosure.
Map<String, Object?> recipeShareSnapshot(TrustedRecipeDraft recipe) {
  final fields = recipe.toJson();
  final publicFoodId = RegExp(r'^usda:[0-9]{1,195}$');
  fields['ingredients'] = [
    for (final row in recipe.ingredients)
      {
        'name': row.name,
        'quantity': row.quantity,
        'unit': row.unit,
        if (row.sourceRecordId case final String id
            when publicFoodId.hasMatch(id))
          'sourceRecordId': id,
      },
  ];
  final source = recipe.sourceUrl;
  fields.remove('sourceUrl');
  if (source != null &&
      source.scheme == 'https' &&
      !source.hasPort &&
      RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(source.host)) {
    final clean = Uri(scheme: 'https', host: source.host, path: source.path);
    if (!clean.toString().contains('@')) fields['sourceUrl'] = clean.toString();
  }
  final provenance = recipe.nutrition?.provenance;
  if (provenance?.recordId.startsWith('local:') == true) {
    final facts = fields['nutrition']! as Map<String, Object?>;
    facts['provenance'] = {
      ...provenance!.toJson(),
      'recordId': sha256.convert(utf8.encode(provenance.recordId)).toString(),
    };
  }
  final encoded = jsonEncode(fields);
  if (utf8.encode(encoded).length > 65536) {
    throw const RecipeShareException(RecipeShareFailure.invalid);
  }
  TrustedRecipeParser.parse(encoded);
  return fields;
}
