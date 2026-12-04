import 'diary_meal_slot.dart';

/// Legacy targets preserved for localization and historical records.
///
/// This list is independent from persisted diary rows so a user can choose a
/// destination before selecting a food. The values remain the existing meal
/// types consumed by the meal repository.
const foodLogMealTypes = legacyDiaryMealSlotIds;

String? configuredFoodLogMealName(
  String type,
  List<String?>? names, [
  List<DiaryMealSlot>? slots,
]) {
  final index = foodLogMealTypes.indexOf(type);
  final name = names != null && index >= 0 && index < names.length
      ? names[index]?.trim()
      : null;
  if (name != null && name.isNotEmpty) return name;
  return slots?.where((slot) => slot.id == type).firstOrNull?.displayName;
}

String normalizeFoodLogMealType(String? value) {
  return value != null && isDiaryMealSlotId(value)
      ? value
      : foodLogMealTypes.first;
}

String foodLogMealTitle(String type) {
  return switch (type) {
    'breakfast' => 'Breakfast',
    'lunch' => 'Lunch',
    'dinner' => 'Dinner',
    'snack' => 'Snack',
    _ => isCustomDiaryMealSlotId(type) ? 'Meal' : 'Breakfast',
  };
}
