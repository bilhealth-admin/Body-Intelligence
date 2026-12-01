import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../../../shared/widgets/bil_striped_progress.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import '../../../data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/runtime_copy.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../commerce/presentation/premium_nutrition_glass.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../commerce/domain/commerce_entitlement.dart';
import '../../commerce/domain/subscription_state.dart';
import '../../nutrition/domain/macro_energy_shares.dart';
import '../../nutrition/presentation/nutrition_macro_palette.dart';
import '../../settings/premium_meal_features_page.dart';
import 'daily_log_nutrition_evidence.dart';
import 'macro_value_formatter.dart';

export '../../nutrition/presentation/nutrition_macro_palette.dart';

part 'daily_log_summary_locale_copy.dart';
part 'daily_log_summary_metrics.dart';
part 'daily_log_meal_summary.dart';
part 'daily_log_calorie_macro_ring.dart';
part 'daily_log_macro_mode_button.dart';

class DiaryDateNavigator extends StatelessWidget {
  const DiaryDateNavigator({
    super.key,
    required this.date,
    required this.arabic,
    this.onBack,
    this.today,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
    this.todayHeader = false,
    this.onProfile,
  });

  final DateTime date;
  final DateTime? today;
  final bool arabic;
  final VoidCallback? onBack;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onPick;
  final bool todayHeader;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    final isToday = DateUtils.isSameDay(date, today ?? DateTime.now());
    final material = MaterialLocalizations.of(context);
    final semanticLabel = isToday
        ? _summaryText(context, 'today')
        : material.formatFullDate(date);
    final visualLabel = isToday
        ? semanticLabel
        : material
              .formatCompactDate(date)
              // Compact numeric dates are laid out LTR inside the header.
              .replaceAll(RegExp(r'[\u061C\u200E\u200F]'), '');
    final scheme = Theme.of(context).colorScheme;
    const controlSize = 48.0;
    const arrowSurfaceSize = 32.0;

    Widget arrow(IconData icon) => BilCrystalArrow(
      extent: arrowSurfaceSize,
      reserveSpace: true,
      child: Icon(icon, size: 18),
    );

    final arrowButtonStyle = IconButton.styleFrom(
      foregroundColor: scheme.onSurface,
      minimumSize: const Size.square(controlSize),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
    );
    final dateButton = TextButton(
      key: const Key('daily-log-date-picker'),
      onPressed: onPick,
      style: TextButton.styleFrom(
        foregroundColor: scheme.onSurface,
        minimumSize: const Size(92, 48),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Directionality(
              textDirection: isToday
                  ? Directionality.of(context)
                  : TextDirection.ltr,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  visualLabel,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: todayHeader ? (isToday ? 24 : 20) : 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.25,
                  ),
                ),
              ),
            ),
          ),
          arrow(Icons.keyboard_arrow_down_rounded),
        ],
      ),
    );
    final back = onBack != null
        ? IconButton(
            key: const Key('daily-log-back'),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: onBack,
            style: arrowButtonStyle,
            icon: arrow(Icons.chevron_left_rounded),
          )
        : const SizedBox(width: controlSize);
    final previous = IconButton(
      key: const Key('daily-log-previous'),
      tooltip: _summaryText(context, 'previous'),
      onPressed: onPrevious,
      // Material chevrons mirror themselves with Directionality. Selecting an
      // RTL-specific glyph here mirrored it a second time, so the Arabic
      // previous/next controls appeared to move in the opposite direction.
      style: arrowButtonStyle,
      icon: arrow(Icons.chevron_left_rounded),
    );
    final next = IconButton(
      key: const Key('daily-log-next'),
      tooltip: _summaryText(context, 'next'),
      onPressed: onNext,
      style: arrowButtonStyle,
      icon: arrow(Icons.chevron_right_rounded),
    );
    if (todayHeader && onProfile != null) {
      return RepaintBoundary(
        key: const Key('daily-log-date-bar'),
        child: Semantics(
          container: true,
          label: semanticLabel,
          customSemanticsActions: {
            if (onPrevious != null)
              CustomSemanticsAction(label: _summaryText(context, 'previous')):
                  onPrevious!,
            if (onNext != null)
              CustomSemanticsAction(label: _summaryText(context, 'next')):
                  onNext!,
          },
          child: SizedBox(
            height: 66,
            child: Row(
              children: [
                if (onBack != null)
                  IconButton(
                    key: const Key('daily-log-back'),
                    tooltip: material.backButtonTooltip,
                    onPressed: onBack,
                    style: arrowButtonStyle,
                    icon: const BackButtonIcon(),
                  ),
                Expanded(
                  child: TextButton(
                    key: const Key('daily-log-date-picker'),
                    onPressed: onPick,
                    style: TextButton.styleFrom(
                      alignment: AlignmentDirectional.centerStart,
                      foregroundColor: scheme.onSurface,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              visualLabel,
                              maxLines: 1,
                              textDirection: isToday
                                  ? Directionality.of(context)
                                  : TextDirection.ltr,
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: scheme.onSurface,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  key: const Key('daily-log-profile'),
                  onPressed: onProfile,
                  tooltip: context.strings.get('profile'),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    foregroundColor: scheme.onSurface,
                    backgroundColor: scheme.onSurface.withValues(alpha: .045),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.person_outline_rounded, size: 23),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return RepaintBoundary(
      key: const Key('daily-log-date-bar'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final large =
              todayHeader && MediaQuery.textScalerOf(context).scale(1) > 1.4;
          final navigation = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: controlSize, child: previous),
              const SizedBox(width: 8),
              SizedBox(width: controlSize, child: next),
            ],
          );
          return Semantics(
            container: true,
            label: semanticLabel,
            child: SizedBox(
              height: large ? 112 : 56,
              child: todayHeader
                  ? (large
                        ? Column(
                            children: [
                              SizedBox(
                                height: 56,
                                child: Row(
                                  children: [
                                    if (onBack != null) ...[
                                      SizedBox(width: controlSize, child: back),
                                      const SizedBox(width: 8),
                                    ],
                                    Expanded(child: dateButton),
                                  ],
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: navigation,
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              if (onBack != null) ...[
                                SizedBox(width: controlSize, child: back),
                                const SizedBox(width: 8),
                              ],
                              Expanded(child: dateButton),
                              const SizedBox(width: 8),
                              navigation,
                            ],
                          ))
                  : Row(
                      children: [
                        SizedBox(width: controlSize, child: back),
                        SizedBox(width: controlSize, child: previous),
                        Expanded(child: dateButton),
                        SizedBox(width: controlSize, child: next),
                        const SizedBox(width: controlSize),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}

enum _DailyMacroMode { energyShare, grams, gramsLeft }

Color _summaryErrorInk(ColorScheme scheme) =>
    Color.lerp(scheme.error, scheme.onSurface, 0.36)!;

class DailyLogSnapshot extends ConsumerStatefulWidget {
  const DailyLogSnapshot({
    super.key,
    required this.arabic,
    required this.meals,
    required this.water,
    this.calorieGoal,
    this.carbsGoal,
    this.proteinGoal,
    this.fatGoal,
    this.loading = false,
  });

  final bool arabic;
  final List<MealWithItems> meals;
  final List<WaterEntry> water;
  final double? calorieGoal;
  final double? carbsGoal;
  final double? proteinGoal;
  final double? fatGoal;
  final bool loading;

  @override
  ConsumerState<DailyLogSnapshot> createState() => _DailyLogSnapshotState();
}

class _DailyLogSnapshotState extends ConsumerState<DailyLogSnapshot> {
  _DailyMacroMode _macroMode = _DailyMacroMode.grams;

  @override
  Widget build(BuildContext context) {
    final showModeButton =
        !widget.loading &&
        ref.watch(
          premiumNutritionValueVisibilityProvider.select(
            (state) => state.valuesVisible,
          ),
        );
    final evidence = DailyLogNutritionEvidence.forMeals(widget.meals);
    double? total(TrackedNutrient nutrient) =>
        evidence.total(nutrient, emptyAsZero: true);
    final calories = total(TrackedNutrient.calories);
    final protein = total(TrackedNutrient.protein);
    final carbs = total(TrackedNutrient.carbohydrates);
    final fat = total(TrackedNutrient.fat);
    final scheme = Theme.of(context).colorScheme;
    final calorieGoal = widget.calorieGoal;
    final hasGoal =
        calorieGoal != null && calorieGoal.isFinite && calorieGoal > 0;
    final remaining = hasGoal && calories != null
        ? calorieGoal - calories
        : null;
    final showEnergyShare =
        showModeButton && _macroMode == _DailyMacroMode.energyShare;
    final emptyDiary =
        !widget.loading && widget.meals.every((meal) => meal.items.isEmpty);
    final shares = showEnergyShare
        ? macroEnergyShares(carbs: carbs, fat: fat, protein: protein)
        : null;
    final macroMetrics = [
      _MacroMetric(
        color: const Color(0xFF0A8F88),
        grams: carbs,
        goal: widget.carbsGoal,
        label: _summaryText(context, 'carbs'),
        nutrientKey: 'carbs',
        loading: widget.loading,
        mode: _macroMode,
        energyShare: shares?.carbs ?? (emptyDiary ? 0.0 : null),
      ),
      _MacroMetric(
        color: const Color(0xFF6F1096),
        grams: fat,
        goal: widget.fatGoal,
        label: _summaryText(context, 'fat'),
        nutrientKey: 'fat',
        loading: widget.loading,
        mode: _macroMode,
        energyShare: shares?.fat ?? (emptyDiary ? 0.0 : null),
      ),
      _MacroMetric(
        color: const Color(0xFFC56A00),
        grams: protein,
        goal: widget.proteinGoal,
        label: _summaryText(context, 'proteinShort'),
        nutrientKey: 'protein',
        loading: widget.loading,
        mode: _macroMode,
        energyShare: shares?.protein ?? (emptyDiary ? 0.0 : null),
      ),
    ];
    Widget surface(String name, double minHeight, Widget child) => Container(
      key: Key('daily-summary-$name-card'),
      constraints: BoxConstraints(minHeight: minHeight),
      alignment: AlignmentDirectional.centerStart,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );
    return Column(
      key: const Key('daily-log-compact-summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        surface(
          'calories',
          111,
          _CalorieSummary(
            calories: calories,
            calorieGoal: calorieGoal,
            remaining: remaining,
            loading: widget.loading,
          ),
        ),
        const SizedBox(height: 8),
        surface(
          'macros',
          107,
          LayoutBuilder(
            builder: (context, constraints) {
              const controlExtent = 48.0;
              const controlSpacing = 8.0;
              final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
              final fieldsWidth =
                  constraints.maxWidth -
                  (showModeButton ? controlExtent + controlSpacing : 0);
              final modeButton = showModeButton
                  ? _MacroModeButton(
                      mode: _macroMode,
                      extent: controlExtent,
                      onPressed: () => setState(() {
                        final modes = _DailyMacroMode.values;
                        _macroMode =
                            modes[(_macroMode.index + 1) % modes.length];
                      }),
                    )
                  : null;
              final fields = PremiumNutritionFieldsGroup(
                key: const Key('daily-log-summary-macros-glass'),
                child: largeText || fieldsWidth < 224
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: macroMetrics,
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          for (final metric in macroMetrics)
                            Expanded(child: metric),
                        ],
                      ),
              );
              return Semantics(
                container: true,
                label: _summaryText(context, 'macros'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (modeButton == null)
                      fields
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: controlSpacing,
                        children: [
                          Expanded(child: fields),
                          modeButton,
                        ],
                      ),
                    if (showEnergyShare && (shares != null || emptyDiary)) ...[
                      const SizedBox(height: 8),
                      _MacroEnergyTrack(metrics: macroMetrics),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CalorieSummary extends StatelessWidget {
  const _CalorieSummary({
    required this.calories,
    required this.calorieGoal,
    required this.remaining,
    required this.loading,
  });

  final double? calories;
  final double? calorieGoal;
  final double? remaining;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final numberStyle = theme.textTheme.titleLarge?.copyWith(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    );
    final supportingStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      color: scheme.onSurfaceVariant,
    );
    final goal =
        calorieGoal != null && calorieGoal!.isFinite && calorieGoal! > 0;
    final unit = _summaryText(context, 'kcal');
    // Isolate an RTL unit from the adjacent consumed/goal number sequence.
    final displayUnit = Directionality.of(context) == TextDirection.rtl
        ? '\u2068$unit\u2069'
        : unit;
    final status = calories == null
        ? context.strings.text('Unavailable')
        : !goal
        ? _summaryText(context, 'noGoal')
        : remaining! >= 0
        ? '${remaining!.round()} ${_summaryText(context, 'kcal')} ${_summaryText(context, 'remaining')}'
        : '${(-remaining!).round()} ${_summaryText(context, 'kcal')} ${_summaryText(context, 'over')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _summaryText(context, 'calories'),
          style: theme.textTheme.titleMedium?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final values = <Widget>[
              if (loading)
                Text(
                  key: const Key('daily-summary-calories-loading'),
                  '—',
                  style: numberStyle,
                )
              else
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '${calories?.round() ?? '—'} '),
                      TextSpan(text: displayUnit),
                      if (goal)
                        TextSpan(
                          text: ' / ${calorieGoal!.round()}',
                          style: supportingStyle,
                        ),
                    ],
                  ),
                  key: const Key('daily-summary-calories-value'),
                  textDirection: TextDirection.ltr,
                  style: numberStyle,
                ),
              Text.rich(
                TextSpan(
                  children: [
                    if (!loading && goal && remaining != null) ...[
                      TextSpan(
                        text: '${remaining!.abs().round()} ',
                        style: numberStyle?.copyWith(
                          color: remaining! < 0
                              ? _summaryErrorInk(scheme)
                              : scheme.onSurface,
                        ),
                      ),
                      TextSpan(
                        text: _summaryText(
                          context,
                          remaining! >= 0 ? 'remaining' : 'over',
                        ),
                      ),
                    ] else
                      TextSpan(text: loading ? '…' : status),
                  ],
                ),
                key: const Key('daily-summary-calories-status'),
                semanticsLabel: loading ? '…' : status,
                maxLines: 2,
                style: supportingStyle?.copyWith(
                  color: goal && remaining != null && remaining! < 0
                      ? _summaryErrorInk(scheme)
                      : scheme.onSurfaceVariant,
                ),
              ),
            ];
            if (constraints.maxWidth < 300 ||
                MediaQuery.textScalerOf(context).scale(1) > 1.3) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  values.first,
                  const SizedBox(height: 4),
                  values.last,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: values.first),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: values.last,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: ExcludeSemantics(
            excluding: loading || calories == null || !goal,
            child: BilStripedProgress(
              tone: BilProgressTone.calories,
              child: LinearProgressIndicator(
                key: const Key('daily-summary-calories-progress'),
                minHeight: 5,
                value: loading || !goal || calories == null
                    ? 0
                    : (calories! / calorieGoal!).clamp(0.0, 1.0).toDouble(),
                backgroundColor: scheme.surfaceContainerHighest,
                color: goal && remaining != null && remaining! < 0
                    ? scheme.error
                    : scheme.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
