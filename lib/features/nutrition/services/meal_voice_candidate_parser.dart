part of 'meal_voice_candidate.dart';

abstract final class MealVoiceCandidateParser {
  static const maxPhraseLength = 240;

  static final _quantityPattern = RegExp(
    '^\\s*($_negativeQuantity?(?:(?:$_digits\\s+)?$_digits\\s*[/⁄]\\s*$_digits|'
    '(?:$_digits\\s*)?[${_fractions.keys.join()}]|$_digits(?:[.,٫]$_digits)?))\\s*'
    r'(g|kg|mg|ml|l|oz|lb|cups?|tsp|tbsp|جرام|غرام|كوب|مل|لتر|كغ|جم|غ|رطل|أونصة|tasse|tazas?|bardak)'
    r'(?=\s|$)\s*(?:of\s+|من\s+|de\s+)?(.*)$',
    caseSensitive: false,
    unicode: true,
  );

  static final _reviewSeparator = RegExp(
    r'\s+(?:and\s+|و\s*)|(?<![0-9٠-٩۰-۹])[,،؛;]\s*',
    caseSensitive: false,
    unicode: true,
  );

  static final _possibleFoodList = RegExp(
    r'[,،؛]|\s+(?:and|with|plus|then|مع|و\S*)(?=\s|$)',
    caseSensitive: false,
  );

  static final _fractionalPiecePattern = RegExp(
    r'^(ربع|نصف|نص|half|½)\s+(?:a\s+)?'
    r'((?:رغيف|loaf|موزة|banana)(?=\s|$).*)$',
    caseSensitive: false,
    unicode: true,
  );

  static const _drinkQualifier =
      r'(?:ب(?:ال)?(?:سكر|حليب|لبن|نعناع)|(?:من دون|بدون|بلا)\s+سكر|'
      r'سادة|ساده|محلى|محلّى|غير\s+محلى)';
  static final _coordinatedDrinkPattern = RegExp(
    r'^(?:(?:شربت|طلبت|أخذت|اخذت)\s+)?(شايين|شايان|قهوتين|قهوتان)'
    r'(?:\s*[:،,]\s*|\s+)(?:واحد|واحدة|[1١۱])\s+'
    '($_drinkQualifier)'
    r'(?:\s+و\s*|\s*[,،؛;]\s*(?:و\s*)?)(?:واحد|واحدة|[1١۱])\s+'
    '($_drinkQualifier)'
    r'$',
    unicode: true,
  );
  static final _trailingArabicPunctuation = RegExp(r'[\s.,،;؛!?؟:]+$');

  static final _dualPiecePattern = RegExp(
    r'^(بيضتين|بيضتان|تمرتين|تمرتان)(?:\s+(.+))?$',
  );

  static final _singularScoopPattern = RegExp(
    r'^(?:(?:one|واحد|[1١۱])\s+)?(?:scoop|سكوب)\s+(?:of\s+|من\s+)?(.+)$',
    caseSensitive: false,
    unicode: true,
  );
  static final _wheyWord = RegExp(r'(^|\s)واي(?=\s|$)');
  static const _householdUnits =
      'كاسة|كوباية|كأس|كاس|كوب|فنجان|حبة|قطعة|سندويشة|ساندويشة|ساندويش|سندويش';
  static final _householdPattern = RegExp(
    '^($_householdUnits)'
    r'\s+(.+)$',
  );
  static const _arabicCaseEnding = r'[\u064B-\u0652]*ا?[\u064B-\u0652]*';
  static final _householdAndHalf = RegExp(
    '^($_householdUnits)$_arabicCaseEnding'
    r'\s*و[\u064B-\u0652]*\s*ن[\u064B-\u0652]*ص(?:[\u064B-\u0652]*ف)?'
    '$_arabicCaseEnding'
    r'(?=[\s.,،؛;!?؟:]|$)',
    unicode: true,
  );
  static final _leadingArabicOf = RegExp(r'^من(?=\s|$)\s*');
  static final _leadingArabicSeparator = RegExp(r'^(?:مع|و)(?=\s|$)|^[,،؛;]');

  static String? _compoundHouseholdFood(String clause, Match amount) {
    final remainder = clause.substring(amount.end).trim();
    final linked = _leadingArabicOf.hasMatch(remainder);
    final food = remainder
        .replaceFirst(_leadingArabicOf, '')
        .replaceFirst(_trailingArabicPunctuation, '');
    if (food.isEmpty ||
        _leadingArabicSeparator.hasMatch(food) ||
        (!linked && _fractionalPiecePattern.hasMatch('نص $food'))) {
      return null;
    }
    return food;
  }

  static bool _insideHouseholdAmount(
    String phrase,
    int clauseStart,
    int separatorEnd,
  ) {
    final clause = phrase.substring(clauseStart);
    final amount = _householdAndHalf.firstMatch(clause);
    return amount != null &&
        separatorEnd - clauseStart < amount.end &&
        _compoundHouseholdFood(clause, amount) != null;
  }

  static bool _startsHouseholdAmount(String clause) =>
      _householdPattern.hasMatch(clause) || _householdAndHalf.hasMatch(clause);

  // These phrases declare a count or household serving. They still need
  // explicit catalog selection, and a cup carries no assumed gram value.
  static MealVoiceReviewItem? _asHouseholdReviewItem(String clause) {
    final fraction = _fractionalPiecePattern.firstMatch(clause);
    final dual = _dualPiecePattern.firstMatch(clause);
    final compound = _householdAndHalf.firstMatch(clause);
    final household = compound ?? _householdPattern.firstMatch(clause);
    final scoop = _singularScoopPattern.firstMatch(clause);
    final String query;
    final double amount;
    final String unit;
    if (scoop != null) {
      query = scoop.group(1)!;
      amount = 1;
      unit = 'scoop';
    } else if (fraction != null) {
      query = fraction.group(2)!;
      amount = switch (fraction.group(1)!.toLowerCase()) {
        'ربع' => .25,
        _ => .5,
      };
      unit = 'piece';
    } else if (dual != null) {
      final noun = dual.group(1)!.startsWith('بيض') ? 'بيضة' : 'تمرة';
      final detail = dual.group(2);
      query = detail == null ? noun : '$noun $detail';
      amount = 2;
      unit = 'piece';
    } else if (household != null) {
      final noun = household.group(1)!;
      final detail = compound == null
          ? household.group(2)
          : _compoundHouseholdFood(clause, compound);
      if (detail == null) return null;
      (query, unit) = switch (noun) {
        'كاسة' || 'كوباية' || 'كأس' || 'كاس' || 'كوب' => (detail, 'cup'),
        // A finjan is its own declared serving, not a standard cup.
        'فنجان' => (detail, 'فنجان'),
        'حبة' || 'قطعة' => (detail, 'piece'),
        _ => (compound == null ? clause : '$noun $detail', 'piece'),
      };
      amount = compound == null ? 1 : 1.5;
    } else {
      return null;
    }
    final listCheck = scoop == null
        ? query
        : query.replaceAll(_wheyWord, ' whey');
    if (_possibleFoodList.hasMatch(listCheck)) return null;
    return MealVoiceReviewItem(foodQuery: query, amount: amount, unit: unit);
  }

  static List<MealVoiceReviewItem> _reviewItems(String phrase) {
    final starts = <int>[0];
    final ends = <int>[];
    for (final separator in _reviewSeparator.allMatches(phrase)) {
      if (_insideHouseholdAmount(phrase, starts.last, separator.end)) continue;
      // A conjunction alone cannot start a review row.
      final next = phrase.substring(separator.end);
      if (!_quantityPattern.hasMatch(next) &&
          !_fractionalPiecePattern.hasMatch(next) &&
          !_dualPiecePattern.hasMatch(next) &&
          !_startsHouseholdAmount(next) &&
          !_singularScoopPattern.hasMatch(next)) {
        continue;
      }
      ends.add(separator.start);
      starts.add(separator.end);
    }
    if (ends.isEmpty || ends.length > 5) return const [];
    ends.add(phrase.length);
    final items = <MealVoiceReviewItem>[];
    for (var i = 0; i < starts.length; i++) {
      final clause = phrase.substring(starts[i], ends[i]).trim();
      if (_asHouseholdReviewItem(clause) case final MealVoiceReviewItem item) {
        items.add(item);
        continue;
      }
      final match = _quantityPattern.firstMatch(clause);
      final query = match?.group(3)?.trim();
      if (match == null ||
          query == null ||
          query.isEmpty ||
          _possibleFoodList.hasMatch(query)) {
        return const [];
      }
      final portion = _asReviewItem(match, query);
      if (portion == null) return const [];
      items.add(portion);
    }
    return List.unmodifiable(items);
  }

  static final _pendingArabicSeparator = RegExp(
    r'\s+(?:مع\s+|و\s*)|(?<![0-9٠-٩۰-۹])[,،؛;]\s*',
    unicode: true,
  );
  static final _attachedDietaryQualifier = RegExp(
    r'^(?:بدون|بلا|من دون|قليل الدسم|خالي الدسم|خال من)(?=\s|$)',
    unicode: true,
  );
  static final _pendingTwoPieces = RegExp(r'^(?:حبتين|حبتان)\s+(.+)$');
  static final _pendingPortionWithoutUnit = RegExp(r'^(ملعقة|معلقة)\s+(.+)$');
  static final _numericSuffix = RegExp(r'^(.+?)\s+([0-9٠-٩۰-۹].*)$');

  // An attached waw is ambiguous: it can be a conjunction or the first
  // letter in a word. Prefer keeping the expression intact unless what follows
  // resembles a familiar food phrase or an explicit quantity.
  static final _attachedFoodStart = RegExp(
    r'^(?:ال)?(?:عدس|قهوة|عيش|عسل|جبنة|جبن|أرز|رز|خبز|لبنة|لبنه|لبن|حليب|'
    r'بيض|تمر|دجاج|سمك|فول|حمص|طعمية|خيار|بامية|باميه|شوفان|ورق\s+عنب)(?=\s|$)',
    unicode: true,
  );

  static bool _startsArabicMealClause(String text) =>
      _attachedFoodStart.hasMatch(text) ||
      _quantityPattern.hasMatch(text) ||
      _fractionalPiecePattern.hasMatch(text) ||
      _dualPiecePattern.hasMatch(text) ||
      _startsHouseholdAmount(text) ||
      _singularScoopPattern.hasMatch(text) ||
      _pendingTwoPieces.hasMatch(text);

  static List<MealVoiceReviewItem> _pendingArabicReview(String phrase) {
    final clauses = <String>[];
    var start = 0;
    for (final match in _pendingArabicSeparator.allMatches(phrase)) {
      if (_insideHouseholdAmount(phrase, start, match.end)) continue;
      final separator = match.group(0)!;
      var next = phrase.substring(match.end);
      var nextStart = match.end;
      if (',،؛;'.contains(separator[0]) && next.startsWith('و')) {
        final afterWaw = next.substring(1);
        final label = afterWaw.trimLeft();
        if (label.length != afterWaw.length || _startsArabicMealClause(label)) {
          nextStart += next.length - label.length;
          next = label;
        }
      }
      if (next.isEmpty || _attachedDietaryQualifier.hasMatch(next)) continue;
      if (separator.trimLeft() == 'و' && !_startsArabicMealClause(next)) {
        continue;
      }
      final clause = phrase.substring(start, match.start).trim();
      if (clause.isEmpty) return const [];
      clauses.add(clause);
      start = nextStart;
    }
    if (clauses.isEmpty || clauses.length >= 6) return const [];
    clauses.add(phrase.substring(start).trim());
    return List.unmodifiable(clauses.map(_pendingArabicClause));
  }

  static MealVoiceReviewItem _pendingArabicClause(String clause) {
    if (amountOnlyReviewItem(clause) case final portion?) return portion;
    final explicit = _asHouseholdReviewItem(clause);
    if (explicit != null) return explicit;
    final matches = _quantityPattern.firstMatch(clause);
    if (matches != null && matches.group(3)!.trim().isNotEmpty) {
      final query = matches.group(3)!.trim();
      final declared =
          _asReviewItem(matches, query) ??
          _asNonpositiveReviewItem(matches, query);
      if (declared != null) return declared;
    }
    final tail = _numericSuffix.firstMatch(clause);
    if (tail != null) {
      final suffix = _quantityPattern.firstMatch(tail.group(2)!);
      if (suffix != null && suffix.group(3)!.isEmpty) {
        final declared = _asReviewItem(suffix, tail.group(1)!.trim());
        if (declared != null) return declared;
      }
    }
    final twoPieces = _pendingTwoPieces.firstMatch(clause);
    if (twoPieces != null) {
      return MealVoiceReviewItem(
        foodQuery: twoPieces.group(1)!,
        amount: 2,
        unit: 'piece',
      );
    }
    final unresolved = _pendingPortionWithoutUnit.firstMatch(clause);
    return MealVoiceReviewItem.unresolved(
      foodQuery: unresolved?.group(2) ?? clause,
      spokenPortion: unresolved?.group(1),
    );
  }

  static List<MealVoiceReviewItem> _coordinatedArabicDrinks(String phrase) {
    final match = _coordinatedDrinkPattern.firstMatch(phrase);
    if (match == null) return const [];
    // Keep each count separate. The picker establishes its serving basis.
    final drink = match.group(1)!.startsWith('شاي') ? 'شاي' : 'قهوة';
    return List.unmodifiable([
      for (final group in [2, 3])
        MealVoiceReviewItem(
          foodQuery: '$drink ${match.group(group)!}',
          amount: 1,
          unit: 'serving',
        ),
    ]);
  }

  static MealVoiceCandidate parse({
    required String transcript,
    required String localeId,
    String? recognizerTranscript,
  }) {
    final cleaned = transcript.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) throw const FormatException('voice_no_match');
    if (cleaned.length > maxPhraseLength) {
      throw const FormatException('voice_too_long');
    }
    if (amountOnlyReviewItem(cleaned) case final portion?) {
      return MealVoiceCandidate(
        originalTranscript: transcript,
        editableText: cleaned,
        foodQuery: '',
        localeId: localeId,
        quantity: portion.amount,
        unit: portion.unit,
        reviewItems: [portion],
        recognizerTranscript: recognizerTranscript,
      );
    }
    final isArabic = localeId.split(RegExp('[-_]')).first.toLowerCase() == 'ar';
    final arabicPhrase = isArabic
        ? cleaned.replaceFirst(_trailingArabicPunctuation, '')
        : cleaned;
    final drinks = isArabic
        ? _coordinatedArabicDrinks(arabicPhrase)
        : const <MealVoiceReviewItem>[];
    final reviewItems = drinks.isEmpty ? _reviewItems(cleaned) : drinks;
    if (reviewItems.isNotEmpty) {
      return MealVoiceCandidate(
        originalTranscript: transcript,
        editableText: cleaned,
        foodQuery: cleaned,
        localeId: localeId,
        reviewItems: reviewItems,
        recognizerTranscript: recognizerTranscript,
      );
    }
    if (isArabic) {
      final pending = _pendingArabicReview(arabicPhrase);
      if (pending.isNotEmpty) {
        return MealVoiceCandidate(
          originalTranscript: transcript,
          editableText: cleaned,
          foodQuery: cleaned,
          localeId: localeId,
          pendingReviewItems: pending,
          recognizerTranscript: recognizerTranscript,
        );
      }
    }
    final match = _quantityPattern.firstMatch(cleaned);
    final matchedQuery = match?.group(3)?.trim();
    // A single quantity cannot safely be carried into an unparsed food list.
    final multipleFoods =
        matchedQuery != null && _possibleFoodList.hasMatch(matchedQuery);
    final quantity = match == null || multipleFoods
        ? null
        : _parseQuantity(match.group(1)!);
    final query = multipleFoods || quantity == null ? cleaned : matchedQuery!;
    if (query.isEmpty) throw const FormatException('voice_no_food_name');
    final portion = match == null
        ? _asHouseholdReviewItem(cleaned)
        : quantity != null &&
              !multipleFoods &&
              (quantity <= 0 ||
                  MealVoiceReviewItem.declaredVolumeUnit(match.group(2)!) !=
                      null)
        ? _asReviewItem(match, query) ?? _asNonpositiveReviewItem(match, query)
        : null;
    return MealVoiceCandidate(
      originalTranscript: transcript,
      editableText: cleaned,
      foodQuery: query,
      localeId: localeId,
      quantity: quantity,
      unit: quantity == null ? null : match?.group(2)?.toLowerCase(),
      reviewItems: portion == null ? const [] : [portion],
      recognizerTranscript: recognizerTranscript,
    );
  }

  static final _typedFoodSeparator = RegExp(
    r'\s*(?:\r?\n|[؛;]|(?<![0-9٠-٩۰-۹])[,،]|[,،](?![0-9٠-٩۰-۹]))\s*'
    r'|\s+(?:and|with|plus|و|مع)\s+',
    caseSensitive: false,
    unicode: true,
  );
  static final _unspecifiedTypedServing = RegExp(
    '^($_digits\\s+[^\\s]+)\\s+(?:of|من)\\s+(.+)\$',
    caseSensitive: false,
    unicode: true,
  );

  /// The user chose meal review, so even an unquantified single food needs an
  /// explicit match and a portion. The regular catalog never calls this.
  static MealVoiceCandidate parseTyped({
    required String phrase,
    required String localeId,
  }) {
    final candidate = parse(transcript: phrase, localeId: localeId);
    if (candidate.hasMealReview && !phrase.contains('\n')) return candidate;

    final text = phrase.trim();
    final clauses = <String>[];
    var start = 0;
    for (final separator in _typedFoodSeparator.allMatches(text)) {
      if (!separator.group(0)!.contains('\n') &&
          _insideHouseholdAmount(text, start, separator.end)) {
        continue;
      }
      clauses.add(text.substring(start, separator.start));
      start = separator.end;
    }
    clauses.add(text.substring(start));
    final pending = <MealVoiceReviewItem>[
      if (clauses.length > 1 && clauses.every((clause) => clause.isNotEmpty))
        for (final clause in clauses) _typedClause(clause.trim()),
    ];
    if (pending.isEmpty) {
      pending.addAll(_pendingArabicReview(candidate.editableText));
    }

    return MealVoiceCandidate(
      originalTranscript: candidate.originalTranscript,
      editableText: candidate.editableText,
      foodQuery: candidate.foodQuery,
      localeId: candidate.localeId,
      reviewItems: pending.isEmpty
          ? [_typedClause(candidate.editableText)]
          : [],
      pendingReviewItems: pending,
    );
  }

  static MealVoiceReviewItem _typedClause(String clause) {
    if (amountOnlyReviewItem(clause) case final portion?) return portion;
    final item = _pendingArabicClause(clause);
    if (item.spokenPortion != null || item.unit != null) return item;
    if (_unspecifiedTypedServing.firstMatch(clause) case final match?) {
      return MealVoiceReviewItem.unresolved(
        foodQuery: match.group(2)!,
        spokenPortion: match.group(1)!,
      );
    }
    final explicit = _quantityPattern.firstMatch(clause);
    final query = explicit?.group(3)?.trim();
    if (query != null &&
        query.isNotEmpty &&
        !_possibleFoodList.hasMatch(query)) {
      return MealVoiceReviewItem.unresolved(
        foodQuery: query,
        spokenPortion: '${explicit!.group(1)} ${explicit.group(2)}',
      );
    }
    return item;
  }

  static final _plainAmountDigits = RegExp('^$_digits\$');
  static final _unfinishedAmountFraction = RegExp('^$_digits\\s*[/⁄]\\s*\$');
  static final _amountWithPossibleUnit = RegExp(
    '^((?:$_digits\\s+)?$_digits\\s*[/⁄]\\s*$_digits|'
    '(?:$_digits\\s*)?[${_fractions.keys.join()}]|'
    '$_digits(?:[.,٫](?:$_digits)?)?)(.*)\$',
  );
  static final _amountSpoon = RegExp(
    r'^(ملعقة|معلقة|ملعقتان|ملعقتين|معلقتان|معلقتين)'
    r'(?:\s+(شاي|صغيرة|صغيره|كبيرة|كبيره))?$',
  );
  static final _amountDiacritics = RegExp(r'[\u064B-\u065F\u0670]');
  static final _amountSpaces = RegExp(r'\s+');
  static final _endOfAmount = RegExp(
    r'[،؛!?؟:]+$|(?<=\p{L})\.+$',
    unicode: true,
  );
  static const _amountWords = <String, double>{
    'ربع': .25,
    'نصف': .5,
    'نص': .5,
    'half': .5,
    'quarter': .25,
    'واحد': 1,
    'واحدة': 1,
    'اثنين': 2,
    'اثنتين': 2,
    'one': 1,
    'two': 2,
    'three': 3,
  };
  static final _wordAmountWithPossibleUnit = RegExp(
    '^(${_amountWords.keys.join('|')})(?:\\s+(.+))?\$',
  );

  /// A quantity fragment is review data. Its empty query asks the picker for
  /// an explicit food name and prevents amount text from reaching the catalog.
  /// A complete food label and a validated GTIN remain ordinary search input.
  static MealVoiceReviewItem? amountOnlyReviewItem(String input) {
    final original = input.trim();
    if (original.isEmpty || original.length > maxPhraseLength) return null;
    final text = original
        .toLowerCase()
        .replaceAll(_amountDiacritics, '')
        .replaceAll(_amountSpaces, ' ')
        .replaceFirst(_endOfAmount, '')
        .trimRight();
    if (_plainAmountDigits.hasMatch(text) &&
        BarcodeIdentity.parse(text).isValid) {
      return null;
    }

    MealVoiceReviewItem fragment(double? amount, String? unit) =>
        MealVoiceReviewItem(
          foodQuery: '',
          amount:
              amount != null &&
                  amount.isFinite &&
                  amount > 0 &&
                  amount <= 100000
              ? amount
              : null,
          unit: unit,
          spokenPortion: original,
        );

    if (_amountSpoon.firstMatch(text) case final match?) {
      final unit = switch (match.group(2)) {
        'شاي' || 'صغيرة' || 'صغيره' => 'tsp',
        'كبيرة' || 'كبيره' => 'tbsp',
        _ => null,
      };
      final noun = match.group(1)!;
      final amount = noun == 'ملعقة' || noun == 'معلقة' ? 1.0 : 2.0;
      return fragment(amount, unit);
    }

    if (_unfinishedAmountFraction.hasMatch(text)) return fragment(null, null);
    final numeric = _amountWithPossibleUnit.firstMatch(text);
    final tokenMatch = numeric ?? _wordAmountWithPossibleUnit.firstMatch(text);
    if (tokenMatch != null) {
      final token = tokenMatch.group(1)!;
      final tail = tokenMatch.group(2) ?? '';
      final suffix = tail.trim();
      final amount = numeric != null
          ? _parseQuantity(token)
          : _amountWords[token];
      if (suffix.isEmpty) {
        if (numeric == null && const {'one', 'two', 'three'}.contains(token)) {
          return null;
        }
        return fragment(amount, null);
      }
      final unit = _isolatedAmountUnit(suffix);
      if (unit != null ||
          const {'mg', 'scoop', 'scoops', 'سكوب'}.contains(suffix) ||
          (numeric != null &&
              tail.startsWith(' ') &&
              const {'k', 'm', 'ك', 'كغرا'}.contains(suffix))) {
        return fragment(amount, unit);
      }
      return null;
    }
    final unit = _isolatedAmountUnit(text);
    return unit != null && text.length > 1 ? fragment(null, unit) : null;
  }

  static String? _isolatedAmountUnit(String suffix) {
    final unit = suffix.endsWith('.')
        ? suffix.substring(0, suffix.length - 1)
        : suffix;
    final mass = FoodUnitEngine.tryParse(unit);
    return switch (mass) {
      FoodMassUnit.gram => 'g',
      FoodMassUnit.kilogram => 'kg',
      FoodMassUnit.ounce => 'oz',
      FoodMassUnit.pound => 'lb',
      null =>
        MealVoiceReviewItem.declaredVolumeUnit(unit) ??
            switch (unit) {
              'piece' || 'pieces' || 'قطعة' || 'حبة' => 'piece',
              'serving' || 'servings' => 'serving',
              _ => null,
            },
    };
  }

  static MealVoiceReviewItem? _asReviewItem(RegExpMatch match, String query) {
    final amount = _parseQuantity(match.group(1)!);
    final unit = match.group(2)!.toLowerCase();
    if (amount == null || amount <= 0 || amount > 100000) return null;
    if (MealVoiceReviewItem.declaredVolumeUnit(unit) case final String volume) {
      return MealVoiceReviewItem(
        foodQuery: query,
        amount: amount,
        unit: volume,
      );
    }
    final portion = MealVoiceCandidate(
      originalTranscript: match.input,
      editableText: match.input,
      foodQuery: query,
      localeId: '',
      quantity: amount,
      unit: unit,
    ).massPortion;
    if (portion == null) return null;
    return MealVoiceReviewItem(
      foodQuery: query,
      amount: portion.amount,
      unit: portion.unit,
    );
  }

  static MealVoiceReviewItem? _asNonpositiveReviewItem(
    RegExpMatch match,
    String query,
  ) {
    final amount = _parseQuantity(match.group(1)!);
    if (amount == null || amount > 0) return null;
    final unit = match.group(2)!.toLowerCase();
    final declaredUnit = _isolatedAmountUnit(unit);
    return MealVoiceReviewItem(
      foodQuery: query,
      amount: amount,
      unit: declaredUnit,
      spokenPortion: declaredUnit == null ? '${match.group(1)} $unit' : null,
    );
  }
}
