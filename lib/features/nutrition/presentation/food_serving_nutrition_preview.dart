import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../commerce/presentation/premium_nutrition_glass.dart';
import '../domain/macro_energy_shares.dart';
import '../services/food_presentation_localizer.dart';

/// Previews the reviewed portion using the same nutrient evidence as the diary.
class FoodServingNutritionPreview extends ConsumerWidget {
  const FoodServingNutritionPreview({
    required this.name,
    required this.nutrients,
    required this.goal,
    this.goalDay,
    this.showName = true,
    super.key,
  });

  final String name;
  final Map<TrackedNutrient, double> nutrients;
  final NutritionGoalTarget? goal;
  final DateTime? goalDay;
  final bool showName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showPaid = ref
        .watch(premiumNutritionValueVisibilityProvider)
        .valuesVisible;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = context.strings.text;
    final numbers = NumberFormat.decimalPattern(locale)
      ..maximumFractionDigits = 1;
    final percentages = NumberFormat.decimalPercentPattern(
      locale: locale,
      decimalDigits: 1,
    );
    final calories = nutrients[TrackedNutrient.calories];
    final carbs = nutrients[TrackedNutrient.carbohydrates];
    final fat = nutrients[TrackedNutrient.fat];
    final protein = nutrients[TrackedNutrient.protein];
    final shares = showPaid
        ? macroEnergyShares(carbs: carbs, fat: fat, protein: protein)
        : null;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final selectedGoalDay = goalDay;
    final goalLabel = selectedGoalDay == null
        ? text('Daily goal')
        : '${text('Daily goal')} · ${MaterialLocalizations.of(context).formatShortDate(selectedGoalDay)}';
    final kcal = FoodPresentationLocalizer.servingUnit('kcal', locale);
    final grams = FoodPresentationLocalizer.servingUnit('g', locale);
    final extras = [
      for (final fact in _additionalFacts.entries)
        if (nutrients[fact.key] case final amount?) (fact.value, amount),
    ];

    double? goalShare(double? amount, double? target) {
      if (amount == null || target == null || target <= 0 || !target.isFinite) {
        return null;
      }
      final fraction = amount / target;
      return fraction.isFinite ? fraction : null;
    }

    final macros = [
      (
        label: text('Carbohydrates'),
        color: AppColors.carbs,
        amount: carbs,
        energy: shares?.carbs,
        target: goal?.carbsGrams,
      ),
      (
        label: text('Fat'),
        color: AppColors.fats,
        amount: fat,
        energy: shares?.fat,
        target: goal?.fatGrams,
      ),
      (
        label: text('Protein'),
        color: AppColors.protein,
        amount: protein,
        energy: shares?.protein,
        target: goal?.proteinGrams,
      ),
    ];
    final goals = [
      (
        label: text('Calories'),
        color: scheme.primary,
        share: goalShare(calories, goal?.calories),
      ),
      if (showPaid)
        for (final macro in macros)
          (
            label: macro.label,
            color: macro.color,
            share: goalShare(macro.amount, macro.target),
          ),
    ];
    final calorieRing = SizedBox.square(
      dimension: 92,
      child: CustomPaint(
        painter: _ServingEnergyRing(scheme.outlineVariant, shares),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                calories == null
                    ? text('Not available')
                    : '${numbers.format(calories)} $kcal',
                style: textTheme.titleMedium,
                key: const Key('serving-preview-calories'),
              ),
            ),
          ),
        ),
      ),
    );
    final macroLegend = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        for (final macro in macros)
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 5, end: 8),
                  child: Icon(Icons.circle, size: 8, color: macro.color),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(macro.label, style: textTheme.labelLarge),
                          Text(
                            macro.amount == null
                                ? text('Not available')
                                : '${numbers.format(macro.amount)} $grams',
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      if (macro.energy case final share?)
                        Text(
                          '${text('Calories')} · ${percentages.format(share)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showName) Text(name, style: textTheme.titleSmall),
        const SizedBox(height: 10),
        DecoratedBox(
          key: const Key('serving-preview-energy'),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (!showPaid) return Center(child: calorieRing);
                final labelScale =
                    MediaQuery.textScalerOf(context).scale(14) / 14;
                if (constraints.maxWidth < 220 * labelScale) {
                  return Column(
                    spacing: 12,
                    children: [calorieRing, macroLegend],
                  );
                }
                return Row(
                  spacing: 12,
                  children: [
                    calorieRing,
                    Expanded(child: macroLegend),
                  ],
                );
              },
            ),
          ),
        ),
        if (!showPaid) ...[
          const SizedBox(height: 8),
          PremiumNutritionGlass(
            compact: true,
            child: Text(text('Macronutrients')),
          ),
        ],
        if (goals.any((metric) => metric.share != null)) ...[
          const SizedBox(height: 16),
          Column(
            key: const Key('serving-preview-daily-goals'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(goalLabel, style: textTheme.titleSmall),
              LayoutBuilder(
                builder: (context, constraints) {
                  const spacing = 8.0;
                  final labelScale =
                      MediaQuery.textScalerOf(context).scale(14) / 14;
                  final stack =
                      goals.length == 1 ||
                      constraints.maxWidth < 208 * labelScale;
                  final width = stack
                      ? constraints.maxWidth
                      : (constraints.maxWidth - spacing) / 2;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final metric in goals)
                        SizedBox(
                          width: width,
                          child: _ServingGoalTile(
                            label: metric.label,
                            share: metric.share,
                            shareText: metric.share == null
                                ? text('Not available')
                                : percentages.format(metric.share!),
                            color: metric.color,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ],
        ExpansionTile(
          key: const Key('serving-preview-nutrition-facts'),
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(
            FoodPresentationLocalizer.label('nutritionFacts', locale),
          ),
          children: [
            if (extras.isEmpty)
              Text(
                FoodPresentationLocalizer.label(
                  'noAdditionalNutrients',
                  locale,
                ),
              )
            else if (!showPaid)
              PremiumNutritionGlass(
                compact: true,
                child: Text(text('Nutrition')),
              )
            else
              for (final (fact, amount) in extras)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${text(fact.$1)} · ${numbers.format(amount)} '
                    '${FoodPresentationLocalizer.servingUnit(fact.$2, locale)}',
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

class _ServingGoalTile extends StatelessWidget {
  const _ServingGoalTile({
    required this.label,
    required this.share,
    required this.shareText,
    required this.color,
  });

  final String label;
  final double? share;
  final String shareText;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = share;
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(label, style: theme.textTheme.labelMedium),
              Text(
                shareText,
                style: fraction == null
                    ? theme.textTheme.bodySmall
                    : theme.textTheme.titleSmall,
              ),
              if (fraction != null)
                ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 4,
                    color: color,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

const _additionalFacts = {
  TrackedNutrient.fiber: ('Fiber', 'g'),
  TrackedNutrient.sugar: ('Sugar', 'g'),
  TrackedNutrient.sodium: ('Sodium', 'mg'),
  TrackedNutrient.potassium: ('Potassium', 'mg'),
  TrackedNutrient.calcium: ('Calcium', 'mg'),
  TrackedNutrient.magnesium: ('Magnesium', 'mg'),
  TrackedNutrient.phosphorus: ('Phosphorus', 'mg'),
};

class _ServingEnergyRing extends CustomPainter {
  const _ServingEnergyRing(this.track, this.shares);

  final Color track;
  final ({double carbs, double fat, double protein})? shares;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 6.0;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - width / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = track;
    canvas.drawCircle(center, radius, paint);
    final distribution = shares;
    if (distribution == null) return;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    var start = -math.pi / 2;
    for (final (share, color) in [
      (distribution.carbs, AppColors.carbs),
      (distribution.fat, AppColors.fats),
      (distribution.protein, AppColors.protein),
    ]) {
      final sweep = share * 2 * math.pi;
      canvas.drawArc(bounds, start, sweep, false, paint..color = color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_ServingEnergyRing oldDelegate) =>
      track != oldDelegate.track || shares != oldDelegate.shares;
}
