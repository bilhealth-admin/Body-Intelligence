part of 'food_runtime_search_authority.dart';

extension _FoodRuntimeTextSearch on FoodRuntimeSearchAuthority {
  Future<List<Food>> _loadTrustedNetwork(
    String query, {
    required int limit,
    bool Function()? active,
  }) async {
    if (limit <= 0 || (active != null && !active())) return const <Food>[];
    final unified = await networkSearchResolver.search(
      query,
      limit: limit < 20 ? limit : 20,
    );
    final foods = <Food>[];
    // The trusted gateway may translate the full typed phrase to query USDA.
    // Retain its canonical ordering and names across writing systems.
    for (final food in unified) {
      if (active != null && !active()) return const <Food>[];
      foods.add(await _localRepository.materializeUnifiedFood(food));
      if (foods.length >= limit) break;
    }
    return foods;
  }

  Future<List<Food>> _loadCommunity(
    String query, {
    required int limit,
    bool Function()? active,
  }) async {
    final resolver = communitySearchResolver;
    if (resolver == null || limit <= 0 || (active != null && !active())) {
      return const <Food>[];
    }
    try {
      final unified = await resolver(query, limit: limit < 10 ? limit : 10);
      final foods = <Food>[];
      // The server is an acceleration source, not the search authority. A
      // stale RPC/cache must never inject unrelated foods into a typed query.
      for (final food in _rankUnifiedFoods(unified, query)) {
        if (active != null && !active()) return const <Food>[];
        foods.add(await _localRepository.materializeUnifiedFood(food));
      }
      return foods;
    } catch (_) {
      return const <Food>[];
    }
  }

  Future<List<Food>> _searchLocal(String query, {required int limit}) async {
    final expandedLimit = (limit * 5).clamp(limit, 250);
    final indexed = _rankLocalFoods(
      await _localRepository.search(query, limit: expandedLimit),
      query,
    ).take(limit).toList(growable: false);
    if (indexed.isNotEmpty || limit <= 0) return indexed;

    // A migrated/stale local search index must not make foods already used in
    // the diary disappear. This bounded scan is a recovery path and applies
    // the same strict token contract as catalog/community results.
    final all = await _localRepository.getFoods();
    return _rankLocalFoods(all, query).take(limit).toList(growable: false);
  }

  bool _isMultilingualQuery(String query) {
    final normalized = query.trim();
    return normalized.length >= 3 &&
        normalized.runes.any((rune) => rune > 0x7f);
  }

  List<Food> _mergeCommunity(
    Iterable<Food> primary,
    Iterable<Food> fallback,
    Iterable<Food> community, {
    required String query,
    required int limit,
    Iterable<Food> trusted = const <Food>[],
  }) {
    if (limit <= 0) return const <Food>[];
    final communityRows = community.toList(growable: false);
    final trustedRows = trusted.toList(growable: false);
    final reserve = communityRows.isEmpty ? 0 : (limit >= 10 ? 10 : 1);
    final nonCommunity = <Food>[];
    for (final candidate in <Food>[...primary, ...fallback]) {
      if (nonCommunity.any(
        (existing) => _sameFoodIdentity(existing, candidate),
      )) {
        continue;
      }
      nonCommunity.add(candidate);
    }
    final result = _rankLocalFoods(
      nonCommunity,
      query,
    ).take(limit - reserve).toList(growable: true);
    for (final candidate in trustedRows) {
      if (result.any((existing) => _sameFoodIdentity(existing, candidate))) {
        continue;
      }
      result.add(candidate);
      if (result.length >= limit - reserve) break;
    }
    for (final candidate in _rankLocalFoods(communityRows, query)) {
      if (result.any((existing) => _sameFoodIdentity(existing, candidate))) {
        continue;
      }
      result.add(candidate);
      if (result.length >= limit) break;
    }
    // Trusted results can own a translated query whose canonical USDA name no
    // longer matches the original script. All other rows still pass the local
    // matcher above; preserve the authenticated gateway rows when present.
    return trustedRows.isEmpty
        ? _rankLocalFoods(result, query).take(limit).toList(growable: false)
        : result.take(limit).toList(growable: false);
  }

  // Display labels and mass do not identify a catalogue record. Products
  // with the same label can represent different markets and recipes.
  bool _sameFoodIdentity(Food a, Food b) => a.uuid == b.uuid;

  bool _hasCompleteLocalCoreNutrition(Food food) =>
      const <FoodNutrient>[
        FoodNutrient.calories,
        FoodNutrient.protein,
        FoodNutrient.carbohydrates,
        FoodNutrient.fat,
      ].every(
        (nutrient) =>
            UnifiedFood.evidenceFromMask(food.nutrientEvidenceMask, nutrient),
      );

  bool _hasCompleteUnifiedCoreNutrition(UnifiedFood food) =>
      const <FoodNutrient>[
        FoodNutrient.calories,
        FoodNutrient.protein,
        FoodNutrient.carbohydrates,
        FoodNutrient.fat,
      ].every(food.hasEvidence);
}
