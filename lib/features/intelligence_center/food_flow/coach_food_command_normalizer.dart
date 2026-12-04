import '../../../shared/utils/localized_number_input.dart';
import 'coach_food_catalog_adapter.dart';

// Catalog identity normalization drops punctuation. Keep declared decimal
// amounts intact while normalizing the surrounding command and food words.
String normalizeCoachFoodCommandClause(String clause, {String? localeTag}) =>
    clause
        .splitMapJoin(
          RegExp(r'[\d٠-٩۰-۹]+(?:[.,٫٬][\d٠-٩۰-۹]+)+'),
          onMatch: (match) {
            final amount = canonicalLocalizedNumberInput(
              match[0]!,
              localeTag: localeTag,
            );
            // Preserve the missing-quantity clarification path and the actual
            // food identity when grouping/decimal intent cannot be established.
            return ' ${amount ?? 'bilunresolvedquantity'} ';
          },
          onNonMatch: (part) => ' ${normalizeFoodConcept(part)} ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
