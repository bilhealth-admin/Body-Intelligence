import 'package:flutter/widgets.dart';

import 'bil_locale_policy.dart';

part 'runtime_copy_release_action_locale_rows.dart';

/// Reviewed copy for small release-critical actions and validation messages.
///
/// Every shipped locale owns an explicit row. A missing row is a programming
/// error rather than permission to expose an English fallback in production.
abstract final class ReleaseActionRuntimeCopy {
  static const noThanks = 'No thanks';
  static const logFoodInSeconds = 'Log food in seconds';
  static const fastestBilTools =
      'Use the fastest BIL tools whenever typing is not convenient.';
  static const scanBarcode = 'Scan a barcode';
  static const identifyPackagedProducts =
      'Identify packaged products and review their nutrition before saving.';
  static const logWithVoice = 'Log with your voice';
  static const describeMeal =
      'Describe a meal naturally, then confirm every item before it is added.';
  static const analyzeMealPhoto = 'Analyze a meal photo';
  static const photoStartingPoint =
      'Use a photo as a starting point and review portions and evidence.';
  static const nonNegativeNumber = 'Enter a non-negative number.';
  static const saveEntryFailed = 'Could not save this entry. Try again.';
  static const lookUp = 'Look up';
  static const compatibleFitnessMeasurements =
      'Weight, body composition, and heart rate from compatible fitness devices.';

  static const reviewAndLogPortion = 'Review and log portion';

  static const diaryGoal = 'Goal';
  static const moreActions = 'More actions';

  static const permissionRestrictedBySystem = 'Restricted by the system';
  static const progressHistoryTransfer = 'Import and export progress history';

  static const shareOfMacroEnergy = 'Share of macro energy';
  static const percentOfMacroEnergy = '{percent} of macro energy';
  static const todaysMeals = 'Today\'s meals';
  static const todaysWeight = 'Today\'s weight';

  static const sources = <String>[
    noThanks,
    logFoodInSeconds,
    fastestBilTools,
    scanBarcode,
    identifyPackagedProducts,
    logWithVoice,
    describeMeal,
    analyzeMealPhoto,
    photoStartingPoint,
    nonNegativeNumber,
    saveEntryFailed,
    lookUp,
    compatibleFitnessMeasurements,
    reviewAndLogPortion,
    diaryGoal,
    moreActions,
    permissionRestrictedBySystem,
    progressHistoryTransfer,
    shareOfMacroEnergy,
    percentOfMacroEnergy,
    todaysMeals,
    todaysWeight,
  ];

  static const supported = <String>{
    'ar',
    'en',
    'fr',
    'es',
    'tr',
    'de',
    'it',
    'pt-BR',
    'pt-PT',
    'ur',
    'fa',
    'hi',
    'id',
    'ms',
    'ja',
    'ko',
    'zh-Hans',
    'zh-Hant',
    'ru',
    'bn',
    'vi',
    'th',
    'pl',
    'nl',
    'uk',
  };

  static const rows = _releaseActionLocaleRows;

  static String? resolve(String source, String localeTag) {
    final index = sources.indexOf(source);
    if (index < 0) return null;
    final tag = BilLocalePolicy.canonicalSupportedTag(localeTag);
    if (tag == null) return null;
    final row = rows[tag];
    if (row == null || row.length != sources.length) {
      throw StateError('Missing release-action copy for $tag.');
    }
    return row[index];
  }

  static String textForLocale(String source, Locale locale) =>
      resolve(source, BilLocalePolicy.canonicalTag(locale)) ?? source;

  static bool get balanced =>
      supported.length == 25 &&
      rows.keys.toSet().containsAll(supported) &&
      supported.containsAll(rows.keys) &&
      rows.values.every(
        (row) =>
            row.length == sources.length &&
            row.every((value) => value.trim().isNotEmpty),
      ) &&
      _sameValues(rows['en'], sources);

  static bool _sameValues(List<String>? left, List<String> right) {
    if (left == null || left.length != right.length) return false;
    for (var index = 0; index < right.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}
