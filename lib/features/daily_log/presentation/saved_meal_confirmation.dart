import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/meal_food_evidence.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../commerce/presentation/premium_nutrition_glass.dart';
import '../../intelligence_center/domain/food_v2/coach_food_v2.dart';
import '../../../shared/widgets/bil_pearl_material.dart';

/// A read-back failure cannot turn an already committed write into a failure.
Future<List<MealItem?>> readSavedMealReceiptItems(
  MealRepository repository,
  int mealId, {
  required int expectedCount,
}) async {
  try {
    final rows = await repository.getMealItems(mealId);
    if (rows.length == expectedCount) return rows;
  } on Object {
    // Omit unverifiable values and keep the ordinary save acknowledgement.
  }
  return List<MealItem?>.filled(expectedCount, null);
}

@immutable
final class SavedMealFoodSummary {
  const SavedMealFoodSummary({
    required this.name,
    required this.portion,
    this.detailLabel,
    this.calories,
    this.carbohydrates,
    this.protein,
    this.fat,
    this.saturatedFat,
    this.sourceLabel,
  });

  factory SavedMealFoodSummary.fromMealItem({
    required MealItem? item,
    required String name,
    required String portion,
    String? detailLabel,
    String? sourceLabel,
  }) {
    final evidence = item == null ? null : MealFoodEvidence.read(item);
    return SavedMealFoodSummary(
      name: name,
      portion: portion,
      detailLabel: detailLabel,
      sourceLabel: sourceLabel,
      calories: evidence?.value(TrackedNutrient.calories),
      carbohydrates: evidence?.value(TrackedNutrient.carbohydrates),
      protein: evidence?.value(TrackedNutrient.protein),
      fat: evidence?.value(TrackedNutrient.fat),
      saturatedFat: evidence?.fullValue(FoodNutrient.saturatedFat),
    );
  }

  final String name;
  final String portion;
  final String? detailLabel;
  final double? calories;
  final double? carbohydrates;
  final double? protein;
  final double? fat;
  final double? saturatedFat;
  final String? sourceLabel;
}

@immutable
final class SavedMealConfirmation {
  const SavedMealConfirmation({
    required this.meal,
    required this.date,
    required this.items,
  });

  final String meal;
  final String date;
  final List<SavedMealFoodSummary> items;
}

/// A route-local, non-modal receipt for a food write that already committed.
/// Callers own its short-lived state; opening a route never recreates a receipt.
class SavedMealConfirmationCard extends ConsumerWidget {
  const SavedMealConfirmationCard({
    required this.receipt,
    this.onDismiss,
    super.key,
  });

  final SavedMealConfirmation receipt;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final showMacros = ref
        .watch(premiumNutritionValueVisibilityProvider)
        .valuesVisible;
    final totals = (
      calories: _total(receipt.items.map((item) => item.calories)),
      carbohydrates: showMacros
          ? _total(receipt.items.map((item) => item.carbohydrates))
          : null,
      protein: showMacros
          ? _total(receipt.items.map((item) => item.protein))
          : null,
      fat: showMacros ? _total(receipt.items.map((item) => item.fat)) : null,
    );
    final semanticParts = <String>[
      context.strings.text('Added to diary'),
      receipt.meal,
      receipt.date,
      for (final item in receipt.items)
        '${item.name}, ${item.portion}${item.detailLabel == null ? '' : ', ${item.detailLabel}'}${item.sourceLabel == null ? '' : ', ${item.sourceLabel}'}',
      if (totals.calories case final value?) '${_number(value)} kcal',
      if (totals.carbohydrates case final value?)
        '${_number(value)} ${context.strings.text('Carbs')}',
      if (totals.protein case final value?)
        '${_number(value)} ${context.strings.text('Protein')}',
      if (totals.fat case final value?)
        '${_number(value)} ${context.strings.text('Fat')}',
    ];

    return Semantics(
      key: const Key('saved-meal-confirmation'),
      container: true,
      liveRegion: true,
      label: semanticParts.join('. '),
      child: BilPearlMaterialCard(
        margin: EdgeInsets.zero,
        color: colors.surfaceContainerHigh,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.primary.withValues(alpha: .30)),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 2, end: 10),
                    child: Icon(
                      Icons.check_circle_rounded,
                      color: colors.primary,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.strings.text('Added to diary'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${receipt.meal} · ${receipt.date}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onDismiss != null)
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      visualDensity: VisualDensity.compact,
                      onPressed: onDismiss,
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (final item in receipt.items)
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 4),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 2,
                    children: [
                      Text(
                        item.name,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        item.portion,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (item.detailLabel case final detail?)
                        Text(
                          detail,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (item.sourceLabel case final label?)
                        Text(
                          label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              if (totals.calories != null ||
                  totals.carbohydrates != null ||
                  totals.protein != null ||
                  totals.fat != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (totals.calories case final value?)
                      _Metric(
                        label: context.strings.text('Calories'),
                        value: '${_number(value)} kcal',
                      ),
                    if (totals.carbohydrates case final value?)
                      _Metric(
                        label: context.strings.text('Carbs'),
                        value: '${_number(value)} g',
                      ),
                    if (totals.protein case final value?)
                      _Metric(
                        label: context.strings.text('Protein'),
                        value: '${_number(value)} g',
                      ),
                    if (totals.fat case final value?)
                      _Metric(
                        label: context.strings.text('Fat'),
                        value: '${_number(value)} g',
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          '$label · $value',
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(color: colors.onSurface),
        ),
      ),
    );
  }
}

double? _total(Iterable<double?> values) {
  final rows = values.toList(growable: false);
  if (rows.isEmpty || rows.any((value) => value == null || !value.isFinite)) {
    return null;
  }
  return rows.fold<double>(0, (sum, value) => sum + value!);
}

String _number(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);
