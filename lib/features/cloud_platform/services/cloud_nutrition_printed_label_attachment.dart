part of 'cloud_nutrition_snapshot_codec.dart';

/// Optional data for the encrypted restore envelope, beside the baseline
/// snapshot. An absent entry gives no permission to replace a local value.
/// A present null entry is an explicit clear for that exact accepted row.
final class CloudPrintedLabelAttachment {
  CloudPrintedLabelAttachment._(this._wire, this.foods, this.mealItems);

  static const schema = 'bil.nutrition.printed-label-attachment.v1';
  static const _maxWireBytes = 4 * 1024 * 1024;
  static const _header = {
    'schema',
    'ownerId',
    'recordType',
    'recordId',
    'foods',
    'mealItems',
  };

  final String _wire;
  final Map<String, ConfirmedPrintedLabelNutrition?> foods;
  final Map<String, ConfirmedPrintedLabelNutrition?> mealItems;

  Map<String, Object?> toJson() => _objectMap(jsonDecode(_wire));
  String get fingerprint => _labelDigest(_wire);

  static CloudPrintedLabelAttachment? build({
    required CloudNutritionSnapshot snapshot,
    required String ownerId,
    Map<String, ConfirmedPrintedLabelNutrition?> foods = const {},
    Map<String, ConfirmedPrintedLabelNutrition?> mealItems = const {},
  }) {
    if (foods.isEmpty && mealItems.isEmpty) return null;
    final targets = _PrintedLabelTargets(snapshot, ownerId);
    return _build(targets, foods, mealItems);
  }

  static CloudPrintedLabelAttachment _build(
    _PrintedLabelTargets targets,
    Map<String, ConfirmedPrintedLabelNutrition?> foods,
    Map<String, ConfirmedPrintedLabelNutrition?> mealItems,
  ) {
    final wire = _canonicalLabelJson({
      'schema': schema,
      'ownerId': targets.ownerId,
      'recordType': targets.snapshot.type,
      'recordId': targets.snapshot.id,
      'foods': {
        for (final entry in foods.entries)
          entry.key: _attachmentEntry(
            targets.food(entry.key, entry.value),
            entry.value,
          ),
      },
      'mealItems': {
        for (final entry in mealItems.entries)
          entry.key: _attachmentEntry(
            targets.item(entry.key, entry.value),
            entry.value,
          ),
      },
    });
    _checkSize(wire);
    return CloudPrintedLabelAttachment._(
      wire,
      Map.unmodifiable(foods),
      Map.unmodifiable(mealItems),
    );
  }

  static CloudPrintedLabelAttachment? decode(
    Object? raw, {
    required CloudNutritionSnapshot snapshot,
    required String ownerId,
  }) {
    if (raw == null) return null;
    final map = _objectMap(raw);
    final targets = _PrintedLabelTargets(snapshot, ownerId);
    if (!_sameKeys(map, _header) ||
        map['schema'] != schema ||
        map['ownerId'] != ownerId ||
        map['recordId'] != snapshot.id ||
        map['recordType'] != snapshot.type) {
      throw const FormatException('Invalid printed-label attachment identity.');
    }
    _checkSize(jsonEncode(map));

    final foods = _decodeChanges(map['foods'], targets.food);
    final items = _decodeChanges(map['mealItems'], targets.item);
    if (foods.isEmpty && items.isEmpty) {
      throw const FormatException('Empty printed-label attachment.');
    }
    return _build(targets, foods, items);
  }

  /// A sealed meal-item sidecar can also attest to its immutable food basis.
  /// Legacy rows and estimated, recipe, or Vision portions keep exact binding.
  static String? mealItemSidecarBinding({
    required CloudNutritionSnapshot snapshot,
    required String ownerId,
    required String itemId,
    required ConfirmedPrintedLabelNutrition? label,
  }) {
    if (snapshot.scope != 'nutrition' ||
        snapshot.type != 'meal' ||
        snapshot.deleted) {
      return null;
    }
    return _mealItemSidecarBinding(
      _PrintedLabelTargets(snapshot, ownerId),
      itemId,
      label,
    );
  }

  static String? _mealItemSidecarBinding(
    _PrintedLabelTargets targets,
    String itemId,
    ConfirmedPrintedLabelNutrition? label,
  ) {
    final row = targets.items[itemId];
    final foodId = row?['foodUuid'];
    if (row == null ||
        foodId is! String ||
        !targets.foods.containsKey(foodId)) {
      return null;
    }
    final item = _printedMealItem(row);
    final evidence = _readPrintedItemEvidence(item, targets.ownerKey, label);
    if (evidence == null) return null;

    final portion = evidence.portion;
    final unit = evidence.unit;
    final Object immutable;
    if (portion != null &&
        portion.quantity.evidence.kind != CoachFoodQuantityKind.estimated) {
      immutable = {'type': 'grams', 'food': portion.food.toJson()};
    } else if (unit != null) {
      immutable = {
        'type': 'unit',
        'identity': unit.identity,
        'name': unit.name,
        'source': unit.source,
        'owner': unit.ownerKey,
        'unit': unit.unit,
        'basisQuantity': unit.basisQuantity,
        'nutrients': unit.nutrients.toJson(),
      };
    } else {
      return null;
    }
    return _labelDigest(
      _canonicalLabelJson({
        'schema': 'bil.nutrition.printed-label-item-basis.v1',
        'ownerId': targets.ownerId,
        'mealUuid': targets.snapshot.id,
        'itemUuid': itemId,
        'foodUuid': foodId,
        'basisQuantity': item.servingSizeSnapshot,
        'basisUnit': item.servingUnitSnapshot,
        'foodEvidence': immutable,
      }),
    );
  }

  /// Rebind a previously sealed single-item attachment to the accepted row
  /// after a legacy peer changes mutable fields such as quantity or position.
  /// The original exact-row decoder and its wire format remain authoritative
  /// when the original snapshot matches.
  static CloudPrintedLabelAttachment? rebindMealItemSidecar(
    Object? raw, {
    required String binding,
    required CloudNutritionSnapshot snapshot,
    required String ownerId,
    required String itemId,
  }) {
    final map = _objectMap(raw);
    _checkSize(jsonEncode(map));
    if (!_printedLabelSha256.hasMatch(binding) ||
        !_sameKeys(map, _header) ||
        map['schema'] != schema ||
        map['ownerId'] != ownerId ||
        map['recordType'] != 'meal' ||
        map['recordId'] != snapshot.id ||
        _objectMap(map['foods']).isNotEmpty) {
      throw const FormatException('Invalid printed-label item sidecar.');
    }
    final items = _objectMap(map['mealItems']);
    if (items.length != 1 || !items.containsKey(itemId)) {
      throw const FormatException('Invalid printed-label item sidecar.');
    }
    final item = _objectMap(items[itemId]);
    final label = _decodeAttachmentLabel(item);
    final foodId = item['foodUuid'];
    final oldProjection = item['projectionSha256'];
    if (!_sameKeys(item, const {'mealUuid', 'foodUuid', 'projectionSha256'}) ||
        item['mealUuid'] != snapshot.id ||
        foodId is! String ||
        foodId.isEmpty ||
        oldProjection is! String ||
        !_printedLabelSha256.hasMatch(oldProjection)) {
      throw const FormatException('Invalid printed-label item binding.');
    }

    if (snapshot.scope != 'nutrition' ||
        snapshot.type != 'meal' ||
        snapshot.deleted) {
      return null;
    }
    final targets = _PrintedLabelTargets(snapshot, ownerId);
    if (targets.items[itemId]?['foodUuid'] != foodId ||
        _mealItemSidecarBinding(targets, itemId, label) != binding) {
      return null;
    }
    return _build(targets, const {}, {itemId: label});
  }

  static void _checkSize(String wire) {
    if (utf8.encode(wire).length > _maxWireBytes) {
      throw const FormatException('Printed-label attachment is too large.');
    }
  }
}

typedef _LabelBinding =
    Map<String, Object?> Function(
      String id,
      ConfirmedPrintedLabelNutrition? label,
    );

Map<String, Object?> _attachmentEntry(
  Map<String, Object?> binding,
  ConfirmedPrintedLabelNutrition? label,
) => {
  ...binding,
  'operation': label == null ? 'clear' : 'set',
  if (label != null) 'label': label.encodeForStorage(),
};

Map<String, ConfirmedPrintedLabelNutrition?> _decodeChanges(
  Object? raw,
  _LabelBinding binding,
) {
  final changes = <String, ConfirmedPrintedLabelNutrition?>{};
  for (final entry in _objectMap(raw).entries) {
    final value = _objectMap(entry.value);
    final label = _decodeAttachmentLabel(value);
    final expected = binding(entry.key, label);
    if (!_sameKeys(value, expected.keys.toSet()) ||
        expected.entries.any((field) => value[field.key] != field.value)) {
      throw const FormatException('Printed-label attachment row changed.');
    }
    changes[entry.key] = label;
  }
  return changes;
}

ConfirmedPrintedLabelNutrition? _decodeAttachmentLabel(
  Map<String, Object?> fields,
) {
  final operation = fields.remove('operation');
  if (operation == 'set' && fields['label'] is String) {
    return ConfirmedPrintedLabelNutrition.decodeFromStorage(
      fields.remove('label')! as String,
    );
  }
  if (operation != 'clear' || fields.containsKey('label')) {
    throw const FormatException('Invalid printed-label attachment operation.');
  }
  return null;
}

final _printedLabelSha256 = RegExp(r'^[0-9a-f]{64}$');

bool _sameKeys(Map<String, Object?> actual, Set<String> expected) =>
    actual.length == expected.length && actual.keys.every(expected.contains);

final class _PrintedLabelTargets {
  _PrintedLabelTargets(this.snapshot, this.ownerId) {
    if (snapshot.scope != 'nutrition' ||
        snapshot.deleted ||
        !const {'food', 'meal'}.contains(snapshot.type) ||
        ownerId.trim().isEmpty ||
        snapshot.data['ownerId'] != ownerId ||
        snapshot.data['schema'] != CloudNutritionSnapshotCodec.schema) {
      throw const FormatException('Unsupported printed-label attachment base.');
    }
    _text(snapshot.id, max: 512);
    if (snapshot.type == 'food') {
      final row = _objectMap(snapshot.data['food']);
      if (row['uuid'] != snapshot.id) {
        throw const FormatException('Printed-label food UUID changed.');
      }
      foods = _labelRows([row]);
      items = const {};
    } else {
      meal = _objectMap(snapshot.data['meal']);
      final parent = _localRow(meal, _mealRowKeys);
      if (parent['uuid'] != snapshot.id || parent['deletedAt'] != null) {
        throw const FormatException('Printed-label meal UUID changed.');
      }
      foods = _labelRows(_list(snapshot.data['foods']));
      items = _labelRows(_list(snapshot.data['items']));
    }
  }

  final CloudNutritionSnapshot snapshot;
  final String ownerId;
  String get ownerKey => LocalDatabaseScope.keyForOwner(ownerId);
  late final Map<String, Map<String, Object?>> foods, items;
  Map<String, Object?>? meal;

  Map<String, Object?> food(String id, ConfirmedPrintedLabelNutrition? label) {
    final row = foods[id];
    if (row == null) {
      throw const FormatException('Unknown printed-label food binding.');
    }
    try {
      final food = Food.fromJson(_localRow(row, _foodRowKeys));
      if (!_validPrintedFoodLabel(food, ownerKey, label)) {
        throw const FormatException('Printed label does not match the food.');
      }
      return {
        'revision': food.revision,
        'basisQuantity': food.servingSize,
        'basisUnit': food.servingUnit,
        'projectionSha256': _labelRowDigest(row),
      };
    } on TypeError {
      throw const FormatException('Invalid printed-label food projection.');
    }
  }

  Map<String, Object?> item(String id, ConfirmedPrintedLabelNutrition? label) {
    final row = items[id];
    final foodUuid = row?['foodUuid'];
    if (row == null ||
        meal == null ||
        foodUuid is! String ||
        !foods.containsKey(foodUuid)) {
      throw const FormatException('Unknown printed-label meal item binding.');
    }
    try {
      final item = _printedMealItem(row);
      if (!_validPrintedItemLabel(item, ownerKey, label)) {
        throw const FormatException(
          'Printed label does not match the meal item.',
        );
      }
      return {
        'mealUuid': snapshot.id,
        'foodUuid': foodUuid,
        'projectionSha256': _labelRowDigest(row),
      };
    } on TypeError {
      throw const FormatException(
        'Invalid printed-label meal item projection.',
      );
    }
  }
}

Map<String, Map<String, Object?>> _labelRows(List<Object?> rows) {
  final result = <String, Map<String, Object?>>{};
  for (final raw in rows) {
    final row = _objectMap(raw);
    final id = _text(row['uuid'], max: 512);
    if (result.containsKey(id)) {
      throw const FormatException('Duplicate printed-label projection.');
    }
    result[id] = row;
  }
  return result;
}

bool _validPrintedFoodLabel(
  Food food,
  String ownerKey,
  ConfirmedPrintedLabelNutrition? label,
) {
  if (!food.isCustom || food.revision < 1 || food.deletedAt != null) {
    return false;
  }
  final basis = FoodBasisEvidence.read(food, ownerKey: ownerKey);
  if (!basis.isValid) return false;
  if (label == null) return true;
  if (!StoredPrintedLabelNutrition.matchesBasis(
    label,
    food.servingSize,
    food.servingUnit,
  )) {
    return false;
  }
  if (label.declaredCarbohydratesGrams == null) return true;
  final normalized = label.normalizedTotalCarbohydratesGrams(
    fiberGrams: basis.value(FoodNutrient.fiber),
  );
  return normalized == basis.value(FoodNutrient.carbohydrates);
}

MealItem _printedMealItem(Map<String, Object?> row) {
  try {
    return MealItem.fromJson({
      ..._localRow(row, _itemRowKeys)..remove('foodUuid'),
      'mealId': 0,
      'foodId': 0,
    });
  } on TypeError {
    throw const FormatException('Invalid printed-label meal item projection.');
  }
}

bool _validPrintedItemLabel(
  MealItem item,
  String ownerKey,
  ConfirmedPrintedLabelNutrition? label,
) => _readPrintedItemEvidence(item, ownerKey, label) != null;

MealFoodEvidence? _readPrintedItemEvidence(
  MealItem item,
  String ownerKey,
  ConfirmedPrintedLabelNutrition? label,
) {
  if (item.deletedAt != null || item.revision < 1) return null;
  final candidate = item.copyWith(
    printedLabelNutritionJson: Value(label?.encodeForStorage()),
  );
  final evidence = MealFoodEvidence.read(candidate, ownerKey: ownerKey);
  if (!evidence.isValid ||
      (label != null && evidence.confirmedPrintedLabel == null)) {
    return null;
  }
  return evidence;
}

String _labelRowDigest(Map<String, Object?> row) =>
    _labelDigest(_canonicalLabelJson(row));

String _labelDigest(String wire) =>
    sha256.convert(utf8.encode(wire)).toString();

String _canonicalLabelJson(Object? value) =>
    jsonEncode(_canonicalLabelEntry(value));

Object? _canonicalLabelEntry(Object? value) {
  if (value is Map<String, Object?>) {
    return {
      for (final key in value.keys.toList()..sort())
        key: _canonicalLabelEntry(value[key]),
    };
  }
  return value is List ? value.map(_canonicalLabelEntry).toList() : value;
}
