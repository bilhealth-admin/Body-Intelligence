import 'food_rice_identity.dart';
import 'food_search_normalizer.dart';
import 'food_multilingual_lexicon.dart';

class FoodSearchAssistance {
  const FoodSearchAssistance();

  // Dry rice is uncooked grain. Keep the equivalence specific to rice.
  static const _dryRiceVariants = ['rice raw', 'rice uncooked', 'rice dry'];

  static const Map<String, List<String>> _queryExpansions =
      <String, List<String>>{
        "دجاج": <String>["chicken", "poultry"],
        "دجاجة": <String>["chicken"],
        "فروج": <String>["chicken"],
        "فراخ": <String>["chicken"],
        "شيكن": <String>["chicken"],
        "تشيكن": <String>["chicken"],
        "دجاح": <String>["chicken"],
        "دجاد": <String>["chicken"],
        "صدر": <String>["breast"],
        "صدور": <String>["breast"],
        "فخذ": <String>["thigh"],
        "أفخاذ": <String>["thigh"],
        "افخاذ": <String>["thigh"],
        "ورك": <String>["thigh", "leg"],
        "أوراك": <String>["thigh", "leg"],
        "اوراك": <String>["thigh", "leg"],
        "ساق": <String>["leg"],
        "جناح": <String>["wing"],
        "مفروم": <String>["ground", "minced"],
        "فيليه": <String>["fillet"],
        "نيء": <String>["raw"],
        "ني": <String>["raw"],
        "نيئ": <String>["raw"],
        "نيئة": <String>["raw"],
        "مطبوخ": <String>["cooked"],
        "مطبوخة": <String>["cooked"],
        "مطهو": <String>["cooked"],
        "مطهوة": <String>["cooked"],
        "مسلوق": <String>["boiled"],
        "مسلوقة": <String>["boiled"],
        "مشوي": <String>["grilled", "roasted"],
        "مقلي": <String>["fried"],
        "مخبوز": <String>["baked"],
        "بدون جلد": <String>["skinless"],
        "جلد": <String>["skin"],
        "لحم": <String>["meat"],
        "لحمة": <String>["meat"],
        "بقري": <String>["beef"],
        "غنم": <String>["lamb", "mutton"],
        "خروف": <String>["lamb"],
        "ديك رومي": <String>["turkey"],
        "حبش": <String>["turkey"],
        "بط": <String>["duck"],
        "كبد": <String>["liver"],
        "نقانق": <String>["sausage"],
        "سجق": <String>["sausage"],
        "برغر": <String>["burger"],
        "بيض": <String>["egg", "eggs"],
        "بيضة": <String>["egg"],
        "صفار": <String>["egg yolk"],
        "بياض": <String>["egg white"],
        "حليب": <String>["milk"],
        "لبن": <String>["milk", "yogurt"],
        "زبادي": <String>["yogurt"],
        "يوناني": <String>["greek"],
        "يونانية": <String>["greek"],
        "زبادي يوناني سادة": <String>["yogurt greek plain"],
        "زبادي يوناني بدون نكهة": <String>["yogurt greek plain"],
        "لبن يوناني سادة": <String>["yogurt greek plain"],
        "جبن": <String>["cheese"],
        "جبنة": <String>["cheese"],
        "قريش": <String>["cottage cheese"],
        "شيدر": <String>["cheddar"],
        "موزاريلا": <String>["mozzarella"],
        "زبدة": <String>["butter"],
        "قشطة": <String>["cream"],
        "سمن": <String>["ghee"],
        "خالي الدسم": <String>["skim", "nonfat"],
        "قليل الدسم": <String>["low fat"],
        "كامل الدسم": <String>["whole milk", "full fat"],
        "low fat milk": <String>["milk lowfat"],
        "milk low fat": <String>["milk lowfat"],
        "lowfat milk": <String>["milk lowfat"],
        "full fat milk": <String>["whole milk"],
        "milk full fat": <String>["whole milk"],
        "حليب قليل الدسم": <String>["low fat milk", "milk lowfat"],
        "الحليب قليل الدسم": <String>["low fat milk", "milk lowfat"],
        "حليب كامل الدسم": <String>["whole milk"],
        "الحليب كامل الدسم": <String>["whole milk"],
        "رز": <String>["rice"],
        "أرز": <String>["rice"],
        "ارز": <String>["rice"],
        "مقرمشات الأرز": <String>["rice crackers", "crackers rice"],
        "مقرمشات أرز": <String>["rice crackers", "crackers rice"],
        "دقيق الأرز": <String>["rice flour", "flour rice"],
        "دقيق أرز": <String>["rice flour", "flour rice"],
        "أرز جاف": _dryRiceVariants,
        "رز جاف": _dryRiceVariants,
        "الأرز الجاف": _dryRiceVariants,
        "الرز الجاف": _dryRiceVariants,
        "dry rice": _dryRiceVariants,
        "rice dry": _dryRiceVariants,
        "uncooked rice": _dryRiceVariants,
        "بسمتي": <String>["basmati"],
        "شوفان": <String>["oat", "oats", "oatmeal"],
        "قمح": <String>["wheat"],
        "شعير": <String>["barley"],
        "ذرة": <String>["corn"],
        "دقيق": <String>["flour"],
        "طحين": <String>["flour"],
        "خبز": <String>["bread"],
        "توست": <String>["toast"],
        "مكرونة": <String>["pasta"],
        "معكرونة": <String>["pasta"],
        "بطاطا": <String>["potato", "sweet potato"],
        "بطاطس": <String>["potato"],
        "عدس": <String>["lentil"],
        "حمص": <String>["chickpea", "hummus"],
        "فول": <String>["fava bean"],
        "فاصوليا": <String>["bean", "beans"],
        "بازلاء": <String>["peas"],
        "صويا": <String>["soy", "soybean"],
        "سمك": <String>["fish"],
        "تونة": <String>["tuna"],
        "سلمون": <String>["salmon"],
        "سردين": <String>["sardine"],
        "ماكريل": <String>["mackerel"],
        "بلطي": <String>["tilapia"],
        "جمبري": <String>["shrimp"],
        "روبيان": <String>["shrimp"],
        "طماطم": <String>["tomato"],
        "بندورة": <String>["tomato"],
        "خيار": <String>["cucumber"],
        "خس": <String>["lettuce"],
        "جرجير": <String>["arugula"],
        "سبانخ": <String>["spinach"],
        "ملوخية": <String>["jute potherb", "jute leaves", "molokhia"],
        "جوت": <String>["jute potherb"],
        "ورق ملوخية": <String>["jute potherb"],
        "أوراق ملوخية": <String>["jute potherb"],
        "ورق الملوخية": <String>["jute potherb"],
        "أوراق الملوخية": <String>["jute potherb"],
        "ورق الجوت": <String>["jute potherb"],
        "أوراق الجوت": <String>["jute potherb"],
        "molokhia": <String>["jute potherb"],
        "molokhia leaf": <String>["jute potherb"],
        "molokhia leaves": <String>["jute potherb"],
        "molokhiya": <String>["jute potherb"],
        "molokhiya leaf": <String>["jute potherb"],
        "molokhiya leaves": <String>["jute potherb"],
        "بامية": <String>["okra"],
        "كوسا": <String>["zucchini"],
        "باذنجان": <String>["eggplant"],
        "فلفل": <String>["pepper"],
        "بروكلي": <String>["broccoli"],
        "قرنبيط": <String>["cauliflower"],
        "جزر": <String>["carrot"],
        "بصل": <String>["onion"],
        "ثوم": <String>["garlic"],
        "فطر": <String>["mushroom"],
        "مشروم": <String>["mushroom"],
        "أفوكادو": <String>["avocado"],
        "افوكادو": <String>["avocado"],
        "تفاح": <String>["apple", "apples"],
        "تفاحة": <String>["apple"],
        "تفح": <String>["apple"],
        "موز": <String>["banana"],
        "برتقال": <String>["orange"],
        "عنب": <String>["grape"],
        "فراولة": <String>["strawberry"],
        "مانجو": <String>["mango"],
        "أناناس": <String>["pineapple"],
        "خوخ": <String>["peach"],
        "كمثرى": <String>["pear"],
        "رمان": <String>["pomegranate"],
        "بطيخ": <String>["watermelon"],
        "بطيخ الكيوي": <String>["watermelon"],
        "شمام": <String>["melon"],
        "تمر": <String>["dates"],
        "لوز": <String>["almond"],
        "جوز": <String>["walnut"],
        "عين جمل": <String>["walnut"],
        "فستق": <String>["pistachio"],
        "كاجو": <String>["cashew"],
        "فول سوداني": <String>["peanut"],
        "سمسم": <String>["sesame"],
        "طحينة": <String>["tahini"],
        "زيت زيتون": <String>["olive oil"],
        "دونات": <String>["donut", "doughnut"],
        "بيتزا": <String>["pizza"],
        "شاورما": <String>["shawarma"],
        "فلافل": <String>["falafel"],
        "طعمية": <String>["falafel"],
        "شوربة": <String>["soup"],
        "سلطة": <String>["salad"],
        "ساندويتش": <String>["sandwich"],
        "بسكويت": <String>["cookie", "biscuit"],
        "كيك": <String>["cake"],
        "شوكولاتة": <String>["chocolate"],
        "آيس كريم": <String>["ice cream"],
        "سكر": <String>["sugar"],
        "عسل": <String>["honey"],
        "مربى": <String>["jam"],
        "دبس": <String>["molasses"],
        "ماء": <String>["water"],
        "قهوة": <String>["coffee"],
        "شاي": <String>["tea"],
        "عصير": <String>["juice"],
        "كولا": <String>["cola"],
        "chek": <String>["chicken"],
        "chik": <String>["chicken"],
        "chiken": <String>["chicken"],
        "chikn": <String>["chicken"],
        "aple": <String>["apple"],
        "appel": <String>["apple"],
        "bnana": <String>["banana"],
        "oet": <String>["oat"],
        "yogort": <String>["yogurt"],
        "potatoe": <String>["potato"],
      };

  static final _normalizedQueryExpansions = {
    for (final entry in _queryExpansions.entries)
      FoodSearchNormalizer.normalize(entry.key): entry.value,
  };

  static Iterable<String> reviewedRiceProductAliases(String normalized) =>
      (_normalizedQueryExpansions[normalized] ?? const <String>[]).where(
        (alias) =>
            FoodRiceIdentity.fromName(alias) == FoodRiceIdentity.composite,
      );

  // Reviewed partial names retrieve the intended food while the user types.
  static const _reviewedArabicPrefixes = {'بام': 'okra', 'خي': 'cucumber'};
  static final _repeatedFinalArabicLetter = RegExp(r'([\u0621-\u064A])\1$');

  /// Keeps the full typed food identity. A component of a dish is useful
  /// for candidate retrieval, but it cannot stand in for the dish itself.
  List<String> identityVariants(String query) {
    final normalized = FoodSearchNormalizer.normalize(query);
    if (normalized.isEmpty) return const [];

    final variants = <String>{
      normalized,
      ...?_normalizedQueryExpansions[normalized],
      ?_reviewedArabicPrefixes[normalized],
      ...FoodMultilingualLexicon.exactConcepts(normalized),
    };
    final tokens = normalized.split(' ');
    final translated = <String>[];
    for (var index = 0; index < tokens.length; index++) {
      final token = tokens[index];
      if (index + 1 < tokens.length) {
        final phrase = '$token ${tokens[index + 1]}';
        final concept = _identityConcepts(phrase).firstOrNull;
        if (concept != null) {
          translated.add(concept);
          index++;
          continue;
        }
      }
      translated.add(_identityConcepts(token).firstOrNull ?? token);
    }
    variants.add(translated.join(' '));
    return variants.toList(growable: false);
  }

  List<String> _identityConcepts(String normalized) {
    final exact =
        _normalizedQueryExpansions[normalized] ??
        FoodMultilingualLexicon.exactConcepts(normalized);
    if (exact.isNotEmpty || normalized.contains(' ')) {
      return exact;
    }
    final token = normalized.startsWith('ال')
        ? normalized.substring(2)
        : normalized;
    if (token != normalized) {
      final withoutArticle =
          _normalizedQueryExpansions[token] ??
          FoodMultilingualLexicon.exactConcepts(token);
      if (withoutArticle.isNotEmpty) return withoutArticle;
    }
    // Treat a repeated final letter as a typo only if removing it gives a
    // known Arabic food token. Preserve the rest of the typed identity.
    if (token.length < 4 || !_repeatedFinalArabicLetter.hasMatch(token)) {
      return const [];
    }
    final corrected = token.substring(0, token.length - 1);
    return _normalizedQueryExpansions[corrected] ??
        FoodMultilingualLexicon.exactConcepts(corrected);
  }

  static const _preparationOnlyTerms = {
    'raw',
    'cooked',
    'boiled',
    'grilled',
    'roasted',
    'fried',
    'baked',
  };

  static const Map<String, String> _englishToArabic = <String, String>{
    "chicken": "دجاج",
    "poultry": "دواجن",
    "breast": "صدر",
    "thigh": "فخذ",
    "leg": "ساق",
    "wing": "جناح",
    "ground": "مفروم",
    "minced": "مفروم",
    "raw": "نيّئ",
    "peel": "بقشره",
    "peeled": "مقشّر",
    "pickle": "مخلل",
    "pickles": "مخلل",
    "dill": "شبت",
    "kosher": "كوشير",
    "sour": "حامض",
    "cooked": "مطهو",
    "roasted": "مشوي",
    "grilled": "مشوي",
    "fried": "مقلي",
    "boiled": "مسلوق",
    "baked": "مخبوز",
    "skinless": "بدون جلد",
    "skin": "جلد",
    "meat": "لحم",
    "beef": "لحم بقري",
    "lamb": "لحم غنم",
    "mutton": "لحم غنم",
    "turkey": "ديك رومي",
    "duck": "بط",
    "liver": "كبد",
    "sausage": "نقانق",
    "egg": "بيض",
    "eggs": "بيض",
    "milk": "حليب",
    "yogurt": "زبادي",
    "cheese": "جبن",
    "butter": "زبدة",
    "cream": "كريمة",
    "rice": "أرز",
    "oat": "شوفان",
    "oats": "شوفان",
    "oatmeal": "شوفان",
    "wheat": "قمح",
    "barley": "شعير",
    "corn": "ذرة",
    "flour": "دقيق",
    "bread": "خبز",
    "toast": "توست",
    "pasta": "معكرونة",
    "potato": "بطاطا",
    "lentil": "عدس",
    "chickpea": "حمص",
    "beans": "فاصوليا",
    "bean": "فاصوليا",
    "fish": "سمك",
    "tuna": "تونة",
    "salmon": "سلمون",
    "shrimp": "روبيان",
    "tomato": "طماطم",
    "cucumber": "خيار",
    "lettuce": "خس",
    "spinach": "سبانخ",
    "okra": "بامية",
    "zucchini": "كوسا",
    "eggplant": "باذنجان",
    "pepper": "فلفل",
    "broccoli": "بروكلي",
    "cauliflower": "قرنبيط",
    "carrot": "جزر",
    "onion": "بصل",
    "garlic": "ثوم",
    "mushroom": "فطر",
    "avocado": "أفوكادو",
    "apple": "تفاح",
    "apples": "تفاح",
    "banana": "موز",
    "orange": "برتقال",
    "grape": "عنب",
    "strawberry": "فراولة",
    "mango": "مانجو",
    "pineapple": "أناناس",
    "peach": "خوخ",
    "pear": "كمثرى",
    "watermelon": "بطيخ",
    "dates": "تمر",
    "almond": "لوز",
    "walnut": "جوز",
    "pistachio": "فستق",
    "cashew": "كاجو",
    "peanut": "فول سوداني",
    "sesame": "سمسم",
    "oil": "زيت",
    "olive": "زيتون",
    "donut": "دونات",
    "doughnut": "دونات",
    "pizza": "بيتزا",
    "soup": "شوربة",
    "salad": "سلطة",
    "sandwich": "ساندويتش",
    "cookie": "بسكويت",
    "cake": "كيك",
    "chocolate": "شوكولاتة",
    "sugar": "سكر",
    "honey": "عسل",
    "water": "ماء",
    "coffee": "قهوة",
    "tea": "شاي",
    "juice": "عصير",
    "white": "أبيض",
    "brown": "بني",
    "fresh": "طازج",
    "frozen": "مجمد",
    "canned": "معلب",
    "dried": "مجفف",
    "not": "غير",
    "only": "فقط",
    "whole": "كامل",
    "eaten": "مأكول",
    "boneless": "بدون عظم",
    "bone": "عظم",
    "prepared": "محضر",
    "fuji": "فوجي",
    "gala": "جالا",
    "basmati": "بسمتي",
  };

  List<String> expand(String query) {
    final normalized = FoodSearchNormalizer.normalize(query);
    if (normalized.isEmpty) {
      return const <String>[];
    }
    final expanded = <String>{
      ...identityVariants(normalized),
      ...FoodMultilingualLexicon.expand(normalized),
    };
    final tokens = normalized.split(' ');
    if (tokens.length > 1) {
      // Component terms broaden retrieval, but a preparation word on its own
      // can crowd out every matching ingredient before identity ranking.
      for (final token in tokens) {
        expanded.addAll(
          _identityConcepts(
            token,
          ).where((term) => !_preparationOnlyTerms.contains(term)),
        );
      }
    }
    final correction = correctionFor(normalized);
    if (correction != null) {
      expanded.add(correction);
    }
    return expanded.toList(growable: false);
  }

  String? correctionFor(String query) {
    final normalized = FoodSearchNormalizer.normalize(query);
    if (normalized.isEmpty) {
      return null;
    }
    final exact = _normalizedQueryExpansions[normalized];
    if (exact != null && exact.isNotEmpty && exact.first != normalized) {
      return exact.first;
    }
    if (_reviewedArabicPrefixes.containsKey(normalized)) return null;

    String? best;
    var bestDistance = 99;
    for (final key in _queryExpansions.keys) {
      if ((key.length - normalized.length).abs() > 3) continue;
      final distance = _levenshtein(normalized, key);
      final threshold = normalized.length <= 4 ? 1 : 2;
      if (distance <= threshold && distance < bestDistance) {
        best = key;
        bestDistance = distance;
      }
    }
    if (best == null) {
      return null;
    }
    final values = _queryExpansions[best];
    return values == null || values.isEmpty ? best : values.first;
  }

  /// Returns only an authored correction/translation for the exact query.
  ///
  /// Meal search uses this conservative boundary for an empty result state.
  /// Fuzzy dictionary neighbours are useful for ranking, but presenting them
  /// as user-facing alternatives can suggest unrelated food names.
  String? explicitCorrectionFor(String query) {
    final normalized = FoodSearchNormalizer.normalize(query);
    if (normalized.isEmpty) return null;
    final values = _normalizedQueryExpansions[normalized];
    if (values == null || values.isEmpty) return null;
    final correction = values.first.trim();
    return correction.isEmpty || correction == normalized ? null : correction;
  }

  List<String> suggestionsFor(String query, {int limit = 6}) {
    final normalized = FoodSearchNormalizer.normalize(query);
    if (normalized.isEmpty) {
      return const <String>[];
    }
    final matches = _queryExpansions.keys.where((key) {
      if (key.startsWith(normalized) || key.contains(normalized)) {
        return true;
      }
      return _levenshtein(normalized, key) <= 2;
    }).toList()..sort((a, b) => a.length.compareTo(b.length));
    return matches.take(limit).toList(growable: false);
  }

  String? arabicNameFor(String description) {
    final normalized = FoodSearchNormalizer.normalize(description);
    final reviewedPhrase = _reviewedEnglishPhraseToArabic[normalized];
    if (reviewedPhrase != null) return reviewedPhrase;
    final result = <String>[];
    var meaningfulTokens = 0;
    var translatedTokens = 0;
    for (final token in normalized.split(RegExp(r'\s+'))) {
      final clean = token.replaceAll(RegExp(r'[^a-z]'), '');
      if (clean.isEmpty || _englishStopWords.contains(clean)) continue;
      meaningfulTokens += 1;
      final translated = _englishToArabic[clean];
      if (translated != null && !result.contains(translated)) {
        result.add(translated);
        translatedTokens += 1;
      }
    }
    if (meaningfulTokens == 0 || result.isEmpty) return null;

    // A partial label is worse than no translation: it collapses distinct USDA
    // records into misleading names such as dozens of unrelated rows all shown
    // as just "بط". Only expose a generated Arabic display name when most of
    // the source meaning survived; otherwise the authoritative source name is
    // displayed intact.
    final coverage = translatedTokens / meaningfulTokens;
    final minimumCoverage =
        FoodRiceIdentity.fromNormalizedName(normalized) ==
            FoodRiceIdentity.composite
        ? 1.0
        : 0.75;
    if (coverage < minimumCoverage) return null;
    return result.join(' ');
  }

  static const Map<String, String> _reviewedEnglishPhraseToArabic =
      <String, String>{
        'rice cracker': 'مقرمشات الأرز',
        'rice crackers': 'مقرمشات الأرز',
        'crackers rice': 'مقرمشات الأرز',
        'rice flour': 'دقيق الأرز',
        'flour rice': 'دقيق الأرز',
        'dates deglet noor': 'تمر دقلة نور',
        'bananas raw': 'موز نيّئ',
        'turkey breast roasted': 'صدر ديك رومي مشوي',
        'jute potherb raw': 'أوراق ملوخية نيئة',
        'jute potherb cooked boiled drained without salt':
            'أوراق ملوخية مسلوقة ومصفّاة دون ملح',
        'jute potherb cooked boiled drained with salt':
            'أوراق ملوخية مسلوقة ومصفّاة مع الملح',
      };

  static const Set<String> _englishStopWords = <String>{
    'a',
    'an',
    'and',
    'as',
    'at',
    'by',
    'for',
    'from',
    'in',
    'of',
    'or',
    'the',
    'to',
    'with',
  };

  int _levenshtein(String a, String b) {
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 0; i < a.length; i++) {
      final current = List<int>.filled(b.length + 1, 0)..[0] = i + 1;
      for (var j = 0; j < b.length; j++) {
        final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
        final values = <int>[
          current[j] + 1,
          previous[j + 1] + 1,
          previous[j] + cost,
        ];
        current[j + 1] = values.reduce((x, y) => x < y ? x : y);
      }
      previous = current;
    }
    return previous.last;
  }
}
