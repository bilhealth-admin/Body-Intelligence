import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../../data/database/app_database.dart';
import '../../../data/database/stored_printed_label_nutrition.dart';
import '../../commerce/presentation/premium_nutrition_glass.dart';
import '../services/food_unit_engine.dart';
import 'nutrition_copy.dart';

/// A read-only projection of independently printed net carbohydrate.
/// Explicit mass conversion is allowed; volume/count never acquire a density.
double? printedLabelNetForQuantity(
  Food food, {
  required double? quantity,
  required String unit,
}) {
  final label = StoredPrintedLabelNutrition.readFood(food);
  final net = label?.netCarbohydratesGrams;
  if (label == null ||
      net == null ||
      quantity == null ||
      !quantity.isFinite ||
      quantity <= 0 ||
      quantity > 100000) {
    return null;
  }
  final entered = unit.trim().toLowerCase();
  final basis = label.basisUnit;
  double? basisAmount;
  if (entered == basis) {
    basisAmount = quantity;
  } else if (basis == 'g') {
    final mass = FoodUnitEngine.tryParse(entered);
    if (mass != null) basisAmount = FoodUnitEngine.toGrams(quantity, mass);
    if (const {
      'mg',
      'milligram',
      'milligrams',
      'ملغ',
      'مجم',
    }.contains(entered)) {
      basisAmount = quantity / 1000;
    }
  } else if (basis == 'ml' &&
      const {'مل', 'مليلتر', 'milliliter', 'milliliters'}.contains(entered)) {
    basisAmount = quantity;
  }
  if (basisAmount == null ||
      !basisAmount.isFinite ||
      basisAmount <= 0 ||
      basisAmount > 100000) {
    return null;
  }
  final result = net * basisAmount / label.basisQuantity;
  return result.isFinite && result >= 0 ? result : null;
}

/// Adds no fields for an absent/stale/mismatched label. Total carbohydrate and
/// measured/Gemini nutrient widgets remain owned by their existing surfaces.
class ConfirmedPrintedLabelFacts extends StatelessWidget {
  const ConfirmedPrintedLabelFacts({
    super.key,
    required this.food,
    required this.quantity,
    required this.unit,
    this.displayedName,
  });
  final Food food;
  final double? quantity;
  final String unit;

  /// Supply only when this name is already displayed in the same surface.
  final String? displayedName;

  @override
  Widget build(BuildContext context) {
    final label = StoredPrintedLabelNutrition.readFood(food);
    if (label == null) return const SizedBox.shrink();
    final preparation = label.preparationState;
    final duplicatePreparation =
        preparation != null &&
        displayedName != null &&
        RegExp(
          '(?:^|[^\\p{L}\\p{N}])${RegExp.escape(preparation)}(?:\$|[^\\p{L}\\p{N}])',
          unicode: true,
          caseSensitive: false,
        ).hasMatch(displayedName!);
    final showPreparation = preparation != null && !duplicatePreparation;
    if (label.netCarbohydratesGrams == null && !showPreparation) {
      return const SizedBox.shrink();
    }
    String text(String en, String ar) => nutritionText(context, en, ar);
    final net = printedLabelNetForQuantity(
      food,
      quantity: quantity,
      unit: unit,
    );
    final locale = Localizations.localeOf(context).toLanguageTag();
    final number = NumberFormat('0.##########', locale);
    return Padding(
      key: const Key('confirmed-printed-label-facts'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text('Reviewed printed label', 'الملصق المطبوع بعد المراجعة'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (showPreparation)
            Text(
              '${text('Preparation', 'حالة التحضير')}: $preparation',
              key: const Key('printed-label-facts-preparation'),
            ),
          if (label.netCarbohydratesGrams != null) ...[
            Text(
              text(
                'Printed net/available carbohydrates',
                'صافي الكربوهيدرات المتاحة المطبوع',
              ),
            ),
            if (net == null)
              Text(
                text(
                  'Not available for this quantity',
                  'غير متوفر لهذه الكمية',
                ),
              )
            else ...[
              Text(
                '${text('For selected quantity', 'للكمية المحددة')}: ${number.format(quantity)} $unit',
              ),
              PremiumNutritionGlass(
                compact: true,
                showLabel: false,
                borderRadius: 8,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    '${number.format(net)} g',
                    key: const Key('printed-label-facts-net-value'),
                    textDirection: TextDirection.ltr,
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
