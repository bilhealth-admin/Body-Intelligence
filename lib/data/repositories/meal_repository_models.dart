part of 'meal_repository.dart';

/// A copy must never replace or duplicate an existing active diary entry.
class MealDayCopyConflict extends StateError {
  MealDayCopyConflict() : super('Destination day already contains meals.');
}

final class UnavailableDiaryMealSlot extends ArgumentError {
  UnavailableDiaryMealSlot(String slotId)
    : super.value(slotId, 'type', 'Unavailable meal slot');
}

class MealWithItems {
  final Meal meal;
  final List<MealItem> items;
  final Map<int, Food> foodsById;

  /// Opaque database owner key used to validate owner-scoped food evidence.
  final String? ownerKey;

  const MealWithItems({
    required this.meal,
    required this.items,
    this.foodsById = const {},
    this.ownerKey,
  });
}

/// Receipt for the items inserted by one confirmed copy from My Meals.
final class HistoricalMealCopyReceipt {
  HistoricalMealCopyReceipt._(
    this._repository,
    Iterable<DateTime> dates,
    Iterable<MealItem> items,
  ) : dates = List.unmodifiable(dates),
      _items = List.unmodifiable(items);

  static const maximumDates = 30;

  final List<DateTime> dates;
  final MealRepository _repository;
  final List<MealItem> _items;
  Future<void>? _undo;
}

class UsualMealCandidate {
  const UsualMealCandidate({required this.source, required this.occurrences});

  final MealWithItems source;
  final int occurrences;
}
