part of 'meal_repository.dart';

extension FirstFoodLegacyDiary on MealRepository {
  /// An imported older diary is not a new first meal. Include soft-deleted
  /// history and never replace an existing ready/done milestone.
  Future<String?> prepareFirstFoodMilestone({
    required bool Function() isCurrent,
  }) => _database.transaction(() async {
    if (!isCurrent()) return null;
    final preferences = PreferencesRepository(_database);
    final marker = await preferences.get(firstMealCelebrationPreferenceKey);
    if (marker != null || !isCurrent()) return marker;
    final prior = await (_database.select(
      _database.mealItems,
    )..limit(1)).getSingleOrNull();
    if (prior == null || !isCurrent()) return null;
    final written = await preferences.mutateIfUnchanged(
      expected: const {firstMealCelebrationPreferenceKey: null},
      set: const {firstMealCelebrationPreferenceKey: 'done'},
      isCurrent: isCurrent,
    );
    return written
        ? 'done'
        : preferences.get(firstMealCelebrationPreferenceKey);
  });

  /// Snapshot the first-food milestone before inserting an item.
  /// A historical (even soft-deleted) item is not a new user's first meal.
  /// Must be called within the transaction that will persist that item.
  Future<bool?> _firstFoodMilestoneBeforeInsert() async {
    final preferences = PreferencesRepository(_database);
    if (await preferences.get(firstMealCelebrationPreferenceKey) != null) {
      return null;
    }
    final historicalItem = await (_database.select(
      _database.mealItems,
    )..limit(1)).getSingleOrNull();
    return historicalItem == null;
  }

  /// Mark only after a real item is persisted; the outer transaction makes
  /// item + milestone atomic across manual, recipe, and AI Coach writes.
  Future<void> _firstFoodMilestoneAfterInsert(bool? isFirstFood) async {
    if (isFirstFood == null) return;
    await PreferencesRepository(
      _database,
    ).set(firstMealCelebrationPreferenceKey, isFirstFood ? 'ready' : 'done');
  }
}
