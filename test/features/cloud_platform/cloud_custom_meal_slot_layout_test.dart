import 'dart:convert';
import 'dart:typed_data';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/diary_meal_slots_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_custom_meal_slot_layout.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_meal_slot.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'layout-owner';
const _layoutKey = 'diary.mealSlots.v1';
const _privateName = 'Private training meal';
const _active = DiaryCustomMealSlotDefinition(
  id: 'meal_11111111111141118111111111111111',
  name: _privateName,
  archived: false,
  legacySlotsBefore: 1,
);
const _archived = DiaryCustomMealSlotDefinition(
  id: 'meal_22222222222242228222222222222222',
  name: 'وجبة مؤرشفة',
  archived: true,
  legacySlotsBefore: 1,
);

void main() {
  late _Primitive primitive;
  late CloudCustomMealSlotLayoutCodec codec;
  late CloudCustomMealSlotLayout layout;
  late Map<String, Object?> sealed;

  setUp(() async {
    primitive = _Primitive();
    codec = _codec(primitive);
    final source = _database();
    final repository = _repository(source);
    await source.transaction(
      () => repository.applyCustomSlotsInCurrentTransaction(
        ownerId: _owner,
        ownerIsCurrent: () => true,
        definitions: [_active, _archived],
        expectedLocal: [],
      ),
    );
    await PreferencesRepository(source).set('diary.mealName.0', 'Local label');
    layout = await source.transaction(
      () => codec.captureInCurrentTransaction(repository),
    );
    sealed = await codec.seal(layout);
  });

  test(
    'round-trips ordered custom definitions through the cipher seam',
    () async {
      expect(sealed.keys.toSet(), {
        '_bil_cipher_v',
        'alg',
        'nonce',
        'ciphertext',
        'key_id',
      });
      expect(sealed['alg'], 'A256GCM');
      expect(jsonEncode(sealed), isNot(contains(_privateName)));
      expect(layout.toJson().toString(), isNot(contains('Local label')));
      expect(codec.recordId, matches(r'^[0-9a-f]{64}$'));
      expect(_codec(primitive).recordId, codec.recordId);
      expect(
        _codec(primitive, owner: 'other-owner').recordId,
        isNot(codec.recordId),
      );
      expect(_codec(primitive, keyByte: 32).recordId, isNot(codec.recordId));
      final opened = await _open(codec, sealed);
      expect(opened.definitions, [_active, _archived]);
      expect(opened.fingerprint, layout.fingerprint);
    },
  );

  test('rejects mismatched account key and outer routing identity', () async {
    expect(
      () => CloudCustomMealSlotLayoutCodec(
        ownerId: _owner,
        keyId: codec.keyId,
        accountKey: _key(32),
        ownerIsCurrent: () => true,
        primitive: primitive,
      ),
      throwsFormatException,
    );
    await expectLater(
      codec.open(
        ownerId: 'other-owner',
        recordKind: CloudCustomMealSlotLayoutCodec.recordKind,
        recordId: codec.recordId,
        payload: sealed,
      ),
      throwsFormatException,
    );
    await expectLater(
      codec.open(
        ownerId: _owner,
        recordKind: 'closed_day',
        recordId: codec.recordId,
        payload: sealed,
      ),
      throwsFormatException,
    );
    await expectLater(
      codec.open(
        ownerId: _owner,
        recordKind: CloudCustomMealSlotLayoutCodec.recordKind,
        recordId: _codec(primitive, keyByte: 32).recordId,
        payload: sealed,
      ),
      throwsFormatException,
    );
    for (final bad in [
      {...sealed}..remove('key_id'),
      {...sealed, 'key_id': _codec(primitive, keyByte: 32).keyId},
      {...sealed, '_bil_cipher_v': 1.0},
      {...sealed, 'unexpected': 1},
      {...sealed, 'ciphertext': base64Url.encode(Uint8List(32))},
    ]) {
      await expectLater(_open(codec, bad), throwsFormatException);
    }
  });

  test('rejects malformed or forged decrypted layout records', () async {
    final valid = layout.toJson();
    final rows = (valid['slots']! as List).cast<Map<String, Object?>>();
    for (final bad in [
      {...valid}..remove('slots'),
      {...valid, 'schema': 'future_version'},
      {...valid, 'owner_id': 'other-owner'},
      {...valid, 'record_id': _codec(primitive, keyByte: 32).recordId},
      {...valid, 'key_id': _codec(primitive, keyByte: 32).keyId},
      {
        ...valid,
        'meal_names': {'breakfast': 'Legacy label'},
      },
      {
        ...valid,
        'slots': [rows[0], rows[0]],
      },
      {
        ...valid,
        'slots': [
          {...rows[0]}..remove('archived'),
        ],
      },
      {
        ...valid,
        'slots': [
          {...rows[0], 'id': 'breakfast'},
        ],
      },
      {
        ...valid,
        'slots': [
          {...rows[0], 'name': ' '},
        ],
      },
      {
        ...valid,
        'slots': [
          {...rows[0], 'legacy_slots_before': 5},
        ],
      },
      {
        ...valid,
        'slots': [
          {...rows[0], 'legacy_slots_before': 1.0},
        ],
      },
      {
        ...valid,
        'slots': [
          {...rows[0], 'legacy_slots_before': 3},
          rows[1],
        ],
      },
    ]) {
      primitive.clearOverride = Uint8List.fromList(
        utf8.encode(jsonEncode(bad)),
      );
      await expectLater(_open(codec, sealed), throwsFormatException);
    }
  });

  test(
    'install is atomic with caller journal and checks database ownership',
    () async {
      final destination = _database();
      final repository = _repository(destination);
      final preferences = PreferencesRepository(destination);
      final opened = await _open(codec, sealed);
      await expectLater(
        destination.transaction(() async {
          await codec.installInCurrentTransaction(
            repository,
            opened,
            expectedLocal: [],
          );
          await preferences.setManyInCurrentTransaction({'journal': 'partial'});
          throw StateError('abort restore');
        }),
        throwsStateError,
      );
      expect(await preferences.get(_layoutKey), isNull);
      expect(await preferences.get('journal'), isNull);
      await destination.transaction(() async {
        await codec.installInCurrentTransaction(
          repository,
          opened,
          expectedLocal: [],
        );
        await preferences.setManyInCurrentTransaction({'journal': 'accepted'});
      });
      expect(await preferences.get('journal'), 'accepted');
      expect(
        (await destination.transaction(
          () => codec.captureInCurrentTransaction(repository),
        )).definitions,
        [_active, _archived],
      );
      final otherOwner = _database(owner: 'another-owner');
      await expectLater(
        otherOwner.transaction(
          () => codec.installInCurrentTransaction(
            _repository(otherOwner),
            opened,
            expectedLocal: [],
          ),
        ),
        throwsStateError,
      );
      expect(await PreferencesRepository(otherOwner).get(_layoutKey), isNull);
    },
  );

  test('checks the captured owner epoch after the cipher returns', () async {
    var active = true;
    final changing = _codec(primitive, ownerIsCurrent: () => active);
    primitive.afterDecrypt = () => active = false;
    await expectLater(_open(changing, sealed), throwsStateError);
  });
}

AppDatabase _database({String owner = _owner}) {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: owner,
  );
  addTearDown(database.close);
  return database;
}

DiaryMealSlotsRepository _repository(AppDatabase db) =>
    DiaryMealSlotsRepository(PreferencesRepository(db));

Uint8List _key(int value) => Uint8List.fromList(List<int>.filled(32, value));

CloudCustomMealSlotLayoutCodec _codec(
  _Primitive primitive, {
  String owner = _owner,
  int keyByte = 31,
  bool Function()? ownerIsCurrent,
}) {
  final key = _key(keyByte);
  return CloudCustomMealSlotLayoutCodec(
    ownerId: owner,
    keyId: sha256.convert(key).toString(),
    accountKey: key,
    ownerIsCurrent: ownerIsCurrent ?? () => true,
    primitive: primitive,
  );
}

Future<CloudCustomMealSlotLayout> _open(
  CloudCustomMealSlotLayoutCodec codec,
  Map<String, Object?> sealed,
) => codec.open(
  ownerId: codec.ownerId,
  recordKind: CloudCustomMealSlotLayoutCodec.recordKind,
  recordId: codec.recordId,
  payload: sealed,
);

/// Fixture for the system primitive seam. Opaque handles stand in for the
/// OS-owned ciphertext; platform cryptography is covered by its own tests.
final class _Primitive implements SystemAesGcmPrimitive {
  final _encrypted = <String, Uint8List>{};
  int _counter = 0;
  Uint8List? clearOverride;
  void Function()? afterDecrypt;

  @override
  bool get isSupported => true;

  String _sealedKey(Uint8List key, Uint8List nonce, Uint8List protectedBytes) =>
      [
        for (final bytes in [key, nonce, protectedBytes])
          base64Url.encode(bytes),
      ].join('.');

  @override
  Future<SystemAesGcmSealedPayload> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
  }) async {
    final nonce = Uint8List(12)..[0] = ++_counter;
    final protectedBytes = Uint8List(32)..[0] = _counter;
    _encrypted[_sealedKey(key, nonce, protectedBytes)] = Uint8List.fromList(
      plaintext,
    );
    return SystemAesGcmSealedPayload(
      nonce: nonce,
      protectedBytes: protectedBytes,
    );
  }

  @override
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List protectedBytes,
  }) async {
    final clear = _encrypted[_sealedKey(key, nonce, protectedBytes)];
    if (clear == null) throw const FormatException('Unauthenticated fixture.');
    afterDecrypt?.call();
    return clearOverride ?? clear;
  }
}
