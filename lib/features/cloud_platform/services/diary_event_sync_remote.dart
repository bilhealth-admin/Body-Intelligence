import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../community/services/community_owner_operation.dart';
import 'aes_gcm_cloud_payload_cipher.dart';
import 'diary_event_sync_codec.dart';
import 'diary_event_sync_ports.dart';

export 'diary_event_sync_ports.dart' show DiaryEventConsent, DiaryEventPage;

/// Transport for the explicit v1 scopes. The caller owns the SQLite journal,
/// including retention of the exact sealed operation map for retries.
final class DiaryEventSyncRemote implements DiaryEventSyncTransport {
  const DiaryEventSyncRemote({
    required this._client,
    required this.ownerId,
    required this.scope,
    required this._isCurrent,
    required this._primitive,
  });

  static const _maxSequence = 9007199254740991;
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static final _recordKey = RegExp(r'^[0-9a-f]{64}$');

  final SupabaseClient _client;
  @override
  final String ownerId;
  @override
  final DiaryEventSyncScope scope;
  final bool Function() _isCurrent;
  final SystemAesGcmPrimitive _primitive;

  @override
  Future<DiaryEventConsent> readConsent() async =>
      _consent(await _rpc('bil_diary_event_state_v1', const {}, fieldCount: 6));

  @override
  Future<DiaryEventConsent> setConsent({
    required bool granted,
    required int currentRevision,
  }) async {
    _sequence(currentRevision);
    return _consent(
      await _rpc('bil_set_diary_event_consent_v1', {
        'p_granted': granted,
        'p_policy_version': 1,
        'p_expected_consent_revision': currentRevision,
      }, fieldCount: 6),
    );
  }

  @override
  Future<DiaryEventSyncCodec> resolveCodec(String epoch) async {
    _validateEpoch(epoch);
    if (!_primitive.isSupported) {
      throw StateError('System encryption unavailable for diary event sync');
    }
    final response = await _rpc(
      'bil_diary_event_scope_key_v1',
      {'p_epoch': epoch},
      fieldCount: 4,
      epoch: epoch,
    );
    final material = response['key_material'];
    if (material is! String || material.length != 44) {
      throw const FormatException('Invalid diary event scope key');
    }
    final key = base64.decode(material);
    try {
      if (base64.encode(key) != material) {
        throw const FormatException('Invalid diary event scope key');
      }
      return DiaryEventSyncCodec(
        ownerId: ownerId,
        scope: scope,
        epoch: epoch,
        scopeKey: key,
        primitive: _primitive,
      );
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  @override
  Future<DiaryEventPage> exchange({
    required String epoch,
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> sealedOperations,
    int limit = 50,
  }) async {
    _validateEpoch(epoch);
    _sequence(cursor);
    final requested = <String, String>{};
    for (final operation in sealedOperations) {
      final operationId = operation['operation_id'];
      final recordKey = operation['record_key'];
      if (operationId is! String ||
          !_uuid.hasMatch(operationId) ||
          requested.containsKey(operationId) ||
          recordKey is! String ||
          !_recordKey.hasMatch(recordKey)) {
        throw const FormatException('Invalid diary event exchange operations');
      }
      requested[operationId] = recordKey;
    }
    if (limit < 1 ||
        limit > 50 ||
        sealedOperations.length > 50 ||
        !_uuid.hasMatch(deviceId)) {
      throw const FormatException('Invalid diary event exchange request');
    }
    final response = await _rpc(
      'bil_diary_event_exchange_v1',
      {
        'p_epoch': epoch,
        'p_device_id': deviceId,
        'p_cursor': cursor,
        'p_operations': sealedOperations,
        'p_limit': limit,
      },
      fieldCount: 7,
      epoch: epoch,
    );
    final records = _rows(response['records'], limit);
    final receipts = _rows(response['receipts'], requested.length);
    if (receipts.length != requested.length) {
      throw const FormatException('Missing diary event operation receipt');
    }
    for (final receipt in receipts) {
      final operationId = receipt['operation_id'];
      if (receipt.length != 6 ||
          operationId is! String ||
          requested.remove(operationId) != receipt['record_key'] ||
          receipt['record_key'] is! String ||
          receipt['replayed'] is! bool ||
          !const {
            'applied',
            'conflict',
            'tombstoned',
          }.contains(receipt['disposition'])) {
        throw const FormatException('Mismatched diary event operation receipt');
      }
      final revision = _sequence(receipt['record_revision']);
      final sequence = _sequence(receipt['change_sequence']);
      if ((revision == 0) != (sequence == 0) ||
          (receipt['disposition'] != 'conflict' && revision == 0)) {
        throw const FormatException('Invalid diary event operation receipt');
      }
    }

    var lastSequence = cursor;
    final recordKeys = <String>{};
    for (final row in records) {
      final sequence = _sequence(row['change_sequence']);
      final key = row['record_key'];
      final tombstone = row['tombstone'];
      final sealed = row['sealed'];
      if (row.length != 5 ||
          key is! String ||
          !_recordKey.hasMatch(key) ||
          !recordKeys.add(key) ||
          sequence <= lastSequence ||
          _sequence(row['record_revision']) == 0 ||
          tombstone is! bool ||
          (tombstone ? sealed != null : sealed is! Map<String, Object?>) ||
          !row.containsKey('sealed')) {
        throw const FormatException('Invalid diary event record ordering');
      }
      lastSequence = sequence;
    }
    final hasMore = response['has_more'];
    if (response['next_cursor'] is! int ||
        response['next_cursor'] != lastSequence ||
        hasMore is! bool ||
        (hasMore && records.isEmpty)) {
      throw const FormatException('Invalid diary event page cursor');
    }
    return (
      receipts: receipts,
      records: records,
      nextCursor: lastSequence,
      hasMore: hasMore,
    );
  }

  DiaryEventConsent _consent(Map<String, Object?> response) {
    final revision = _sequence(response['consent_revision']);
    final granted = response['granted'];
    final epoch = response['consent_epoch'];
    if (response['consent_policy_version'] != 1 ||
        granted is! bool ||
        !response.containsKey('consent_epoch') ||
        (granted
            ? (epoch is! String || !_uuid.hasMatch(epoch))
            : epoch != null) ||
        (granted && revision == 0)) {
      throw const FormatException('Invalid diary event consent response');
    }
    return (revision: revision, epoch: epoch as String?);
  }

  Future<Map<String, Object?>> _rpc(
    String name,
    Map<String, Object?> params, {
    required int fieldCount,
    String? epoch,
  }) => CommunityOwnerOperation.run(
    client: _client,
    ownerId: ownerId,
    readOwner: () {
      final session = _client.auth.currentSession;
      return session == null || session.isExpired || session.user.isAnonymous
          ? null
          : session.user.id;
    },
    isCurrentOwner: _isCurrent,
    action: (operation) async {
      final response = await _client
          .rpc<Object?>(name, params: {'p_scope': scope.wireName, ...params})
          .timeout(const Duration(seconds: 20));
      operation.check();
      if (response is! Map<String, Object?> ||
          response.length != fieldCount ||
          response['protocol_version'] != 1 ||
          response['scope'] != scope.wireName ||
          (epoch != null && response['consent_epoch'] != epoch)) {
        throw const FormatException('Invalid diary event protocol response');
      }
      return response;
    },
  );

  static void _validateEpoch(String epoch) {
    if (!_uuid.hasMatch(epoch)) {
      throw const FormatException('Invalid diary event epoch');
    }
  }

  static int _sequence(Object? value) {
    if (value is! int || value < 0 || value > _maxSequence) {
      throw const FormatException('Invalid diary event sequence');
    }
    return value;
  }

  static List<Map<String, Object?>> _rows(Object? values, int limit) {
    if (values is! List || values.length > limit) {
      throw const FormatException('Invalid diary event result length');
    }
    return List.unmodifiable(
      values.map((value) {
        if (value is! Map<String, Object?>) {
          throw const FormatException('Malformed diary event result');
        }
        return Map<String, Object?>.unmodifiable(value);
      }),
    );
  }
}
