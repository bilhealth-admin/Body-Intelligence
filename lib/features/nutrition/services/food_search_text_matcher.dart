import 'food_rice_identity.dart';
import 'food_search_assistance.dart';
import 'food_search_normalizer.dart';

/// Ordered, boundary-safe text match used by every meal-search source.
///
/// A user can discover a food after every additional character. Once the
/// result set contains a whole-token match, [suppressIncompleteTokenPrefixes]
/// removes longer-token false positives. For example, `appl` still discovers
/// `Apple`, while `apple` keeps `Apple`/`Apples` and drops `Applebees`.
enum FoodSearchTextMatchTier {
  none,
  keywordOrContains,
  wordPrefix,
  primaryPhrasePrefix,
  exact,
}

enum FoodSearchTextField { primaryName, arabicName, category, keyword }

enum _RicePreparation { cooked, uncooked }

enum _MilkFat { low, whole }

class FoodSearchTextMatch {
  const FoodSearchTextMatch({
    this.tier = FoodSearchTextMatchTier.none,
    this.field,
    this.completesQueryTokens = false,
    this.usesIncompleteTokenPrefix = false,
    this.closesIncompleteTokenPrefixes = false,
  });

  final FoodSearchTextMatchTier tier;
  final FoodSearchTextField? field;
  final bool completesQueryTokens;
  final bool usesIncompleteTokenPrefix;
  final bool closesIncompleteTokenPrefixes;

  bool get matches => tier != FoodSearchTextMatchTier.none;

  int get rank => tier.index;
}

class FoodSearchTextMatcher {
  const FoodSearchTextMatcher();

  /// Suppresses semantic false positives only when this result set proves the
  /// query is already a complete token. This is intentionally data-driven;
  /// it works for foods absent from any authored lexicon (for example `pear`).
  /// One- and two-rune tokens never close the set, because source labels often
  /// contain articles or abbreviations such as `a` while the user is still
  /// entering a longer food name.
  List<T> suppressIncompleteTokenPrefixes<T>(
    Iterable<T> candidates,
    FoodSearchTextMatch Function(T candidate) matchOf,
  ) {
    final materialized = candidates.toList(growable: false);
    final hasCompleteMatch = materialized.any(
      (candidate) => matchOf(candidate).closesIncompleteTokenPrefixes,
    );
    if (!hasCompleteMatch) return materialized;
    return materialized
        .where((candidate) => !matchOf(candidate).usesIncompleteTokenPrefix)
        .toList(growable: false);
  }

  FoodSearchTextMatch match({
    required String query,
    required String primaryName,
    String? arabicName,
    String? category,
    Iterable<String> keywords = const <String>[],
    Iterable<String> queryVariants = const <String>[],
  }) {
    final normalizedQuery = FoodSearchNormalizer.normalize(query);
    final bareRiceQuery = FoodRiceIdentity.isBareName(normalizedQuery);
    final variants = <String>{
      normalizedQuery,
      if (bareRiceQuery) 'rice',
      ...FoodSearchAssistance.reviewedRiceProductAliases(normalizedQuery),
      ...queryVariants.map(FoodSearchNormalizer.normalize),
    }..removeWhere((value) => value.isEmpty);
    if (variants.isEmpty) return const FoodSearchTextMatch();

    final primary = FoodSearchNormalizer.normalize(primaryName);
    final normalizedArabic = FoodSearchNormalizer.normalize(arabicName ?? '');
    final rice = FoodRiceIdentity.fromNormalizedName(primary);
    final arabic =
        rice == FoodRiceIdentity.composite &&
            FoodRiceIdentity.fromNormalizedName(normalizedArabic) ==
                FoodRiceIdentity.grain
        ? ''
        : normalizedArabic;
    if (variants.any(_standaloneBananaQueries.contains) &&
        (_bananaPepperName.hasMatch(primary) ||
            _bananaPepperName.hasMatch(arabic))) {
      return const FoodSearchTextMatch();
    }
    final ricePreparation = _genericRicePreparation(variants);
    if (ricePreparation != null &&
        !_matchesRiceGrain(primary, arabic, ricePreparation)) {
      return const FoodSearchTextMatch();
    }
    final normalizedCategory = FoodSearchNormalizer.normalize(category ?? '');
    final normalizedKeywords = keywords
        .map(FoodSearchNormalizer.normalize)
        .where((value) => value.isNotEmpty)
        .toList(growable: false);

    var best = const FoodSearchTextMatch();
    for (final variant in variants) {
      best = _better(
        best,
        _matchNamedField(primary, variant, FoodSearchTextField.primaryName),
      );
      best = _better(
        best,
        _matchNamedField(arabic, variant, FoodSearchTextField.arabicName),
      );
      best = _better(
        best,
        _matchMetadataField(
          normalizedCategory,
          variant,
          FoodSearchTextField.category,
        ),
      );
      for (final keyword in normalizedKeywords) {
        best = _better(
          best,
          _matchMetadataField(keyword, variant, FoodSearchTextField.keyword),
        );
      }
    }
    final milkFat = variants.map(_milkFat).nonNulls.firstOrNull;
    if ((bareRiceQuery && rice == FoodRiceIdentity.grain) ||
        (ricePreparation != null &&
            _riceNames.contains(_tokens(primary).firstOrNull)) ||
        (milkFat != null && _isPrimaryMilk(primaryName, primary, milkFat))) {
      // A catalog label can state the exact identity in source order, such as
      // "Milk, whole, ..." or "Rice, brown, ..., cooked".
      return _better(
        best,
        const FoodSearchTextMatch(
          tier: FoodSearchTextMatchTier.exact,
          field: FoodSearchTextField.primaryName,
          completesQueryTokens: true,
          closesIncompleteTokenPrefixes: true,
        ),
      );
    }
    return best;
  }

  // Banana describes the variety of pepper, not the fruit.
  static const _standaloneBananaQueries = {
    'banana',
    'bananas',
    'م',
    'مو',
    'موز',
    'الموز',
  };
  static final _bananaPepperName = RegExp(
    r'^(?:peppers? banana|banana peppers?|فلفل (?:موز|الموز))(?: |$)',
  );

  static const _riceNames = {'rice', 'ارز', 'رز', 'الارز', 'الرز'};

  static const _riceDerivedForms = {
    'noodle',
    'noodles',
    'flour',
    'pasta',
    'bran',
    'cake',
    'cakes',
    'cracker',
    'crackers',
    'pudding',
    'puddings',
    'mix',
    'mixes',
    'starch',
    'syrup',
    'cereal',
    'beverage',
    'milk',
    'دقيق',
    'طحين',
    'شعيرية',
    'شعرية',
    'مكرونة',
    'معكرونة',
    'نشا',
    'حليب',
  };

  _RicePreparation? _genericRicePreparation(Set<String> variants) {
    for (final query in variants) {
      final tokens = _tokens(query);
      if (tokens.length != 2 || !tokens.contains('rice')) continue;
      final preparation = tokens[0] == 'rice' ? tokens[1] : tokens[0];
      switch (preparation) {
        case 'cooked':
          return _RicePreparation.cooked;
        case 'raw' || 'uncooked' || 'dry':
          return _RicePreparation.uncooked;
      }
    }
    return null;
  }

  bool _matchesRiceGrain(
    String primary,
    String arabic,
    _RicePreparation preparation,
  ) {
    // A prepared grain query is not a query for a flour, noodle or drink.
    // Product identity and preparation must come from the name, not metadata.
    final name = {..._tokens(primary), ..._tokens(arabic)};
    if (name.any(_riceDerivedForms.contains)) return false;
    if (!name.any(_riceNames.contains)) return false;
    final cooked = name.any(
      const {'cooked', 'مطبوخ', 'مطهو', 'المطبوخ', 'المطهو'}.contains,
    );
    final uncooked = name.any(
      const {
        'raw',
        'uncooked',
        'dry',
        'جاف',
        'الجاف',
        'ني',
        'نيء',
        'نيئ',
      }.contains,
    );
    return switch (preparation) {
      _RicePreparation.cooked => cooked && !uncooked,
      _RicePreparation.uncooked => uncooked && !cooked,
    };
  }

  _MilkFat? _milkFat(String normalized) => switch (normalized) {
    'low fat milk' ||
    'milk low fat' ||
    'lowfat milk' ||
    'milk lowfat' ||
    'حليب قليل الدسم' ||
    'الحليب قليل الدسم' => _MilkFat.low,
    'whole milk' ||
    'milk whole' ||
    'full fat milk' ||
    'milk full fat' ||
    'حليب كامل الدسم' ||
    'الحليب كامل الدسم' => _MilkFat.whole,
    _ => null,
  };

  bool _isPrimaryMilk(String title, String normalized, _MilkFat fat) {
    final head = FoodSearchNormalizer.normalize(title.split(',').first);
    if (_milkFat(head) == fat) return true;
    if (head != 'milk') return false;
    final qualifier = switch (fat) {
      _MilkFat.low => const ['milk lowfat', 'milk low fat'],
      _MilkFat.whole => const ['milk whole', 'milk full fat'],
    };
    return qualifier.any(
      (phrase) => normalized == phrase || normalized.startsWith('$phrase '),
    );
  }

  FoodSearchTextMatch _matchNamedField(
    String candidate,
    String query,
    FoodSearchTextField field,
  ) {
    if (candidate.isEmpty) return const FoodSearchTextMatch();
    if (candidate == query) {
      return FoodSearchTextMatch(
        tier: FoodSearchTextMatchTier.exact,
        field: field,
        completesQueryTokens: true,
        closesIncompleteTokenPrefixes: true,
      );
    }

    final candidateTokens = _tokens(candidate);
    final queryTokens = _tokens(query);
    if (candidateTokens.isEmpty || queryTokens.isEmpty) {
      return const FoodSearchTextMatch();
    }

    if (_matchesPhrasePrefix(candidateTokens, queryTokens)) {
      final usesIncompletePrefix = _phraseUsesIncrementalPrefix(
        candidateTokens,
        queryTokens,
      );
      return FoodSearchTextMatch(
        tier: FoodSearchTextMatchTier.primaryPhrasePrefix,
        field: field,
        completesQueryTokens: !usesIncompletePrefix,
        usesIncompleteTokenPrefix: usesIncompletePrefix,
        closesIncompleteTokenPrefixes:
            !usesIncompletePrefix && _hasSemanticQueryTokens(queryTokens),
      );
    }

    var usedIncrementalPrefix = false;
    final unmatched = candidateTokens.toList(growable: true);
    for (final queryToken in queryTokens) {
      final index = unmatched.indexWhere(
        (candidateToken) => _matchesWholeToken(candidateToken, queryToken),
      );
      if (index >= 0) {
        unmatched.removeAt(index);
        continue;
      }
      final prefixIndex = unmatched.indexWhere(
        (candidateToken) =>
            _matchesIncrementalPrefix(candidateToken, queryToken),
      );
      if (prefixIndex < 0) return const FoodSearchTextMatch();
      usedIncrementalPrefix = true;
      unmatched.removeAt(prefixIndex);
    }

    return FoodSearchTextMatch(
      tier: usedIncrementalPrefix
          ? FoodSearchTextMatchTier.wordPrefix
          : FoodSearchTextMatchTier.keywordOrContains,
      field: field,
      completesQueryTokens: !usedIncrementalPrefix,
      usesIncompleteTokenPrefix: usedIncrementalPrefix,
      closesIncompleteTokenPrefixes:
          !usedIncrementalPrefix && _hasSemanticQueryTokens(queryTokens),
    );
  }

  FoodSearchTextMatch _matchMetadataField(
    String candidate,
    String query,
    FoodSearchTextField field,
  ) {
    if (candidate.isEmpty) return const FoodSearchTextMatch();
    final candidateTokens = _tokens(candidate);
    final queryTokens = _tokens(query);
    if (candidateTokens.isEmpty || queryTokens.isEmpty) {
      return const FoodSearchTextMatch();
    }
    var usedIncrementalPrefix = false;
    final matches = queryTokens.every((queryToken) {
      if (candidateTokens.any(
        (candidateToken) => _matchesWholeToken(candidateToken, queryToken),
      )) {
        return true;
      }
      final prefixMatch = candidateTokens.any(
        (candidateToken) =>
            _matchesIncrementalPrefix(candidateToken, queryToken),
      );
      usedIncrementalPrefix = usedIncrementalPrefix || prefixMatch;
      return prefixMatch;
    });
    return matches
        ? FoodSearchTextMatch(
            tier: FoodSearchTextMatchTier.keywordOrContains,
            field: field,
            completesQueryTokens: !usedIncrementalPrefix,
            usesIncompleteTokenPrefix: usedIncrementalPrefix,
          )
        : const FoodSearchTextMatch();
  }

  bool _matchesPhrasePrefix(
    List<String> candidateTokens,
    List<String> queryTokens,
  ) {
    if (candidateTokens.length < queryTokens.length) return false;
    for (var index = 0; index < queryTokens.length; index++) {
      final candidate = candidateTokens[index];
      final query = queryTokens[index];
      final isLast = index == queryTokens.length - 1;
      if (_matchesWholeToken(candidate, query)) continue;
      if (isLast && _matchesIncrementalPrefix(candidate, query)) continue;
      return false;
    }
    return true;
  }

  bool _phraseUsesIncrementalPrefix(
    List<String> candidateTokens,
    List<String> queryTokens,
  ) {
    for (var index = 0; index < queryTokens.length; index++) {
      if (!_matchesWholeToken(candidateTokens[index], queryTokens[index])) {
        return true;
      }
    }
    return false;
  }

  bool _matchesWholeToken(String candidate, String query) =>
      candidate == query || candidate == '${query}s';

  bool _matchesIncrementalPrefix(String candidate, String query) {
    return candidate != query && candidate.startsWith(query);
  }

  bool _hasSemanticQueryTokens(List<String> queryTokens) =>
      queryTokens.every((token) => token.runes.length >= 3);

  List<String> _tokens(String value) => value
      .split(' ')
      .where((token) => token.isNotEmpty)
      .toList(growable: false);

  FoodSearchTextMatch _better(
    FoodSearchTextMatch current,
    FoodSearchTextMatch candidate,
  ) {
    if (candidate.rank != current.rank) {
      return candidate.rank > current.rank ? candidate : current;
    }
    if (candidate.completesQueryTokens != current.completesQueryTokens) {
      return candidate.completesQueryTokens ? candidate : current;
    }
    if (candidate.closesIncompleteTokenPrefixes !=
        current.closesIncompleteTokenPrefixes) {
      return candidate.closesIncompleteTokenPrefixes ? candidate : current;
    }
    return current;
  }
}
