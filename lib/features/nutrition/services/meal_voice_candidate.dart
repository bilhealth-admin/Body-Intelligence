import '../domain/barcode_identity.dart';
import 'food_unit_engine.dart';

part 'meal_voice_candidate_parser.dart';
part 'meal_voice_quantity.dart';

final class MealVoiceCandidate {
  const MealVoiceCandidate({
    required this.originalTranscript,
    required this.editableText,
    required this.foodQuery,
    required this.localeId,
    this.quantity,
    this.unit,
    this.reviewItems = const [],
    this.pendingReviewItems = const [],
    this.recognizerTranscript,
  });

  final String originalTranscript;
  final String editableText;
  final String foodQuery;
  final String localeId;
  final double? quantity;
  final String? unit;
  final List<MealVoiceReviewItem> reviewItems;

  /// Possible clause interpretations only. The user must confirm the split or
  /// choose to search for one combined dish before reviewing these foods.
  final List<MealVoiceReviewItem> pendingReviewItems;

  bool get hasMealReview =>
      reviewItems.isNotEmpty || pendingReviewItems.isNotEmpty;
  final String? recognizerTranscript;

  ({double amount, String unit})? get massPortion {
    final amount = quantity;
    final declaredUnit = unit;
    if (amount == null ||
        declaredUnit == null ||
        !amount.isFinite ||
        amount <= 0) {
      return null;
    }
    final massUnit = FoodUnitEngine.tryParse(declaredUnit);
    if (massUnit == null || FoodUnitEngine.toGrams(amount, massUnit) > 100000) {
      return null;
    }
    final canonicalUnit = switch (massUnit) {
      FoodMassUnit.gram => 'g',
      FoodMassUnit.kilogram => 'kg',
      FoodMassUnit.ounce => 'oz',
      FoodMassUnit.pound => 'lb',
    };
    return (amount: amount, unit: canonicalUnit);
  }
}

/// A declared portion awaiting an explicit catalog match and user review.
final class MealVoiceReviewItem {
  const MealVoiceReviewItem({
    required this.foodQuery,
    required this.amount,
    required this.unit,
    this.spokenPortion,
  });

  final String foodQuery;
  const MealVoiceReviewItem.unresolved({
    required this.foodQuery,
    this.spokenPortion,
  }) : amount = null,
       unit = null;

  final double? amount;
  final String? unit;
  final String? spokenPortion;
  bool get isScoop => unit == 'scoop';
  bool get requiresExplicitUnitConfirmation =>
      foodQuery.isEmpty && unit == null;

  bool acceptsServing({
    required String selectedUnit,
    required double selectedBasisAmount,
  }) {
    final normalized = selectedUnit.trim().toLowerCase();
    if (const {'', 'undetermined', 'unknown', 'unit'}.contains(normalized) ||
        !selectedBasisAmount.isFinite ||
        selectedBasisAmount <= 0) {
      return false;
    }
    if (isScoop) {
      return FoodUnitEngine.tryParse(normalized) != null ||
          FoodUnitEngine.isScoop(normalized);
    }
    final declared = unit;
    if (declared == null || declared == 'serving') {
      return FoodUnitEngine.tryParse(normalized) != null ||
          declaredVolumeUnit(normalized) != null ||
          _pieceUnits.contains(normalized) ||
          (declared == 'serving' &&
              const {'serving', 'servings'}.contains(normalized));
    }
    final volume = declaredVolumeUnit(declared);
    if (volume != null) return declaredVolumeUnit(normalized) == volume;
    if (declared != 'piece') return FoodUnitEngine.tryParse(normalized) != null;
    return _pieceUnits.contains(normalized);
  }

  static const _pieceUnits = {
    'piece',
    'pieces',
    'loaf',
    'loaves',
    'item',
    'items',
    'each',
    'sandwich',
    'sandwiches',
    'egg',
    'eggs',
    'سندويش',
    'ساندويش',
    'سندويشة',
    'ساندويشة',
    'بيضة',
    'قطعة',
    'حبة',
    'رغيف',
  };

  /// The UI supplies the user's explicit input. Never fall back to a default
  /// or to the selected food's full reference serving.
  ({double quantity, bool quantityInGrams})? resolveReviewedPortion({
    required double? enteredAmount,
    required String selectedUnit,
    required double selectedBasisAmount,
    bool unitConfirmed = false,
  }) {
    // The review owns selection and explicit scoop evidence.
    if ((requiresExplicitUnitConfirmation && !unitConfirmed) ||
        isScoop ||
        enteredAmount == null ||
        !enteredAmount.isFinite ||
        enteredAmount <= 0 ||
        !acceptsServing(
          selectedUnit: selectedUnit,
          selectedBasisAmount: selectedBasisAmount,
        )) {
      return null;
    }
    final mass = FoodUnitEngine.tryParse(unit ?? selectedUnit);
    final stored = mass == null
        ? enteredAmount
        : FoodUnitEngine.toGrams(enteredAmount, mass);
    if (!stored.isFinite || stored > 100000) return null;
    return (quantity: stored, quantityInGrams: mass != null);
  }

  static String? declaredVolumeUnit(String unit) =>
      switch (unit.trim().toLowerCase()) {
        'ml' ||
        'milliliter' ||
        'milliliters' ||
        'millilitre' ||
        'ml.' ||
        'مل' => 'ml',
        'l' || 'liter' || 'liters' || 'litre' || 'لتر' => 'l',
        'cup' ||
        'cups' ||
        'كوب' ||
        'tasse' ||
        'taza' ||
        'tazas' ||
        'bardak' => 'cup',
        'tsp' || 'teaspoon' || 'teaspoons' => 'tsp',
        'tbsp' || 'tablespoon' || 'tablespoons' => 'tbsp',
        'فنجان' || 'finjan' => 'فنجان',
        _ => null,
      };
}

/// One live reviewed voice query. Typed edits and account/date changes retire
/// the preset even if the original query or account returns later.
final class MealVoiceSearchDraft {
  int _revision = 0;
  String? _query;
  ({double amount, String unit})? _portion;

  int beginCapture() {
    invalidate();
    return _revision;
  }

  bool isCurrent(int revision) => _revision == revision;
  int get revision => _revision;

  void accept(int revision, MealVoiceCandidate candidate) {
    if (!isCurrent(revision)) return;
    _query = candidate.foodQuery.trim();
    _portion = candidate.massPortion;
  }

  void queryChanged(String text) {
    if (_query != null && _query != text.trim()) invalidate();
  }

  ({double amount, String unit})? massFor({
    required String query,
    required String foodServingUnit,
  }) {
    if (_query != query.trim() ||
        FoodUnitEngine.tryParse(foodServingUnit) == null) {
      return null;
    }
    return _portion;
  }

  void invalidate() {
    _revision++;
    _query = null;
    _portion = null;
  }
}

abstract final class MealVoiceLocaleResolver {
  static const _fallbacks = <String, List<String>>{
    'en': ['en-US', 'en-GB'],
    'fr': ['fr-FR', 'fr-CA'],
    'es': ['es-ES', 'es-MX', 'es-US'],
    'tr': ['tr-TR'],
    'ar': [
      'ar-EG',
      'ar-SA',
      'ar-AE',
      'ar-JO',
      'ar-LB',
      'ar-IQ',
      'ar-KW',
      'ar-QA',
      'ar-BH',
      'ar-OM',
      'ar-MA',
      'ar-DZ',
      'ar-TN',
    ],
    'pt': ['pt-BR', 'pt-PT'],
    'pt-br': ['pt-BR'],
    'pt-pt': ['pt-PT'],
    'zh': ['zh-CN', 'zh-TW', 'zh-HK'],
    // Speech engines commonly expose Chinese by region rather than script.
    // Keep the selected BIL script authoritative when mapping that catalog.
    'zh-hans': ['zh-Hans', 'zh-CN', 'zh-SG'],
    'zh-hant': ['zh-Hant', 'zh-TW', 'zh-HK', 'zh-MO'],
  };

  static String? resolve({
    required String appLanguage,
    required String deviceLocale,
    required Iterable<String> availableLocales,
  }) {
    final available = availableLocales
        .where((value) => value.trim().isNotEmpty)
        .toList(growable: false);
    if (available.isEmpty) return null;
    String normalize(String value) => value.replaceAll('_', '-').toLowerCase();
    final normalizedAppLanguage = normalize(appLanguage);
    final appLanguageParts = normalizedAppLanguage.split('-');
    final language = appLanguageParts.first;
    final device = normalize(deviceLocale);
    String? exact(String wanted) {
      final target = normalize(wanted);
      for (final locale in available) {
        if (normalize(locale) == target) return locale;
      }
      return null;
    }

    // Exact production region/script tags are a user choice. Resolve them
    // before the device dialect so pt-BR cannot silently become pt-PT and
    // zh-Hans cannot silently become Traditional Chinese (or vice versa).
    if (appLanguageParts.length > 1) {
      final appExact = exact(normalizedAppLanguage);
      if (appExact != null) return appExact;
      for (final preferred
          in _fallbacks[normalizedAppLanguage] ?? const <String>[]) {
        final match = exact(preferred);
        if (match != null) return match;
      }
    }

    if (device.split('-').first == language) {
      final match = exact(device);
      if (match != null) return match;
    }
    for (final preferred in _fallbacks[language] ?? const <String>[]) {
      final match = exact(preferred);
      if (match != null) return match;
    }
    for (final locale in available) {
      if (normalize(locale).split('-').first == language) return locale;
    }
    return null;
  }
}

enum MealVoiceFailure {
  permissionDenied,
  timeout,
  noMatch,
  localeUnavailable,
  recognizerUnavailable,
  onDeviceUnavailable,
  audioUnavailable,
  unknown,
}

MealVoiceFailure classifyMealVoiceFailure(String code) {
  final normalized = code.toLowerCase();
  if (normalized.contains('permission')) {
    return MealVoiceFailure.permissionDenied;
  }
  if (normalized.contains('timeout') || normalized.endsWith('_6')) {
    return MealVoiceFailure.timeout;
  }
  if (normalized.contains('no_match') || normalized.endsWith('_7')) {
    return MealVoiceFailure.noMatch;
  }
  if (normalized.contains('locale')) return MealVoiceFailure.localeUnavailable;
  if (normalized.contains('speech_on_device_unavailable')) {
    return MealVoiceFailure.onDeviceUnavailable;
  }
  if (normalized.contains('audio_session_unavailable') ||
      normalized.contains('audio_input_unavailable')) {
    return MealVoiceFailure.audioUnavailable;
  }
  if (normalized.contains('unavailable')) {
    return MealVoiceFailure.recognizerUnavailable;
  }
  return MealVoiceFailure.unknown;
}
