/// Canonical meal targets used by the standalone Food Log entry surface.
///
/// This list is independent from persisted diary rows so a user can choose a
/// destination before selecting a food. The values remain the existing meal
/// types consumed by the meal repository.
const foodLogMealTypes = <String>['breakfast', 'lunch', 'dinner', 'snack'];

String? configuredFoodLogMealName(String type, List<String?>? names) {
  final index = foodLogMealTypes.indexOf(type);
  if (names == null || index < 0 || index >= names.length) return null;
  final name = names[index]?.trim();
  return name == null || name.isEmpty ? null : name;
}

String normalizeFoodLogMealType(String? value) {
  return foodLogMealTypes.contains(value) ? value! : foodLogMealTypes.first;
}

String foodLogMealTitle(String type) {
  return switch (type) {
    'breakfast' => 'Breakfast',
    'lunch' => 'Lunch',
    'dinner' => 'Dinner',
    'snack' => 'Snack',
    _ => 'Breakfast',
  };
}
