const legacyDiaryMealSlotIds = <String>[
  'breakfast',
  'lunch',
  'dinner',
  'snack',
];

final _customDiaryMealSlotId = RegExp(
  r'^meal_[0-9a-f]{12}4[0-9a-f]{3}[89ab][0-9a-f]{15}$',
);

bool isCustomDiaryMealSlotId(String id) => _customDiaryMealSlotId.hasMatch(id);

bool isDiaryMealSlotId(String id) =>
    legacyDiaryMealSlotIds.contains(id) || isCustomDiaryMealSlotId(id);

final class DiaryMealSlot {
  const DiaryMealSlot({required this.id, this.name, this.archived = false});

  final String id;

  /// Null uses the translated name of a legacy slot. An empty legacy name
  /// retains the original hide-empty-diary-row preference.
  final String? name;
  final bool archived;

  bool get isLegacy => legacyDiaryMealSlotIds.contains(id);
  bool get showWhenEmpty => !archived && name != '';
  String? get displayName => name == null || name!.isEmpty ? null : name;
}

/// Account-scoped transfer metadata for a custom slot. List order preserves
/// custom order within each group. [legacySlotsBefore] says how many legacy
/// slots precede this slot, without transmitting any legacy slot preferences.
final class DiaryCustomMealSlotDefinition {
  const DiaryCustomMealSlotDefinition({
    required this.id,
    required this.name,
    required this.archived,
    required this.legacySlotsBefore,
  });

  final String id;
  final String name;
  final bool archived;
  final int legacySlotsBefore;

  @override
  bool operator ==(Object other) =>
      other is DiaryCustomMealSlotDefinition &&
      id == other.id &&
      name == other.name &&
      archived == other.archived &&
      legacySlotsBefore == other.legacySlotsBefore;

  @override
  int get hashCode => Object.hash(id, name, archived, legacySlotsBefore);
}

bool isValidDiaryMealSlotName(String value) =>
    value.trim().isNotEmpty &&
    value.runes.length <= 80 &&
    !value.contains('\n');

/// Validates a complete custom-slot layout before it can be encoded or applied.
Set<String> validateDiaryCustomMealSlotDefinitions(
  Iterable<DiaryCustomMealSlotDefinition> definitions,
) {
  var previousPosition = 0;
  final ids = <String>{};
  for (final definition in definitions) {
    if (!isCustomDiaryMealSlotId(definition.id) ||
        !ids.add(definition.id) ||
        !isValidDiaryMealSlotName(definition.name) ||
        definition.legacySlotsBefore < previousPosition ||
        definition.legacySlotsBefore > legacyDiaryMealSlotIds.length) {
      throw const FormatException('Invalid custom meal slot transfer.');
    }
    previousPosition = definition.legacySlotsBefore;
  }
  return ids;
}
