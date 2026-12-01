class CoachLanguageResolution {
  const CoachLanguageResolution({
    required this.languageTag,
    required this.detected,
    this.usedPreviousInput = false,
  });
  final String languageTag;
  final bool detected;
  final bool usedPreviousInput;
}

/// Selects response language independently from the UI locale. It does not
/// alter structured tool names or arguments.
class CoachLanguageResolver {
  const CoachLanguageResolver();

  CoachLanguageResolution resolve({
    required String input,
    required String uiLocale,
    String? detectedLanguageTag,
    String? previousClearLanguageTag,
  }) {
    final value = input.trim();
    final uiTag = _canonicalTag(uiLocale);
    // An explicit response-language preference is not a setting for the
    // application's UI. Recognize colloquial chat requests before using the
    // interface language as fallback (e.g. "can u talking en lang").
    final chatPreference = value.toLowerCase().replaceAll(
      RegExp('[أإآٱ]'),
      'ا',
    );
    if (RegExp(
      r'\b(?:reply|respond|answer|speak|talk|talking)\b.*\b(?:english|en lang)\b|'
      r'\b(?:in english|english please)\b|'
      r'(?:رد|احكي|تكلم|اتكلم|جاوب).*(?:بالانجليزي|انجليزي)',
    ).hasMatch(chatPreference)) {
      return const CoachLanguageResolution(languageTag: 'en', detected: true);
    }
    if (RegExp(
      r'\b(?:reply|respond|answer|speak|talk)\b.*\b(?:arabic)\b|'
      r'(?:رد|احكي|تكلم|اتكلم|جاوب).*(?:بالعربي|بالعربية|عربي)',
    ).hasMatch(chatPreference)) {
      return const CoachLanguageResolution(languageTag: 'ar', detected: true);
    }
    final spokenTag = _supportedLanguageHint(detectedLanguageTag);
    if (spokenTag != null) {
      return CoachLanguageResolution(languageTag: spokenTag, detected: true);
    }
    final arabicLetterCount = RegExp(
      r'[\u0600-\u06ff]',
    ).allMatches(value).length;
    final latinLetterCount = RegExp(
      r'[A-Za-z\u00c0-\u024f]',
    ).allMatches(value).length;
    if (arabicLetterCount > 0 && latinLetterCount > arabicLetterCount * 2) {
      final dominantLatin = _resolveLatin(value);
      if (dominantLatin != null) {
        return CoachLanguageResolution(
          languageTag: dominantLatin,
          detected: true,
        );
      }
    }
    if (RegExp(r'[\u0600-\u06ff]').hasMatch(value)) {
      if (RegExp(
        r'[\u0679\u0688\u0691\u06BA\u06BE\u06C1\u06D2]',
      ).hasMatch(value)) {
        return const CoachLanguageResolution(languageTag: 'ur', detected: true);
      }
      if (RegExp(r'[\u067E\u0686\u0698\u06AF\u06A9]').hasMatch(value)) {
        return CoachLanguageResolution(
          languageTag: uiTag == 'ur' ? 'ur' : 'fa',
          detected: true,
        );
      }
      return CoachLanguageResolution(
        languageTag: const {'ar', 'ur', 'fa'}.contains(uiTag) ? uiTag : 'ar',
        detected: true,
      );
    }
    if (RegExp(r'[\u0400-\u04ff]').hasMatch(value)) {
      return CoachLanguageResolution(
        languageTag: RegExp(r'[іїєґІЇЄҐ]').hasMatch(value) ? 'uk' : 'ru',
        detected: true,
      );
    }
    if (RegExp(r'[\u3040-\u30ff]').hasMatch(value)) {
      return const CoachLanguageResolution(languageTag: 'ja', detected: true);
    }
    if (RegExp(r'[\uac00-\ud7af]').hasMatch(value)) {
      return const CoachLanguageResolution(languageTag: 'ko', detected: true);
    }
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(value)) {
      final traditional = RegExp(
        // Traditional-exclusive forms only. Common Han characters such as
        // 熱 and 量 must not override an explicit zh-Hans UI preference.
        r'[\u9ad4\u81fa\u7063\u9ede\u5b78\u91ab]',
      ).hasMatch(value);
      return CoachLanguageResolution(
        languageTag: traditional || uiTag == 'zh-Hant' ? 'zh-Hant' : 'zh-Hans',
        detected: true,
      );
    }
    if (RegExp(r'[\u0900-\u097f]').hasMatch(value)) {
      return const CoachLanguageResolution(languageTag: 'hi', detected: true);
    }
    if (RegExp(r'[\u0980-\u09ff]').hasMatch(value)) {
      return const CoachLanguageResolution(languageTag: 'bn', detected: true);
    }
    if (RegExp(r'[\u0e00-\u0e7f]').hasMatch(value)) {
      return const CoachLanguageResolution(languageTag: 'th', detected: true);
    }
    const globalScripts = <String, String>{
      r'[\u0370-\u03ff]': 'el',
      r'[\u0590-\u05ff]': 'he',
      r'[\u0530-\u058f]': 'hy',
      r'[\u10a0-\u10ff]': 'ka',
      r'[\u0b80-\u0bff]': 'ta',
      r'[\u0c00-\u0c7f]': 'te',
      r'[\u0c80-\u0cff]': 'kn',
      r'[\u0d00-\u0d7f]': 'ml',
    };
    for (final entry in globalScripts.entries) {
      if (RegExp(entry.key).hasMatch(value)) {
        return CoachLanguageResolution(
          languageTag: entry.value,
          detected: true,
        );
      }
    }
    final latin = _resolveLatin(value);
    if (latin != null) {
      final resolved = latin == 'pt' && const {'pt-BR', 'pt-PT'}.contains(uiTag)
          ? uiTag
          : latin;
      return CoachLanguageResolution(languageTag: resolved, detected: true);
    }
    final previousTag = _supportedLanguageHint(previousClearLanguageTag);
    if (previousTag != null) {
      return CoachLanguageResolution(
        languageTag: previousTag,
        detected: true,
        usedPreviousInput: true,
      );
    }
    return CoachLanguageResolution(languageTag: uiTag, detected: false);
  }

  String _canonicalTag(String raw) {
    final parts = raw.trim().replaceAll('_', '-').split('-');
    if (parts.isEmpty || !RegExp(r'^[A-Za-z]{2,3}$').hasMatch(parts.first)) {
      return 'en';
    }
    final language = parts.first.toLowerCase();
    if (parts.length > 1 && RegExp(r'^[A-Za-z]{4}$').hasMatch(parts[1])) {
      final script = parts[1];
      return '$language-${script[0].toUpperCase()}${script.substring(1).toLowerCase()}';
    }
    if (parts.length > 1 && RegExp(r'^[A-Za-z]{2}$').hasMatch(parts[1])) {
      return '$language-${parts[1].toUpperCase()}';
    }
    return language;
  }

  String? _supportedLanguageHint(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final canonical = _canonicalTag(raw);
    return RegExp(
          r'^[a-z]{2,3}(?:-[A-Z][a-z]{3}|-[A-Z]{2})?$',
        ).hasMatch(canonical)
        ? canonical
        : null;
  }

  String? _resolveLatin(String input) {
    final compact = input.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (const {'hi', 'hello', 'hey'}.contains(compact)) return 'en';
    if (RegExp(
      r'^(?:ass?alamu?a?la[yi]kum|sala?muala[yi]kum|waala[yi]kumu?s?s?ala?m)$',
    ).hasMatch(compact)) {
      return 'ar';
    }
    if (const {
      'hi',
      'hello',
      'hey',
      'howareyou',
      'goodmorning',
      'goodafternoon',
      'goodevening',
    }.contains(compact)) {
      return 'en';
    }
    final words = input
        .toLowerCase()
        .split(RegExp(r'[^\p{L}]+', unicode: true))
        .where((word) => word.length > 1)
        .toSet();
    const markers = <String, Set<String>>{
      'en': {
        'can',
        'you',
        'please',
        'open',
        'show',
        'view',
        'explain',
        'answer',
        'plan',
        'workout',
        'how',
        'what',
        'why',
        'many',
        'calories',
        'remaining',
        'weight',
        'today',
        'sleep',
        'general',
        'short',
        'tip',
        // Day-review wording must not fall back to a previous Arabic turn and
        // become a high-priority stale language_hint in the cloud request.
        'review',
        'day',
        'records',
        'shared',
        'request',
        'heading',
        'bullets',
      },
      'id': {'tersisa', 'kebutuhan', 'asupan', 'kemarin'},
      'ms': {'berbaki', 'keperluan', 'pengambilan', 'semalam'},
      'de': {'wie', 'viel', 'kalorien', 'übrig', 'gewicht', 'heute'},
      'it': {'quante', 'calorie', 'rimangono', 'peso', 'oggi', 'proteine'},
      'pt': {'quantas', 'calorias', 'restam', 'peso', 'hoje', 'proteína'},
      'fr': {'combien', 'calories', 'reste', 'poids', 'aujourd', 'protéines'},
      'es': {'cuántas', 'calorías', 'quedan', 'peso', 'hoy', 'proteína'},
      'tr': {'kaç', 'kalori', 'kaldı', 'kilo', 'bugün', 'protein'},
      'vi': {'bao', 'nhiêu', 'calo', 'còn', 'lại', 'hôm', 'nay'},
      'pl': {'ile', 'kalorii', 'zostało', 'waga', 'dzisiaj', 'białko'},
      'nl': {'hoeveel', 'calorieën', 'over', 'gewicht', 'vandaag', 'eiwit'},
    };
    String? best;
    var bestScore = 1;
    var tied = false;
    for (final entry in markers.entries) {
      final score = words.intersection(entry.value).length;
      if (score > bestScore) {
        best = entry.key;
        bestScore = score;
        tied = false;
      } else if (score == bestScore && score >= 2) {
        tied = true;
      }
    }
    return tied ? null : best;
  }
}
