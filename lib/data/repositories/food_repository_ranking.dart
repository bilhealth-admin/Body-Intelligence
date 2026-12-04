part of 'food_repository.dart';

enum FoodLogPopularSort { frequent, recent, alphabetical, reverseAlphabetical }

extension FoodRepositoryRanking on FoodRepository {
  /// Returns foods selected at least four times, ordered by actual usage.
  ///
  /// This is intentionally a separate browse contract for the standalone
  /// Food Log surface. The existing [search] method keeps its personalized
  /// empty-query behavior for the legacy Daily Log pages.
  Future<List<Food>> popularFoods({
    int minimumUseCount = 4,
    int limit = 30,
  }) async {
    if (limit <= 0) return const <Food>[];
    final foods = await getFoods();
    if (foods.isEmpty) return const <Food>[];

    final threshold = minimumUseCount < 1 ? 1 : minimumUseCount;
    final recentRows = await _database.select(_database.recentFoods).get();
    final recentsByFoodId = {for (final row in recentRows) row.foodId: row};
    final popular = foods
        .where((food) => (recentsByFoodId[food.id]?.useCount ?? 0) >= threshold)
        .toList();
    popular.sort((left, right) {
      final rightRecent = recentsByFoodId[right.id];
      final leftRecent = recentsByFoodId[left.id];
      final useCountOrder = (rightRecent?.useCount ?? 0).compareTo(
        leftRecent?.useCount ?? 0,
      );
      if (useCountOrder != 0) return useCountOrder;
      final lastUsedOrder =
          (rightRecent?.lastUsedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(
                leftRecent?.lastUsedAt ??
                    DateTime.fromMillisecondsSinceEpoch(0),
              );
      if (lastUsedOrder != 0) return lastUsedOrder;
      return left.name.toLowerCase().compareTo(right.name.toLowerCase());
    });
    return List<Food>.unmodifiable(popular.take(limit));
  }

  /// The Food Log browser keeps the same popularity threshold across scopes.
  /// A meal-filtered view uses only active, committed entries in that meal
  /// for membership, frequency and the most recent logging time.
  Stream<List<Food>> watchPopularFoods({
    required FoodLogPopularSort sort,
    String? mealType,
    String Function(Food)? displayName,
    int minimumUseCount = 4,
    int limit = 30,
  }) {
    if (limit <= 0) return Stream.value(const <Food>[]);
    final foods = _database.foods;
    final recents = _database.recentFoods;
    final meals = _database.meals;
    final items = _database.mealItems;
    final uses = mealType == null ? recents.useCount : items.id.count();
    final lastUsed = mealType == null
        ? recents.lastUsedAt
        : items.createdAt.max();
    final query =
        _database.select(foods).join([
            innerJoin(
              recents,
              recents.foodId.equalsExp(foods.id),
              useColumns: false,
            ),
            if (mealType != null) ...[
              innerJoin(
                items,
                items.foodId.equalsExp(foods.id),
                useColumns: false,
              ),
              innerJoin(
                meals,
                meals.id.equalsExp(items.mealId),
                useColumns: false,
              ),
            ],
          ])
          ..where(
            _discoverableFood(foods) &
                recents.useCount.isBiggerOrEqualValue(
                  minimumUseCount < 1 ? 1 : minimumUseCount,
                ),
          )
          ..addColumns([uses, lastUsed]);
    if (mealType != null) {
      query
        ..where(
          meals.type.equals(mealType) &
              meals.deletedAt.isNull() &
              items.deletedAt.isNull(),
        )
        ..groupBy([foods.id]);
    }
    return query.watch().map((rows) {
      final sorted = [
        for (final row in rows)
          (
            food: row.readTable(foods),
            count: row.read(uses)!,
            lastUsed: row.read(lastUsed)!,
          ),
      ];
      String label(Food food) =>
          FoodSearchNormalizer.normalize(displayName?.call(food) ?? food.name);
      sorted.sort((left, right) {
        final byCount = right.count.compareTo(left.count);
        final byTime = right.lastUsed.compareTo(left.lastUsed);
        final byName = label(left.food).compareTo(label(right.food));
        final result = switch (sort) {
          FoodLogPopularSort.frequent =>
            byCount != 0
                ? byCount
                : byTime != 0
                ? byTime
                : byName,
          FoodLogPopularSort.recent =>
            byTime != 0
                ? byTime
                : byCount != 0
                ? byCount
                : byName,
          FoodLogPopularSort.alphabetical => byName,
          FoodLogPopularSort.reverseAlphabetical => -byName,
        };
        return result == 0 ? left.food.id.compareTo(right.food.id) : result;
      });
      return List<Food>.unmodifiable(sorted.take(limit).map((row) => row.food));
    });
  }

  /// Uses SQLite to cheaply narrow ordinary ASCII searches before adapting
  /// and ranking rows in Dart. The full in-memory path remains the fallback
  /// for non-ASCII normalization and for queries without a literal candidate,
  /// preserving the multilingual/fuzzy search contract.
  Future<List<Food>> _searchCandidates(
    String query, {
    bool customOnly = false,
  }) async {
    final tokens = FoodSearchNormalizer.tokens(query);
    if (tokens.isEmpty ||
        tokens.any((token) => !RegExp(r'^[a-z0-9]+$').hasMatch(token))) {
      final all = await getFoods();
      return customOnly
          ? all.where((food) => food.isCustom).toList(growable: false)
          : all;
    }

    final statement = _database.select(_database.foods)
      ..where((row) {
        Expression<bool> matchesToken(String token) {
          final pattern = '%$token%';
          return row.name.like(pattern) |
              row.arabicName.like(pattern) |
              row.category.like(pattern) |
              row.keywords.like(pattern) |
              row.barcode.like(pattern);
        }

        var predicate = _discoverableFood(row);
        if (customOnly) predicate = predicate & row.isCustom.equals(true);
        for (final token in tokens) {
          predicate = predicate & matchesToken(token);
        }
        return predicate;
      });
    final candidates = await statement.get();
    if (candidates.isNotEmpty) return candidates;

    final all = await getFoods();
    return customOnly
        ? all.where((food) => food.isCustom).toList(growable: false)
        : all;
  }

  Future<List<Food>> _rankPersonalizedFoods(
    List<Food> foods, {
    required int limit,
  }) async {
    if (limit <= 0 || foods.isEmpty) return const <Food>[];

    final favoriteRows = await _database.select(_database.favorites).get();
    final recentRows = await _database.select(_database.recentFoods).get();
    final favoriteIds = favoriteRows.map((row) => row.foodId).toSet();
    final recentsByFoodId = {for (final row in recentRows) row.foodId: row};

    final ranked = List<Food>.of(foods);
    ranked.sort((left, right) {
      final favoriteOrder = (favoriteIds.contains(right.id) ? 1 : 0).compareTo(
        favoriteIds.contains(left.id) ? 1 : 0,
      );
      if (favoriteOrder != 0) return favoriteOrder;

      final leftRecent = recentsByFoodId[left.id];
      final rightRecent = recentsByFoodId[right.id];
      final useCountOrder = (rightRecent?.useCount ?? 0).compareTo(
        leftRecent?.useCount ?? 0,
      );
      if (useCountOrder != 0) return useCountOrder;

      final lastUsedOrder =
          (rightRecent?.lastUsedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(
                leftRecent?.lastUsedAt ??
                    DateTime.fromMillisecondsSinceEpoch(0),
              );
      if (lastUsedOrder != 0) return lastUsedOrder;

      return left.name.toLowerCase().compareTo(right.name.toLowerCase());
    });

    return List<Food>.unmodifiable(ranked.take(limit));
  }
}
