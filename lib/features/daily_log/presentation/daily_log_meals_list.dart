import '../../../shared/widgets/bil_pearl_popup_menu.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/theme/bil_semantic_icons.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/meal_food_evidence.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../../shared/widgets/actionable_error_state.dart';
import '../../foods/providers/food_provider.dart' show mealRepositoryProvider;
import '../../settings/premium_meal_features_page.dart';
import '../../nutrition/services/food_presentation_localizer.dart';
import '../../nutrition/presentation/meal_copy_page.dart';
import '../../commerce/presentation/premium_nutrition_glass.dart';
import '../providers/daily_log_provider.dart';
import '../providers/diary_meal_slots_provider.dart';
import '../domain/diary_meal_slot.dart';
import '../domain/food_log_meal_selector.dart';
import 'daily_log_nutrition_evidence.dart';
import 'meal_item_evidence_presenter.dart';
import 'macro_value_formatter.dart';

part 'daily_log_meal_detail_items.dart';
part 'daily_log_compact_meal_row.dart';

final _previousDiaryMealsProvider = StreamProvider.autoDispose
    .family<List<MealWithItems>, DateTime>(
      (ref, date) =>
          ref.watch(mealRepositoryProvider).watchRecentMealsBefore(date),
    );

class DailyMealsList extends ConsumerWidget {
  const DailyMealsList({
    super.key,
    required this.arabic,
    required this.meals,
    this.showEmptyMealSlots = true,
    this.showFoodInsights = true,
    this.showFoodTimestamps = false,
    this.useNetCarbs = false,
    this.dailyGoal,
    this.mealGoals = const {},
    this.mealCalorieGoals = const {},
    this.mealMacroDisplay,
    this.compactRows = false,
    this.previousMealCopyDate,
    required this.onAdd,
    this.onQuickAdd,
    this.onQuickMacroAdd,
    required this.onEdit,
    required this.onActions,
  });

  final bool arabic;
  final AsyncValue<List<MealWithItems>> meals;
  final bool showEmptyMealSlots;
  final bool showFoodInsights;
  final bool showFoodTimestamps;
  final bool useNetCarbs;
  final NutritionGoalTarget? dailyGoal;
  final Map<String, NutritionGoalTarget> mealGoals;
  final Map<String, double> mealCalorieGoals;
  final MealMacroDisplay? mealMacroDisplay;
  final bool compactRows;
  final DateTime? previousMealCopyDate;
  final ValueChanged<String> onAdd;
  final ValueChanged<String>? onQuickAdd;
  final void Function(String mealType, String mealName)? onQuickMacroAdd;
  final Future<void> Function(MealItem item, Food food) onEdit;
  final Future<void> Function(MealItem item, Food? food) onActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mealNames = ref.watch(diaryMealNamesProvider);
    final savedSlots = ref.watch(diaryMealSlotsProvider);
    // A date switch invalidates this stream. Keep the meal slots in place
    // while the new day arrives instead of replacing the Today surface with
    // a page-level progress indicator. The skeleton deliberately contains no
    // previous-day values, so the new date cannot display stale meals.
    if (meals.isLoading || mealNames.isLoading) {
      return const _DiaryMealsSkeleton();
    }
    if (meals.hasError) {
      return ActionableErrorState(
        title: context.strings.text('Meals unavailable'),
        onRetry: () => ref.invalidate(dailyMealsProvider),
      );
    }
    if (mealNames.hasError) {
      return ActionableErrorState(
        title: context.strings.text('Meal names could not be loaded.'),
        onRetry: () => ref.invalidate(diaryMealNamesProvider),
      );
    }
    final rows = meals.value ?? const <MealWithItems>[];
    final configuredNames = mealNames.value;
    final layout = savedSlots.isLoading ? null : savedSlots.asData?.value;
    final definitions =
        layout ??
        [
          for (final (index, id) in legacyDiaryMealSlotIds.indexed)
            DiaryMealSlot(
              id: id,
              name: configuredNames != null && index < configuredNames.length
                  ? configuredNames[index]
                  : null,
            ),
        ];
    final configuredIds = definitions.map((slot) => slot.id).toSet();
    final byType = <String, MealWithItems>{
      for (final meal in rows) meal.meal.type: meal,
    };
    final slots = <({DiaryMealSlot definition, MealWithItems? meal})>[
      for (final slot in definitions)
        if (byType[slot.id]?.items.isNotEmpty == true ||
            (showEmptyMealSlots && slot.showWhenEmpty))
          (definition: slot, meal: byType[slot.id]),
      for (final meal in rows)
        if (!configuredIds.contains(meal.meal.type))
          (
            definition: DiaryMealSlot(
              id: meal.meal.type,
              archived: true,
              name: meal.meal.name == meal.meal.type ? null : meal.meal.name,
            ),
            meal: meal,
          ),
    ];
    if (slots.isEmpty) {
      final first = definitions.firstWhere((slot) => !slot.archived);
      return _DiaryEmptyMeals(onAdd: () => onAdd(first.id));
    }
    final copyDate = previousMealCopyDate;
    final previousByType = <String, MealWithItems>{};
    ValueChanged<MealWithItems>? reviewPrevious;
    if (compactRows &&
        copyDate != null &&
        slots.any((slot) => slot.meal?.items.isNotEmpty != true)) {
      final destination = DateUtils.dateOnly(copyDate);
      final repository = ref.watch(mealRepositoryProvider);
      final previous = ref.watch(_previousDiaryMealsProvider(destination));
      if (!previous.isLoading) {
        for (final row in previous.asData?.value ?? const <MealWithItems>[]) {
          if (row.items.isNotEmpty) previousByType[row.meal.type] = row;
        }
      }
      reviewPrevious = (source) {
        if (!context.mounted ||
            !identical(repository, ref.read(mealRepositoryProvider)) ||
            !DateUtils.isSameDay(
              destination,
              ref.read(selectedLogDateProvider),
            )) {
          return;
        }
        Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) =>
                MealCopyPage(source: source, initialDate: destination),
          ),
        );
      };
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final slot in slots) ...[
          if (compactRows)
            _DiaryCompactMealRow(
              key: Key('daily-meal-card-${slot.definition.id}'),
              type: slot.definition.id,
              title: _resolvedMealName(context, mealNames, slot.definition),
              meal: slot.meal,
              previousMeal: slot.meal?.items.isNotEmpty == true
                  ? null
                  : previousByType[slot.definition.id],
              onReviewPrevious: reviewPrevious,
              onOpen: () => onAdd(slot.definition.id),
              onQuickAdd: onQuickAdd == null || slot.definition.archived
                  ? null
                  : () => onQuickAdd!(slot.definition.id),
              onQuickMacroAdd:
                  onQuickMacroAdd == null ||
                      !slot.definition.isLegacy ||
                      slot.definition.archived
                  ? null
                  : (title) => onQuickMacroAdd!(slot.definition.id, title),
              calorieGoalOnly:
                  mealGoals[slot.definition.id] == null &&
                  mealCalorieGoals[slot.definition.id] != null,
            )
          else
            _DiaryMealCard(
              key: Key('daily-meal-card-${slot.definition.id}'),
              type: slot.definition.id,
              title: _resolvedMealName(context, mealNames, slot.definition),
              meal: slot.meal,
              showFoodInsights: showFoodInsights,
              showFoodTimestamps: showFoodTimestamps,
              useNetCarbs: useNetCarbs,
              dailyGoal: dailyGoal,
              mealGoal: mealGoals[slot.definition.id],
              calorieGoal:
                  mealGoals[slot.definition.id]?.calories ??
                  mealCalorieGoals[slot.definition.id],
              macroDisplay: mealMacroDisplay,
              onAdd: slot.definition.archived
                  ? null
                  : () => onAdd(slot.definition.id),
              onEdit: onEdit,
              onActions: onActions,
            ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  String _resolvedMealName(
    BuildContext context,
    AsyncValue<List<String?>> names,
    DiaryMealSlot slot,
  ) {
    final configured = names.isLoading ? null : names.asData?.value;
    return configuredFoodLogMealName(slot.id, configured) ??
        slot.displayName ??
        context.strings.text(foodLogMealTitle(slot.id));
  }
}

class _DiaryMealsSkeleton extends StatelessWidget {
  const _DiaryMealsSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const types = ['Breakfast', 'Lunch', 'Dinner', 'Snack'];
    return Column(
      key: const Key('daily-meal-loading-skeleton'),
      children: [
        for (final type in types) ...[
          Container(
            height: 68,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(20),
            ),
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    context.strings.text(type),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '—',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _DiaryMealCard extends StatelessWidget {
  const _DiaryMealCard({
    super.key,
    required this.type,
    required this.title,
    required this.meal,
    required this.showFoodInsights,
    required this.showFoodTimestamps,
    required this.useNetCarbs,
    required this.dailyGoal,
    required this.mealGoal,
    required this.calorieGoal,
    required this.macroDisplay,
    required this.onAdd,
    required this.onEdit,
    required this.onActions,
  });

  final String type;
  final String title;
  final MealWithItems? meal;
  final bool showFoodInsights;
  final bool showFoodTimestamps;
  final bool useNetCarbs;
  final NutritionGoalTarget? dailyGoal;
  final NutritionGoalTarget? mealGoal;
  final double? calorieGoal;
  final MealMacroDisplay? macroDisplay;
  final VoidCallback? onAdd;
  final Future<void> Function(MealItem item, Food food) onEdit;
  final Future<void> Function(MealItem item, Food? food) onActions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = meal?.items ?? const <MealItem>[];
    final evidence = DailyLogNutritionEvidence.forItems(
      items,
      ownerKey: meal?.ownerKey,
    );
    final calories = evidence.total(
      TrackedNutrient.calories,
      emptyAsZero: true,
    );
    final carbValue = useNetCarbs
        ? evidence.netCarbs
        : evidence.total(TrackedNutrient.carbohydrates, emptyAsZero: true);
    final showMacroSummary = items.isNotEmpty && macroDisplay?.enabled == true;
    final effectiveGoal = mealGoal ?? dailyGoal;
    final macroLine = _mealMacroLine(
      context,
      display: macroDisplay,
      carbs: carbValue,
      protein: evidence.total(TrackedNutrient.protein, emptyAsZero: true),
      fat: evidence.total(TrackedNutrient.fat, emptyAsZero: true),
      goal: effectiveGoal,
    );
    Widget logButton() => SizedBox(
      width: 100,
      child: FilledButton.tonal(
        key: Key('daily-meal-log-$type'),
        onPressed: onAdd,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 40),
          backgroundColor: scheme.primary.withValues(alpha: .10),
          foregroundColor: scheme.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
        child: Text(
          _mealListText(context, 'logMore'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
      ),
    );
    Widget plannerAction() => bilPearlPopupMenuButton<String>(
      key: Key('daily-meal-planner-$type'),
      tooltip: _mealListText(context, 'logFood'),
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: (_) => context.push('/meal-planner'),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'planner',
          child: Text(_mealListText(context, 'logFood')),
        ),
      ],
    );
    return BilPearlMaterialCard(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: items.isEmpty
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 76),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      key: Key('daily-meal-header-$type'),
                      children: [
                        BilNavigationFeedback(
                          child: Icon(
                            BilSemanticIcons.spec(_mealSemanticIcon(type)).icon,
                            color: scheme.primary,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            key: Key('daily-meal-title-$type'),
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.25,
                                ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        plannerAction(),
                        const SizedBox(width: 2),
                        logButton(),
                      ],
                    ),
                    if (mealGoal != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        key: Key('daily-meal-macro-goal-$type'),
                        '${_mealListText(context, 'mealGoal')}: ${mealGoal!.calories.round()} ${_mealListText(context, 'kcal')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      _mealMacroLine(
                        context,
                        display: null,
                        carbs: mealGoal!.carbsGrams,
                        protein: mealGoal!.proteinGrams,
                        fat: mealGoal!.fatGrams,
                        goal: null,
                      ),
                    ],
                  ],
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 15, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    key: Key('daily-meal-header-$type'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BilNavigationFeedback(
                        child: Icon(
                          BilSemanticIcons.spec(_mealSemanticIcon(type)).icon,
                          color: scheme.primary,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              key: Key('daily-meal-title-$type'),
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.25,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            if (showMacroSummary)
                              KeyedSubtree(
                                key: Key('daily-meal-macros-$type'),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  child: macroLine,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      plannerAction(),
                      const SizedBox(width: 2),
                      Text(
                        key: Key('daily-meal-totals-$type'),
                        '${calories?.round() ?? '—'} ${_mealListText(context, 'kcal')}',
                        maxLines: 1,
                        textDirection: TextDirection.ltr,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.25,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(
                    key: Key('daily-meal-divider-$type'),
                    height: 1,
                    color: scheme.outlineVariant,
                  ),
                  const SizedBox(height: 7),
                  const SizedBox(height: 2),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: logButton(),
                  ),
                ],
              ),
            ),
    );
  }
}

BilSemanticIconKind _mealSemanticIcon(String type) => switch (type) {
  'breakfast' => BilSemanticIconKind.breakfast,
  'lunch' => BilSemanticIconKind.lunch,
  'dinner' => BilSemanticIconKind.dinner,
  _ => BilSemanticIconKind.snack,
};

Widget _mealMacroLine(
  BuildContext context, {
  required MealMacroDisplay? display,
  required double? carbs,
  required double? protein,
  required double? fat,
  required NutritionGoalTarget? goal,
}) {
  String grams(double? consumed, double? target) {
    if (consumed == null) return '—';
    final consumedText = formatDiaryMacroGrams(consumed);
    if (target == null || !target.isFinite || target <= 0) {
      return consumedText;
    }
    return '$consumedText / ${formatDiaryMacroGrams(target)}';
  }

  String percent(double? consumed, double? target) {
    if (consumed == null || target == null || !target.isFinite || target <= 0) {
      return '—';
    }
    return '${(consumed / target * 100).round()}';
  }

  final percentages = display?.mode == MealMacroDisplayMode.percent;
  final rows = [
    ('Carbohydrates', carbs, goal?.carbsGrams),
    ('Protein', protein, goal?.proteinGrams),
    ('Fat', fat, goal?.fatGrams),
  ];
  return PremiumNutritionFieldsGroup(
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        for (final (label, consumed, target) in rows)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${context.strings.text(label)} · ${percentages ? '%' : context.strings.text('g')}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              if (consumed == null)
                const Text('—')
              else
                PremiumNutritionGlass(
                  compact: true,
                  showLabel: false,
                  child: Text(
                    percentages
                        ? percent(consumed, target)
                        : grams(consumed, target),
                    textDirection: TextDirection.ltr,
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}
