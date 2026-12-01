import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'bil_locale_policy.dart';

part 'runtime_copy_nutrition_goal_schedule_rows.dart';

/// Reviewed copy owned by the scheduled nutrition-goal editor.
///
/// Rows are positional so a missing label cannot silently fall back to
/// English in any of BIL's 25 production locales.
abstract final class NutritionGoalScheduleRuntimeCopy {
  static const scheduledGoals = 'Scheduled goals';
  static const goalsUnavailable = 'Goals unavailable';
  static const differentGoalsByDay = 'Different goals by day';
  static const goalsByMeal = 'Goals by meal';
  static const useDefaultGoal = 'Use default goal';
  static const useDefault = 'Use default';
  static const editGoal = 'Edit goal';
  static const calories = 'Calories';
  static const carbohydratesGrams = 'Carbohydrates (g)';
  static const proteinGrams = 'Protein (g)';
  static const fatGrams = 'Fat (g)';
  static const enterValidNumbers = 'Enter valid numbers';
  static const macroGramsMustMatchCalories = 'Macro grams must match calories';
  static const goalCouldNotBeSaved =
      'Could not save the goal. Your previous goal is unchanged.';
  static const save = 'Save';
  static const breakfast = 'Breakfast';
  static const lunch = 'Lunch';
  static const dinner = 'Dinner';
  static const snack = 'Snack';
  static const goalSummary =
      '{calories} kcal · {carbs} g C · {protein} g P · {fat} g F';

  static const gramsMode = 'Grams';
  static const percentMode = 'Percent of calories';
  static const carbohydratesPercent = 'Carbohydrates (%)';
  static const proteinPercent = 'Protein (%)';
  static const fatPercent = 'Fat (%)';
  static const percentMustTotal = 'Macro percentages must total 100%.';

  static const sources = <String>[
    scheduledGoals,
    goalsUnavailable,
    differentGoalsByDay,
    goalsByMeal,
    useDefaultGoal,
    useDefault,
    editGoal,
    calories,
    carbohydratesGrams,
    proteinGrams,
    fatGrams,
    enterValidNumbers,
    macroGramsMustMatchCalories,
    goalCouldNotBeSaved,
    save,
    breakfast,
    lunch,
    dinner,
    snack,
    goalSummary,
    gramsMode,
    percentMode,
    carbohydratesPercent,
    proteinPercent,
    fatPercent,
    percentMustTotal,
  ];

  static const supported = BilLocalePolicy.productionTags;

  static const rows = _nutritionGoalScheduleRows;

  static String? resolve(String source, String localeTag) {
    final index = sources.indexOf(source);
    if (index < 0) return null;
    final tag = BilLocalePolicy.canonicalSupportedTag(localeTag);
    if (tag == null) return null;
    final row = rows[tag];
    if (row == null || row.length != sources.length) {
      throw StateError('Missing scheduled-goal copy for $tag.');
    }
    return row[index];
  }

  static String text(String source, Locale locale) =>
      resolve(source, BilLocalePolicy.canonicalTag(locale)) ?? source;

  static String formatGoalSummary({
    required Locale locale,
    required num calories,
    required num carbs,
    required num protein,
    required num fat,
  }) => text(goalSummary, locale)
      .replaceAll('{calories}', formatNumber(calories, locale, maxDigits: 0))
      .replaceAll('{carbs}', formatNumber(carbs, locale))
      .replaceAll('{protein}', formatNumber(protein, locale))
      .replaceAll('{fat}', formatNumber(fat, locale));

  static String formatNumber(num value, Locale locale, {int maxDigits = 1}) {
    final digits = maxDigits == 0 || (value - value.round()).abs() < 0.05
        ? 0
        : maxDigits;
    return NumberFormat.decimalPatternDigits(
      locale: BilLocalePolicy.canonicalTag(locale),
      decimalDigits: digits,
    ).format(value);
  }

  static bool get balanced =>
      supported.length == 25 &&
      rows.keys.toSet().containsAll(supported) &&
      supported.containsAll(rows.keys) &&
      rows.values.every(
        (row) =>
            row.length == sources.length &&
            row.every((value) => value.trim().isNotEmpty) &&
            _samePlaceholders(row[sources.indexOf(goalSummary)], goalSummary),
      ) &&
      _sameValues(rows['en'], sources);

  static bool _sameValues(List<String>? left, List<String> right) {
    if (left == null || left.length != right.length) return false;
    for (var index = 0; index < right.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static bool _samePlaceholders(String localized, String source) {
    final pattern = RegExp(r'\{[^}]+\}');
    final localizedTokens = pattern
        .allMatches(localized)
        .map((match) => match.group(0))
        .toSet();
    final sourceTokens = pattern
        .allMatches(source)
        .map((match) => match.group(0))
        .toSet();
    return localizedTokens.length == sourceTokens.length &&
        localizedTokens.containsAll(sourceTokens);
  }
}
