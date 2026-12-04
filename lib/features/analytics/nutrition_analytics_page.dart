import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/calendar/bil_crystal_date_picker.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_striped_progress.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import '../nutrition/domain/unified_food.dart';
import '../nutrition/presentation/printed_carbohydrate_review_copy.dart';
import '../../data/database/meal_food_evidence.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/localization/app_localizations.dart';

import '../../data/database/database_provider.dart';
import '../../data/database/date_keys.dart';
import '../../data/repositories/daily_log_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../data/database/app_database.dart';
import '../../data/database/nutrient_evidence.dart';
import '../../engine/body_profile.dart';
import '../../engine/daily_targets.dart';
import '../../engine/plan_engine.dart';
import '../../shared/widgets/secondary_page_app_bar.dart';
import '../daily_log/food_log_page.dart';
import '../daily_log/presentation/diary_route_day_scope.dart';
import '../daily_log/providers/daily_log_provider.dart';
import '../foods/providers/food_provider.dart';
import '../profile/providers/user_profile_provider.dart';
import '../weight/providers/weight_provider.dart';
import '../dashboard/domain/nutrient_dashboard.dart';
import '../dashboard/providers/dashboard_preferences_provider.dart';
import '../nutrition/domain/percentage_nutrition_goals.dart';
import '../nutrition/providers/nutrition_goal_snapshot_provider.dart';
import 'domain/food_analysis_engine.dart';
import '../visual_2026/bil_calm_visual_scope.dart';

part 'nutrition_analytics_food.dart';
part 'nutrition_analytics_totals.dart';
part 'nutrition_analytics_calories.dart';
part 'nutrition_analytics_nutrients.dart';
part 'nutrition_analytics_macros.dart';
part 'nutrition_analytics_components.dart';

final _closedPrintedNutritionLedgerProvider = FutureProvider.autoDispose
    .family<AuthoritativeDailyLedger, DailyLog>((ref, log) {
      final repository = ref.watch(dailyLogRepositoryProvider);
      return repository.readLedger(DateTime.parse(log.dayKey));
    });

class NutritionAnalyticsPage extends ConsumerWidget {
  const NutritionAnalyticsPage({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meals = ref.watch(dailyMealsProvider);
    final database = ref.watch(databaseProvider);
    final profileState = ref.watch(userProfileProvider);
    final effectiveCurrentWeight = ref.watch(effectiveCurrentWeightProvider);
    final latestBodyMeasurement = ref
        .watch(bodyMeasurementHistoryProvider)
        .value
        ?.firstOrNull;
    final goalState = ref.watch(activeGoalProvider);
    if ((profileState.isLoading && !profileState.hasValue) ||
        (goalState.isLoading && !goalState.hasValue)) {
      return _NutritionAnalyticsLoadingShell(initialTab: initialTab);
    }
    if (profileState.hasError || goalState.hasError) {
      return _NutritionDependencyError(
        onRetry: () {
          ref.invalidate(userProfileProvider);
          ref.invalidate(activeGoalProvider);
        },
      );
    }
    final profile = profileState.value;
    final goal = goalState.value;
    final presetState = ref.watch(dashboardNutrientDashboardProvider);
    final goalStateSnapshot = ref.watch(nutritionGoalSnapshotProvider);
    if ((presetState.isLoading && !presetState.hasValue) ||
        (goalStateSnapshot.isLoading && !goalStateSnapshot.hasValue)) {
      return _NutritionAnalyticsLoadingShell(initialTab: initialTab);
    }
    if (presetState.hasError || goalStateSnapshot.hasError) {
      return _NutritionDependencyError(
        onRetry: () {
          ref.invalidate(dashboardNutrientDashboardProvider);
          ref.invalidate(nutritionGoalSnapshotProvider);
        },
      );
    }
    final currentGoals = ref.watch(nutritionGoalCurrentSnapshotProvider);
    double? storedGoal(String key) => currentGoals?.goals[key]?.value;
    final nutrientPreset = NutrientDashboardPreset.parse(presetState.value);
    final caloriesGoal = storedGoal('goal.calories');
    final carbsPercent = storedGoal('goal.carbsPercent');
    final proteinPercent = storedGoal('goal.proteinPercent');
    final fatPercent = storedGoal('goal.fatPercent');
    final percentageGoals =
        caloriesGoal == null ||
            carbsPercent == null ||
            proteinPercent == null ||
            fatPercent == null
        ? null
        : PercentageNutritionGoals.resolve(
            calories: caloriesGoal,
            carbohydratesPercent: carbsPercent,
            proteinPercent: proteinPercent,
            fatPercent: fatPercent,
          );
    final sodiumGoal = storedGoal('goal.sodium');
    final fiberGoal = storedGoal('goal.fiber');
    final potassiumGoal = storedGoal('goal.potassium');
    final sugarGoal = storedGoal('goal.sugar');
    final planState = profile == null
        ? const AsyncValue<PlanSetting?>.data(null)
        : ref.watch(planSettingProvider(profile.uuid));
    if (planState.isLoading && !planState.hasValue) {
      return _NutritionAnalyticsLoadingShell(initialTab: initialTab);
    }
    if (planState.hasError) {
      return _NutritionDependencyError(
        onRetry: () => ref.invalidate(planSettingProvider(profile!.uuid)),
      );
    }
    final plan = planState.value;
    final planTargets = profile == null
        ? const _NutritionTargets()
        : _NutritionTargets.from(
            PlanEngine.recommend(
              BodyProfile(
                age: profile.age,
                gender: profile.gender,
                height: profile.height,
                weight: effectiveCurrentWeight ?? profile.currentWeight,
                targetWeight: profile.targetWeight,
                activityLevel: profile.activityLevel,
                exercises: profile.exercises,
                goalType: goal?.type ?? 'maintain',
                waistCm: latestBodyMeasurement?.waistCm ?? profile.waist,
                neckCm: latestBodyMeasurement?.neckCm ?? profile.neck,
                hipCm: latestBodyMeasurement?.hipsCm,
              ),
            ).targets,
            calories: plan?.overrideCalories,
            protein: plan?.overrideProtein,
            carbs: plan?.overrideCarbs,
            fats: plan?.overrideFats,
            fiber: plan?.overrideFiber,
          );
    final scheduleState = ref.watch(nutritionGoalScheduleProvider);
    if (scheduleState.isLoading && !scheduleState.hasValue) {
      return _NutritionAnalyticsLoadingShell(initialTab: initialTab);
    }
    if (scheduleState.hasError) {
      return _NutritionDependencyError(
        onRetry: () => ref.invalidate(nutritionGoalScheduleProvider),
      );
    }
    final goalSchedule = scheduleState.value ?? const NutritionGoalSchedule();
    final selectedDate = ref.watch(selectedLogDateProvider);
    final selectedDayTarget = goalSchedule.targetFor(selectedDate);
    final scheduledTargets = selectedDayTarget == null
        ? null
        : _NutritionTargets(
            calories: selectedDayTarget.calories,
            protein: selectedDayTarget.proteinGrams,
            carbs: selectedDayTarget.carbsGrams,
            fats: selectedDayTarget.fatGrams,
            fiber: fiberGoal,
          );
    final targets =
        scheduledTargets ??
        (ref.watch(nutritionMacroGoalsNeedReviewProvider)
            ? const _NutritionTargets()
            : percentageGoals == null
            ? planTargets
            : _NutritionTargets(
                calories: percentageGoals.calories,
                protein: percentageGoals.proteinGrams,
                carbs: percentageGoals.carbohydratesGrams,
                fats: percentageGoals.fatGrams,
                fiber: fiberGoal,
              ));
    final dayLog = ref.watch(selectedDailyLogProvider).asData?.value;
    final hasClosedPrintedNet =
        dayLog?.dayKey == dayKeyFor(selectedDate) &&
        dayLog?.lifecycleState == 'closed' &&
        dayLog?.finalPrintedLabelNetJson != null;
    final closedLedger = hasClosedPrintedNet
        ? ref
              .watch(_closedPrintedNutritionLedgerProvider(dayLog!))
              .asData
              ?.value
        : null;
    final closedNet = closedLedger?.state == DayLifecycleState.closed
        ? closedLedger?.netCarbohydrates
        : null;
    late final totals = NutritionAnalyticsTotals.fromMeals(
      meals.requireValue,
      closedPrintedDayNet: hasClosedPrintedNet
          ? EvidencedNutrientValue(
              value: closedNet,
              complete: closedNet != null,
            )
          : null,
    );
    Widget dailyTab(
      Widget Function(List<MealWithItems>) buildTab, {
      bool showClosedPrintedNet = false,
    }) => meals.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => const Center(child: BilFeatureWelcomeStatus()),
      error: (_, _) => Center(
        child: FilledButton(
          onPressed: () => ref.invalidate(dailyMealsProvider),
          child: Text(_t(context, 'Try again')),
        ),
      ),
      data: (value) =>
          !showClosedPrintedNet && value.every((meal) => meal.items.isEmpty)
          ? _NutritionEmptyDay(onLogFood: () => _openNutritionFoodLog(context))
          : buildTab(value),
    );
    return BilCalmVisualScope(
      builder: (context) => DefaultTabController(
        length: 4,
        initialIndex: initialTab.clamp(0, 3),
        child: Scaffold(
          appBar: SecondaryPageAppBar(
            title: Text(_t(context, 'Nutrition')),
            actions: [
              IconButton(
                key: const Key('nutrition-health-sources'),
                tooltip: context.strings.text('Health sources & methodology'),
                onPressed: () => context.push(
                  '/health-information-sources?topic=nutrition-targets',
                ),
                icon: const Icon(Icons.menu_book_outlined),
              ),
              IconButton(
                tooltip: _t(context, 'Export'),
                onPressed: () {
                  final day = DateUtils.dateOnly(
                    ref.read(selectedLogDateProvider),
                  );
                  final iso = day.toIso8601String().split('T').first;
                  context.push('/settings/local-export?from=$iso&to=$iso');
                },
                icon: const Icon(Icons.ios_share_rounded),
              ),
            ],
          ),
          body: Column(
            children: [
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerHeight: 1,
                tabs: [
                  Tab(text: _t(context, 'Calories')),
                  Tab(text: _t(context, 'Nutrients')),
                  Tab(text: _t(context, 'Macros')),
                  Tab(text: _t(context, 'Food analysis')),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    dailyTab(
                      (value) => _CaloriesTab(
                        meals: value,
                        totals: totals,
                        goal: targets.calories,
                      ),
                    ),
                    dailyTab(
                      (value) => _NutrientsTab(
                        totals: totals,
                        targets: targets,
                        preset: nutrientPreset,
                        evidence: _dashboardEvidence(value),
                        goals: NutrientDashboardGoalSet(
                          sodiumMg: sodiumGoal,
                          fiberG: fiberGoal,
                          potassiumMg: potassiumGoal,
                          carbohydratesG: targets.carbs,
                          sugarG: sugarGoal,
                        ),
                      ),
                      showClosedPrintedNet: hasClosedPrintedNet,
                    ),
                    dailyTab(
                      (_) => _MacrosTab(totals: totals, targets: targets),
                    ),
                    _FoodAnalysisTab(key: ObjectKey(database)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _openNutritionFoodLog(BuildContext context) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(
          name: '/daily-log?foodLog=1&from=/analytics/nutrition',
        ),
        builder: (_) => DiaryRouteDay.inheritForOverlay(
          context,
          const FoodLogPage(preferNavigatorPop: true),
        ),
      ),
    );

class _NutritionEmptyDay extends StatelessWidget {
  const _NutritionEmptyDay({required this.onLogFood});

  final VoidCallback onLogFood;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      const _DayHeader(),
      const SizedBox(height: 56),
      Icon(
        Icons.restaurant_menu_rounded,
        size: 56,
        color: Theme.of(context).colorScheme.outline,
      ),
      const SizedBox(height: 16),
      Text(
        _t(context, 'No foods logged for this day.'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      Text(
        _t(context, 'Log food to see evidence-backed nutrition totals.'),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 20),
      FilledButton.icon(
        key: const Key('nutrition-empty-log-food'),
        onPressed: onLogFood,
        icon: const Icon(Icons.add_rounded),
        label: Text(_t(context, 'Log food')),
      ),
    ],
  );
}

/// Keeps the nutrition route's navigation shell stable while its prerequisite
/// providers resolve for the first time. Refreshes with an existing value do
/// not enter this branch because the caller checks `!hasValue`.
class _NutritionAnalyticsLoadingShell extends StatelessWidget {
  const _NutritionAnalyticsLoadingShell({required this.initialTab});

  final int initialTab;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    initialIndex: initialTab.clamp(0, 3),
    child: Scaffold(
      appBar: SecondaryPageAppBar(title: Text(_t(context, 'Nutrition'))),
      body: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerHeight: 1,
            tabs: [
              Tab(text: _t(context, 'Calories')),
              Tab(text: _t(context, 'Nutrients')),
              Tab(text: _t(context, 'Macros')),
              Tab(text: _t(context, 'Food analysis')),
            ],
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: _t(context, 'Loading nutrition'),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  for (final height in [112.0, 84.0, 168.0, 128.0]) ...[
                    _NutritionLoadingBlock(height: height),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _NutritionLoadingBlock extends StatelessWidget {
  const _NutritionLoadingBlock({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(20),
    ),
    child: SizedBox(height: height),
  );
}

class _NutritionDependencyError extends StatelessWidget {
  const _NutritionDependencyError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SecondaryPageAppBar(title: Text(_t(context, 'Nutrition'))),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BilNavigationFeedback(
              child: Icon(Icons.sync_problem_rounded, size: 44),
            ),
            const SizedBox(height: 12),
            Text(
              _t(context, 'Nutrition goals could not be loaded.'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const BilNavigationFeedback(
                child: Icon(Icons.refresh_rounded),
              ),
              label: Text(_t(context, 'Try again')),
            ),
          ],
        ),
      ),
    ),
  );
}

Map<TrackedNutrient, EvidencedNutrientValue> _dashboardEvidence(
  List<MealWithItems> meals,
) {
  final samples = [
    for (final item in meals.expand((meal) => meal.items))
      NutrientDashboardSample(
        evidenceMask: item.nutrientEvidenceMask,
        values: {
          TrackedNutrient.sodium: item.sodium,
          TrackedNutrient.fiber: item.fiber,
          TrackedNutrient.carbohydrates: item.carbs,
          TrackedNutrient.sugar: item.sugar,
        },
      ),
  ];
  return {
    for (final nutrient in const [
      TrackedNutrient.sodium,
      TrackedNutrient.fiber,
      TrackedNutrient.carbohydrates,
      TrackedNutrient.sugar,
    ])
      nutrient: NutrientDashboardEvidence.total(samples, nutrient),
  };
}
