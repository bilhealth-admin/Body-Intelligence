import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../data/repositories/diary_meal_slots_repository.dart';
import '../../daily_log/domain/diary_meal_slot.dart';
import 'aes_gcm_cloud_payload_cipher.dart';

/// The immutable cleartext projection inside a custom layout's encrypted
/// envelope. It deliberately carries neither meals nor legacy preferences.
final class CloudCustomMealSlotLayout {
  CloudCustomMealSlotLayout._({
    required this.ownerId,
    required this.keyId,
    required this.recordId,
    required List<DiaryCustomMealSlotDefinition> definitions,
  }) : definitions = List.unmodifiable(definitions);

  static const schema = 'bil.nutrition.custom-meal-slot-layout.v1';

  final String ownerId;
  final String keyId;
  final String recordId;
  final List<DiaryCustomMealSlotDefinition> definitions;

  Map<String, Object?> toJson() => {
    'schema': schema,
    'owner_id': ownerId,
    'key_id': keyId,
    'record_id': recordId,
    'slots': [
      for (final definition in definitions)
        {
          'id': definition.id,
          'name': definition.name,
          'archived': definition.archived,
          'legacy_slots_before': definition.legacySlotsBefore,
        },
    ],
  };

  String get fingerprint =>
      sha256.convert(utf8.encode(jsonEncode(toJson()))).toString();
}

/// The versioned layout payload for the custom diary slots stream.
/// Synchronization policy, transport negotiation and server revision conflict
/// decisions belong to the caller and must precede the transactional install.
final class CloudCustomMealSlotLayoutCodec {
  factory CloudCustomMealSlotLayoutCodec({
    required String ownerId,
    required String keyId,
    required Uint8List accountKey,
    required bool Function() ownerIsCurrent,
    SystemAesGcmPrimitive primitive =
        const MethodChannelSystemAesGcmPrimitive(),
  }) {
    if (ownerId.isEmpty ||
        ownerId != ownerId.trim() ||
        accountKey.length != 32 ||
        keyId != sha256.convert(accountKey).toString()) {
      throw const FormatException('Invalid custom meal slot key binding.');
    }
    Digest derive(String purpose) => Hmac(sha256, accountKey).convert(
      utf8.encode(
        jsonEncode([CloudCustomMealSlotLayout.schema, purpose, ownerId, keyId]),
      ),
    );
    final recordId = derive('record-identity').toString();
    final encryptionKey = Uint8List.fromList(
      derive('envelope-encryption').bytes,
    );
    try {
      return CloudCustomMealSlotLayoutCodec._(
        ownerId,
        keyId,
        recordId,
        ownerIsCurrent,
        AesGcmCloudPayloadCipher(encryptionKey, primitive: primitive),
      );
    } finally {
      encryptionKey.fillRange(0, encryptionKey.length, 0);
    }
  }

  const CloudCustomMealSlotLayoutCodec._(
    this.ownerId,
    this.keyId,
    this.recordId,
    this._ownerIsCurrent,
    this._cipher,
  );

  static const recordKind = 'slot_layout';
  static const _maximumEnvelopeBytes = 1024 * 1024;
  static const _bodyFields = {
    'schema',
    'owner_id',
    'key_id',
    'record_id',
    'slots',
  };
  static const _slotFields = {'id', 'name', 'archived', 'legacy_slots_before'};
  static const _sealedFields = {
    '_bil_cipher_v',
    'alg',
    'nonce',
    'ciphertext',
    'key_id',
  };

  final String ownerId;
  final String keyId;
  final String recordId;
  final bool Function() _ownerIsCurrent;
  final AesGcmCloudPayloadCipher _cipher;

  Future<CloudCustomMealSlotLayout> captureInCurrentTransaction(
    DiaryMealSlotsRepository repository,
  ) async {
    _checkOwner();
    final definitions = await repository.captureCustomSlotsInCurrentTransaction(
      ownerId: ownerId,
      ownerIsCurrent: _ownerIsCurrent,
    );
    _checkOwner();
    return _layout(definitions);
  }

  Future<Map<String, Object?>> seal(CloudCustomMealSlotLayout layout) async {
    _checkOwner();
    _checkLayoutIdentity(layout);
    final clear = layout.toJson();
    if (utf8.encode(jsonEncode(clear)).length > _maximumEnvelopeBytes) {
      throw const FormatException('Custom meal slot layout is too large.');
    }
    final envelope = <String, Object?>{
      ...await _cipher.encrypt(clear),
      'key_id': keyId,
    };
    _checkOwner();
    _validateEnvelope(envelope);
    return Map.unmodifiable(envelope);
  }

  Future<CloudCustomMealSlotLayout> open({
    required String ownerId,
    required String recordKind,
    required String recordId,
    required Map<String, Object?> payload,
  }) async {
    _checkOwner();
    if (ownerId != this.ownerId ||
        recordId != this.recordId ||
        recordKind != CloudCustomMealSlotLayoutCodec.recordKind) {
      throw const FormatException('Invalid custom meal slot record identity.');
    }
    final envelope = Map<String, Object?>.of(payload);
    _validateEnvelope(envelope);
    final clear = await _cipher.decrypt(envelope);
    _checkOwner();
    final definitions = clear['slots'];
    if (!_exact(clear, _bodyFields) ||
        clear['schema'] != CloudCustomMealSlotLayout.schema ||
        clear['owner_id'] != ownerId ||
        clear['key_id'] != keyId ||
        clear['record_id'] != recordId ||
        definitions is! List) {
      throw const FormatException('Invalid custom meal slot layout identity.');
    }
    return _layout([for (final value in definitions) _decodeDefinition(value)]);
  }

  /// Apply an already opened and revision-reviewed layout together with the
  /// caller's journal updates on the same owner database transaction.
  Future<void> installInCurrentTransaction(
    DiaryMealSlotsRepository repository,
    CloudCustomMealSlotLayout layout, {
    required List<DiaryCustomMealSlotDefinition> expectedLocal,
  }) async {
    _checkOwner();
    _checkLayoutIdentity(layout);
    await repository.applyCustomSlotsInCurrentTransaction(
      ownerId: ownerId,
      ownerIsCurrent: _ownerIsCurrent,
      definitions: layout.definitions,
      expectedLocal: expectedLocal,
    );
    _checkOwner();
  }

  CloudCustomMealSlotLayout _layout(
    List<DiaryCustomMealSlotDefinition> definitions,
  ) {
    validateDiaryCustomMealSlotDefinitions(definitions);
    return CloudCustomMealSlotLayout._(
      ownerId: ownerId,
      keyId: keyId,
      recordId: recordId,
      definitions: definitions,
    );
  }

  void _checkOwner() {
    if (!_ownerIsCurrent()) throw StateError('meal_slot_backup_owner_changed');
  }

  void _checkLayoutIdentity(CloudCustomMealSlotLayout layout) {
    if (layout.ownerId != ownerId ||
        layout.keyId != keyId ||
        layout.recordId != recordId) {
      throw const FormatException('Invalid custom meal slot layout binding.');
    }
  }

  void _validateEnvelope(Map<String, Object?> envelope) {
    final version = envelope['_bil_cipher_v'];
    final nonce = envelope['nonce'];
    final ciphertext = envelope['ciphertext'];
    if (!_exact(envelope, _sealedFields) ||
        version is! int ||
        version != 1 ||
        envelope['alg'] != 'A256GCM' ||
        envelope['key_id'] != keyId ||
        nonce is! String ||
        nonce.length != 16 ||
        ciphertext is! String ||
        ciphertext.length > _maximumEnvelopeBytes ||
        !_isCanonicalBase64Url(nonce) ||
        !_isCanonicalBase64Url(ciphertext) ||
        utf8.encode(jsonEncode(envelope)).length > _maximumEnvelopeBytes) {
      throw const FormatException('Invalid custom meal slot cipher envelope.');
    }
  }

  static bool _isCanonicalBase64Url(String value) {
    try {
      return base64Url.encode(base64Url.decode(value)) == value;
    } on FormatException {
      return false;
    }
  }

  static DiaryCustomMealSlotDefinition _decodeDefinition(Object? value) {
    if (value is! Map ||
        !_exact(value, _slotFields) ||
        value['id'] is! String ||
        value['name'] is! String ||
        value['archived'] is! bool ||
        value['legacy_slots_before'] is! int) {
      throw const FormatException('Invalid custom meal slot definition.');
    }
    return DiaryCustomMealSlotDefinition(
      id: value['id']! as String,
      name: value['name']! as String,
      archived: value['archived']! as bool,
      legacySlotsBefore: value['legacy_slots_before']! as int,
    );
  }

  static bool _exact(Map<Object?, Object?> map, Set<String> fields) =>
      map.length == fields.length && fields.every(map.containsKey);
}
