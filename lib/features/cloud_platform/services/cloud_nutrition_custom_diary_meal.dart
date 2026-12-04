part of 'cloud_nutrition_snapshot_codec.dart';

/// Cleartext inside the versioned custom diary exchange. The server sees only
/// a keyed identity, the mutation, and authenticated ciphertext.
final class CloudCustomDiaryMeal {
  const CloudCustomDiaryMeal._(this._snapshot, this.slotId, this._label);

  static const schema = 'bil.nutrition.custom-diary-meal.v1';
  static const recordKind = 'slot_meal';
  final CloudNutritionSnapshot _snapshot;
  final String slotId;
  final CloudPrintedLabelAttachment? _label;

  String get mealUuid => _snapshot.id;
  bool get deleted => _snapshot.deleted;

  static void _requireKey(List<int> key, String keyId) {
    if (key.length != 32 || sha256.convert(key).toString() != keyId) {
      throw const FormatException('Invalid custom diary account key.');
    }
  }

  static String _recordId(List<int> key, String ownerId, String mealUuid) =>
      Hmac(sha256, key)
          .convert(utf8.encode(jsonEncode([schema, ownerId, mealUuid])))
          .toString();

  Map<String, Object?> encode({
    required List<int> accountKey,
    required String keyId,
  }) {
    _requireKey(accountKey, keyId);
    final ownerId = _snapshot.data['ownerId']! as String;
    return {
      'schema': schema,
      'owner_id': ownerId,
      'key_id': keyId,
      'record_id': _recordId(accountKey, ownerId, mealUuid),
      'slot_id': slotId,
      'snapshot': jsonDecode(jsonEncode(_snapshot.toJson())),
      if (_label != null) 'printed_label': _label.toJson(),
    };
  }

  factory CloudCustomDiaryMeal.decode(
    Map<String, Object?> clear, {
    required List<int> accountKey,
    required String ownerId,
    required String keyId,
    required String recordId,
    required String mutation,
  }) {
    _requireKey(accountKey, keyId);
    const fields = {
      'schema',
      'owner_id',
      'key_id',
      'record_id',
      'slot_id',
      'snapshot',
    };
    final keys = clear.keys.toSet();
    if (!keys.containsAll(fields) ||
        keys.difference({...fields, 'printed_label'}).isNotEmpty ||
        clear['schema'] != schema ||
        clear['owner_id'] != ownerId ||
        clear['key_id'] != keyId ||
        clear['record_id'] != recordId) {
      throw const FormatException('Invalid custom diary meal envelope.');
    }
    final slotId = _text(clear['slot_id'], max: 37);
    final snapshot = CloudNutritionSnapshot.fromJson(
      _objectMap(clear['snapshot']),
    );
    if (mutation != (snapshot.deleted ? 'clear' : 'set') ||
        _recordId(accountKey, ownerId, snapshot.id) != recordId) {
      throw const FormatException('Invalid custom diary meal identity.');
    }
    _validateCustomDiaryMeal(snapshot, slotId, ownerId);
    final label = CloudPrintedLabelAttachment.decode(
      clear['printed_label'],
      snapshot: snapshot,
      ownerId: ownerId,
    );
    return CloudCustomDiaryMeal._(snapshot, slotId, label);
  }
}

void _validateCustomDiaryMeal(
  CloudNutritionSnapshot snapshot,
  String slotId,
  String ownerId,
) {
  final keys = snapshot.data.keys.toSet();
  final expected = {
    'schema',
    'ownerId',
    'meal',
    if (snapshot.deleted) 'deletedAt' else ...['items', 'foods'],
  };
  if (snapshot.scope != 'nutrition' ||
      snapshot.type != 'meal' ||
      snapshot.data['schema'] != CloudNutritionSnapshotCodec.schema ||
      snapshot.data['ownerId'] != ownerId ||
      !keys.containsAll(expected) ||
      keys.difference({
        ...expected,
        if (!snapshot.deleted) _eventDayKey,
      }).isNotEmpty) {
    throw const FormatException('Unsupported custom diary meal fields.');
  }
  final meal = Meal.fromJson(_localRow(snapshot.data['meal'], _mealRowKeys));
  if (meal.uuid != _text(snapshot.id, max: 512) ||
      meal.type != slotId ||
      !isCustomDiaryMealSlotId(meal.type) ||
      meal.revision < 1 ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(meal.dayKey) ||
      snapshot.deleted != (meal.deletedAt != null) ||
      (snapshot.deleted &&
          !meal.deletedAt!.isAtSameMomentAs(
            _date(snapshot.data['deletedAt']),
          ))) {
    throw const FormatException('Invalid custom diary meal binding.');
  }
  _text(meal.name, max: 500);
  _snapshotEventDays(snapshot);
}

extension CustomDiaryMealsCodec on CloudNutritionSnapshotCodec {
  Future<Set<String>> _knownCustomSlots() async {
    final slots = await DiaryMealSlotsRepository(
      PreferencesRepository(database),
    ).get();
    return {
      for (final slot in slots)
        if (!slot.isLegacy) slot.id,
    };
  }

  /// Includes archived slots and their history, through the existing
  /// nutrition detail, date, and food source validation.
  Future<List<CloudCustomDiaryMeal>> captureCustomDiaryMeals({
    String? mealUuid,
  }) async {
    await _checkOwner();
    return database.transaction(() async {
      final slots = await _knownCustomSlots();
      if (slots.isEmpty) {
        await _checkOwner();
        return const [];
      }
      final snapshots = await _capture(
        scopes: const {'nutrition'},
        recordType: mealUuid == null ? null : 'meal',
        recordId: mealUuid,
        customSlotIds: slots.toList(),
      );
      final output = <CloudCustomDiaryMeal>[];
      for (final snapshot in snapshots) {
        final slotId = _objectMap(snapshot.data['meal'])['type']! as String;
        _validateCustomDiaryMeal(snapshot, slotId, ownerId);
        output.add(
          CloudCustomDiaryMeal._(
            snapshot,
            slotId,
            await capturePrintedLabels(snapshot),
          ),
        );
      }
      await _checkOwner();
      return output;
    });
  }

  /// Server revision precedence and the accepted layout belong to the caller.
  Future<CloudPrintedLabelApplyResult?> applyCustomDiaryMeal(
    CloudCustomDiaryMeal incoming,
  ) async {
    await _checkOwner();
    final snapshot = incoming._snapshot;
    validateIncomingSnapshot(snapshot);
    _validateCustomDiaryMeal(snapshot, incoming.slotId, ownerId);
    return database.transaction(() async {
      await _checkOwner();
      final slots = await _knownCustomSlots();
      if (!slots.contains(incoming.slotId)) {
        throw StateError('custom_diary_meal_requires_restored_slot');
      }
      await _applyMeal(snapshot, customSlotIds: slots);
      final label = incoming._label;
      final result = label == null
          ? null
          : await applyPrintedLabels(snapshot, label);
      await _checkOwner();
      return result;
    });
  }
}
