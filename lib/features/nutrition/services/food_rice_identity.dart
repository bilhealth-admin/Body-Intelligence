import 'food_search_normalizer.dart';

/// Classifies the canonical food name for unqualified rice searches.
enum FoodRiceIdentity {
  unrelated,
  grain,
  composite;

  static bool isBareName(String normalized) => _names.contains(normalized);

  static FoodRiceIdentity fromName(String name) =>
      fromNormalizedName(FoodSearchNormalizer.normalize(name));

  static FoodRiceIdentity fromNormalizedName(String normalized) {
    final words = normalized.replaceFirst(_catalogNotes, '').split(' ');
    if (!words.any(_names.contains)) return unrelated;
    final grainName = words.every(
      (word) =>
          _names.contains(word) || _normalizedGrainQualifiers.contains(word),
    );
    return grainName ? grain : composite;
  }

  static Iterable<T> prioritizeGrain<T>(
    Iterable<T> items,
    String query,
    String Function(T) nameOf,
  ) {
    if (!isBareName(FoodSearchNormalizer.normalize(query))) return items;
    final grains = <T>[];
    final other = <T>[];
    for (final item in items) {
      final group = fromName(nameOf(item)) == grain ? grains : other;
      group.add(item);
    }
    return [...grains, ...other];
  }

  static const _names = {'rice', 'ارز', 'رز', 'الارز', 'الرز'};

  // USDA may append descriptors that are not ingredients or food forms.
  static final _catalogNotes = RegExp(
    r' (includes foods for usda s food distribution program|nfs|ns as to fat|no added fat|as ingredient)$',
  );
  static final _normalizedGrainQualifiers = _grainQualifiers
      .map(FoodSearchNormalizer.normalize)
      .toSet();

  // The bundled catalog describes grain with variety, processing and
  // preparation words. Other named ingredients or food forms are distinct.
  static const _grainQualifiers = {
    'black',
    'brown',
    'white',
    'red',
    'wild',
    'plain',
    'long',
    'medium',
    'short',
    'grain',
    'regular',
    'enriched',
    'unenriched',
    'fortified',
    'unfortified',
    'raw',
    'uncooked',
    'cooked',
    'dry',
    'dried',
    'steamed',
    'boiled',
    'parboiled',
    'instant',
    'precooked',
    'prepared',
    'or',
    'basmati',
    'jasmine',
    'arborio',
    'bomba',
    'glutinous',
    'sticky',
    'polished',
    'unpolished',
    'whole',
    'grains',
    'wholegrain',
    'milled',
    'unmilled',
    'hydrated',
    'with',
    'without',
    'no',
    'added',
    'salt',
    'water',
    'and',
    'the',
    'ابيض',
    'الابيض',
    'بني',
    'البني',
    'اسود',
    'الاسود',
    'احمر',
    'الاحمر',
    'بسمتي',
    'ياسمين',
    'ساده',
    'عادي',
    'طويل',
    'متوسط',
    'قصير',
    'الحبه',
    'حبه',
    'الحبوب',
    'حبوب',
    'مطبوخ',
    'المطبوخ',
    'مطهو',
    'المطهو',
    'ني',
    'نيء',
    'نيئ',
    'جاف',
    'الجاف',
    'مسلوق',
    'بخار',
    'مع',
    'دون',
    'بدون',
    'بلا',
    'ملح',
    'ماء',
  };
}
