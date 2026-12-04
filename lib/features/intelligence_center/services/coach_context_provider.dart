import '../../smart_plan/services/bil_smart_plan_catalog.dart';
import '../../smart_plan/data/bil_smart_plan_repository.dart';
import '../../smart_plan/services/bil_smart_plan_coach.dart';
import '../../commerce/providers/commerce_providers.dart';
import 'dart:async';
import 'dart:convert';
import 'coach_memory_sync_protocol.dart';
import '../../../data/repositories/preferences_repository.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/meal_food_evidence.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../data/repositories/experiment_repository.dart';
import '../../../data/database/database_provider.dart';
import '../../../engine/body_profile.dart';
import '../../../engine/plan_engine.dart';
import '../../daily_log/providers/daily_log_provider.dart';
import '../../daily_log/domain/diary_day_policy.dart';
import '../../daily_log/providers/diary_day_policy_provider.dart';
import '../../daily_log/domain/daily_body_context_codec.dart';
import '../../connected_health/connected_health_model.dart';
import '../../connected_health/providers/connected_health_provider.dart';
import '../../foods/providers/food_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../../weight/providers/weight_provider.dart';
import '../../ai_platform/domain/local_intelligence_runtime.dart'
    show ProductIntelligenceOutput;
import '../../ai_platform/providers/product_intelligence_provider.dart';
import '../../life_context/providers/life_context_provider.dart';
import '../../exercise_calorie_controls/domain/exercise_calorie_policy.dart';
import '../../exercise_calorie_controls/providers/exercise_calorie_providers.dart';
import '../../wellness/domain/fasting_session.dart';
import '../domain/coach_context_snapshot.dart';
import '../domain/coach_context_preferences.dart';
import '../domain/coach_nutrition_goal_resolver.dart';
import '../../onboarding/domain/onboarding_goal_bindings.dart';
import '../../nutrition/domain/macro_gram_goals.dart';
import '../../nutrition/domain/percentage_nutrition_goals.dart';
import '../../nutrition/domain/dietary_preferences.dart';
import '../../nutrition/domain/nutrition_goal_snapshot.dart';
import '../../nutrition/providers/nutrition_goal_snapshot_provider.dart';
import 'coach_health_tools.dart';

part 'coach_context_assembly.dart';
part 'coach_context_analytics.dart';
part 'coach_context_smart_plan.dart';

/// A first read can precede the policy stream's initial value. Read from the
/// same owner store in that case, so a configured rule never becomes a
/// device-calendar assignment during startup.
final coachDiaryPolicyProvider = FutureProvider<DiaryDayPolicy>((ref) async {
  final preferences = ref.watch(preferencesRepositoryProvider);
  DiaryDayPolicy? selected;
  var settled = false;

  // The initial read and first stream event describe the same owner policy.
  // Do not retire in-flight consent/owner reads just for that confirmation.
  ref.listen(diaryDayPolicyProvider, (previous, next) {
    if (!settled || next.isLoading) return;
    final policy = next.asData?.value;
    final errorChanged = next.hasError && previous?.hasError != true;
    final policyChanged =
        policy != null &&
        (policy.zoneId != selected?.zoneId ||
            policy.cutoffMinutes != selected?.cutoffMinutes);
    if (errorChanged || policyChanged) {
      ref.invalidateSelf();
    }
  });

  try {
    final ready = ref.read(diaryDayPolicyProvider).asData?.value;
    if (ready != null) return selected = ready;

    final raw = await preferences.get(diaryDayPolicyPreferenceKey);
    final confirmed = ref.read(diaryDayPolicyProvider).asData?.value;
    if (confirmed != null) return selected = confirmed;
    const calendar = DiaryDayPolicy.calendar();
    if (raw == null || raw == calendar.encode()) return selected = calendar;

    final zones = await ref.read(diaryDayTimeZonesProvider.future);
    final loaded = ref.read(diaryDayPolicyProvider).asData?.value;
    return selected =
        loaded ?? DiaryDayPolicy.decode(raw, locationForId: zones.get);
  } finally {
    settled = true;
  }
}, retry: (_, _) => null);

// A voice turn starts reading this snapshot only after recording has stopped.
// Keep the provider alive while its asynchronous repository reads complete;
// `ref.read(provider.future)` does not install a widget subscription and an
// auto-disposed provider can otherwise dispose its own Ref mid-build.
// Mutations that affect Coach context explicitly invalidate this snapshot.
final coachContextSnapshotProvider = FutureProvider<CoachContextSnapshot>((
  ref,
) async {
  // Rebuild cached Coach context whenever either structured context source
  // changes. Repository reads below remain best-effort and failure tolerant.
  ref.watch(latestDailyLogProvider);
  ref.watch(insightLifeContextProvider);
  final planOwner = ref.watch(verifiedEntitlementOwnerIdProvider);
  final connectedHealth = ref.watch(connectedHealthProvider).value;
  final preferences = ref.watch(preferencesRepositoryProvider);
  final diaryPolicyFuture = ref.watch(coachDiaryPolicyProvider.future);

  // Start independent repository reads together. They used to run one after
  // another, so a few healthy four-second guards could make one Coach turn
  // feel hung even though no source depended on the previous source.
  final profileFuture = (() async {
    try {
      return await ref.read(userProfileRepositoryProvider).getProfile();
    } on Object {
      return null;
    }
  })();
  final canonicalOutputFuture = (() async {
    try {
      return await ref
          .read(productIntelligenceOutputProvider.future)
          .timeout(const Duration(seconds: 6));
    } on Object {
      return null;
    }
  })();
  final decisionMemoriesFuture = (() async {
    try {
      return await ref
          .read(decisionMemoryRepositoryProvider)
          .watchAll()
          .first
          .timeout(const Duration(seconds: 4));
    } on Object {
      return <DecisionMemory>[];
    }
  })();
  final weightsFuture = (() async {
    try {
      final values = await ref
          .read(weightRepositoryProvider)
          .getAll()
          .timeout(const Duration(seconds: 6));
      return (values: values, available: true);
    } on Object {
      // Failure is not evidence that the owner has zero weigh-ins.
      return (values: <WeightEntry>[], available: false);
    }
  })();
  final latestBodyMeasurementFuture = (() async {
    try {
      return await ref.read(bodyMeasurementRepositoryProvider).getLatest();
    } on Object {
      return null;
    }
  })();
  final mealsFuture = (() async {
    try {
      return await ref
          .read(mealRepositoryProvider)
          .watchAll()
          .first
          .timeout(const Duration(seconds: 4));
    } on Object {
      return <MealWithItems>[];
    }
  })();
  final waterFuture = (() async {
    try {
      return await ref
          .read(waterRepositoryProvider)
          .watchAll()
          .first
          .timeout(const Duration(seconds: 4));
    } on Object {
      return <WaterEntry>[];
    }
  })();
  final dailyLogsFuture = (() async {
    try {
      return await ref.read(dailyLogRepositoryProvider).getAll();
    } on Object {
      return <DailyLog>[];
    }
  })();
  final consentedContextsFuture = (() async {
    try {
      return await ref
          .read(lifeContextRepositoryProvider)
          .watchAllForInsights()
          .first
          .timeout(const Duration(seconds: 4));
    } on Object {
      return <LifeContextEntry>[];
    }
  })();
  final personalExperimentsFuture = (() async {
    try {
      return await ExperimentRepository(
        ref.read(databaseProvider),
      ).watchAll().first.timeout(const Duration(seconds: 4));
    } on Object {
      return <PersonalExperiment>[];
    }
  })();
  final dietaryPreferencesFuture = (() async {
    try {
      return await ref.read(dietaryPreferencesRepositoryProvider).read();
    } on Object {
      return const DietaryPreferences();
    }
  })();
  final displayNameFuture = preferences.get('displayName');
  final onboardingGoalsFuture = preferences.get(
    OnboardingGoalBindings.storageKey,
  );
  final coachContextPreferencesFuture = preferences.get(
    CoachContextPreferences.storageKey,
  );
  final explicitMemoriesFuture = (() async {
    try {
      final raw = await preferences.get('coachExplicitMemoriesV1');
      if (raw == null || raw.trim().isEmpty) {
        return <Map<String, Object?>>[];
      }
      return (jsonDecode(raw) as List<Object?>)
          .whereType<Map>()
          .map((item) => Map<String, Object?>.from(item))
          .where((item) => isCurrentConfirmedCoachMemory(item, DateTime.now()))
          .take(1000)
          .toList(growable: false);
    } on Object {
      return <Map<String, Object?>>[];
    }
  })();
  final goalScheduleFuture = ref
      .read(nutritionGoalScheduleRepositoryProvider)
      .read();
  final goalSnapshotFuture = ref.watch(nutritionGoalSnapshotProvider.future);
  Future<double> storedNumber(String key) async =>
      (await goalSnapshotFuture).goals[key]?.value ?? double.nan;
  final caloriesGoalFuture = storedNumber('goal.calories');
  final carbsPercentFuture = storedNumber('goal.carbsPercent');
  final proteinPercentFuture = storedNumber('goal.proteinPercent');
  final fatPercentFuture = storedNumber('goal.fatPercent');
  final proteinGramsFuture = storedNumber('goal.proteinGrams');
  final carbsGramsFuture = storedNumber('goal.carbsGrams');
  final fatGramsFuture = storedNumber('goal.fatGrams');
  final exerciseIncludedFuture = preferences.get(
    exerciseCaloriesIncludedPreferenceKey,
  );
  final exerciseMacrosFuture = preferences.get(
    exerciseMacrosAdjustedPreferenceKey,
  );
  final fastingFuture = preferences.get('wellness_fasting_session_v2');

  final profile = await profileFuture;
  final plan = profile == null
      ? null
      : await (() async {
          try {
            return await ref
                .read(planRepositoryProvider)
                .getForProfile(profile.uuid);
          } on Object {
            return null;
          }
        })();
  final canonicalOutput = await canonicalOutputFuture;
  final decisionMemories = await decisionMemoriesFuture;
  final weightRead = await weightsFuture;
  final weights = weightRead.values;
  final latestBodyMeasurement = await latestBodyMeasurementFuture;
  final meals = await mealsFuture;
  final water = await waterFuture;
  final dailyLogs = await dailyLogsFuture;
  final consentedContexts = await consentedContextsFuture;
  final personalExperiments = await personalExperimentsFuture;
  final dietaryPreferences = await dietaryPreferencesFuture;
  final displayName = (await displayNameFuture)?.trim();
  final onboardingGoals = OnboardingGoalBindings.decode(
    await onboardingGoalsFuture,
  );
  final coachContextPreferences = CoachContextPreferences.decode(
    await coachContextPreferencesFuture,
  );
  final explicitMemories = await explicitMemoriesFuture;
  final goalSchedule = await goalScheduleFuture;
  dailyLogs.sort((left, right) => right.date.compareTo(left.date));
  final percentageGoals = PercentageNutritionGoals.resolve(
    calories: await caloriesGoalFuture,
    carbohydratesPercent: await carbsPercentFuture,
    proteinPercent: await proteinPercentFuture,
    fatPercent: await fatPercentFuture,
  );
  double? validGram(double value) =>
      value.isFinite && value >= 0 && value <= 2500 ? value : null;
  final gramGoals = MacroGramGoals(
    protein: validGram(await proteinGramsFuture),
    carbohydrates: validGram(await carbsGramsFuture),
    fat: validGram(await fatGramsFuture),
  );
  final exercisePreferences = ExerciseCaloriePreferences(
    includeInRemainingGoal: await exerciseIncludedFuture == 'true',
    adjustMacroGoals: await exerciseMacrosFuture == 'true',
  );
  final activeFast = FastingSession.tryParse(await fastingFuture);

  final nutrition = assembleCoachNutritionDays(meals);

  final latestWeightKg = weights.isEmpty
      ? profile?.currentWeight
      : weights.first.weight;
  final latestWaistCm = latestBodyMeasurement?.waistCm ?? profile?.waist;
  final latestNeckCm = latestBodyMeasurement?.neckCm ?? profile?.neck;
  final latestHipCm = latestBodyMeasurement?.hipsCm;
  final inferredGoalType = profile == null || latestWeightKg == null
      ? 'maintain'
      : profile.targetWeight < latestWeightKg
      ? 'lose'
      : profile.targetWeight > latestWeightKg
      ? 'gain'
      : 'maintain';
  final recommendation = profile == null || latestWeightKg == null
      ? null
      : PlanEngine.recommend(
          BodyProfile(
            age: profile.age,
            gender: profile.gender,
            height: profile.height,
            weight: latestWeightKg,
            targetWeight: profile.targetWeight,
            activityLevel: profile.activityLevel,
            exercises: profile.exercises,
            goalType: inferredGoalType,
            waistCm: latestWaistCm,
            neckCm: latestNeckCm,
            hipCm: latestHipCm,
          ),
          dietaryPreferences: dietaryPreferences,
        );
  double targetNumber(num? value) => value?.toDouble() ?? 0;
  final goalSnapshot = await goalSnapshotFuture;
  final macroNeedsReview = NutritionGoalSnapshot.macroKeys.any(
    (key) => goalSnapshot.goals[key]!.needsReview,
  );
  final diaryPolicy = await diaryPolicyFuture;
  final now = DateTime.now();
  final diaryDay = diaryPolicy.resolve(occurredAt: now);
  final diaryBoundary = Timer(
    diaryDay.nextBoundaryInstant.difference(now),
    ref.invalidateSelf,
  );
  ref.onDispose(diaryBoundary.cancel);
  final civil = diaryDay.civilDate;
  final day = DateTime(civil.year, civil.month, civil.day);
  final scheduled = goalSchedule.targetFor(day);
  final hasTargetContext = percentageGoals != null || scheduled != null;
  final targetResolution =
      hasTargetContext && (!macroNeedsReview || scheduled != null)
      ? CoachNutritionGoalResolver.resolveWithSources(
          localDay: day,
          schedule: goalSchedule,
          percentageGoals: percentageGoals,
          gramGoals: gramGoals,
          fallback: {
            for (final mapping in const {
              'goal.calories': 'caloriesKcal',
              'goal.proteinGrams': 'proteinG',
              'goal.carbsGrams': 'carbsG',
              'goal.fatGrams': 'fatG',
              'goal.fiber': 'fiberG',
            }.entries)
              if (goalSnapshot.goals[mapping.key]!.value != null)
                mapping.value: goalSnapshot.goals[mapping.key]!.value!,
            'waterMl': targetNumber(
              plan?.overrideWater ??
                  plan?.recommendedWater ??
                  recommendation?.targets.water,
            ),
          },
          fallbackSources: {
            for (final mapping in const {
              'goal.calories': 'caloriesKcal',
              'goal.proteinGrams': 'proteinG',
              'goal.carbsGrams': 'carbsG',
              'goal.fatGrams': 'fatG',
              'goal.fiber': 'fiberG',
            }.entries)
              mapping.value: goalSnapshot.goals[mapping.key]!.source,
            'waterMl': 'profile_plan_water',
          },
        )
      : null;
  final todayKey = diaryDay.dayKey;
  final todayNutrition = nutrition
      .where((day) => day.day == todayKey)
      .firstOrNull;
  final consumedCalories = todayNutrition?.knownCalories;
  final todayWaterMl = water
      .where((entry) => entry.dayKey == todayKey)
      .fold<int>(0, (sum, entry) => sum + entry.amountMl);
  // Device energy is a calendar-day aggregate. Only the same real interval
  // can contribute to the diary's calorie allowance.
  final deviceDay = const DiaryDayPolicy.calendar().resolve(occurredAt: now);
  final sameEnergyWindow =
      diaryDay.dayStartInstant == deviceDay.dayStartInstant &&
      diaryDay.nextBoundaryInstant == deviceDay.nextBoundaryInstant;
  final verifiedEnergy = sameEnergyWindow
      ? authoritativeExerciseEnergyForDay(connectedHealth, now)
      : null;
  final resolvedTargets = targetResolution?.targets;
  final exerciseResult = ExerciseCaloriePolicy.calculate(
    preferences: exercisePreferences,
    day: now,
    baseCalorieGoal:
        (resolvedTargets?['caloriesKcal'] as num?)?.toDouble() ?? 0,
    consumedCalories: consumedCalories,
    baseProteinGoal: (resolvedTargets?['proteinG'] as num?)?.toDouble() ?? 0,
    baseCarbohydrateGoal: (resolvedTargets?['carbsG'] as num?)?.toDouble() ?? 0,
    baseFatGoal: (resolvedTargets?['fatG'] as num?)?.toDouble() ?? 0,
    energy: verifiedEnergy,
  );
  final newestManualSleep = dailyLogs
      .where((log) => log.sleepHours != null)
      .firstOrNull;
  final connectedSleep = connectedHealth?.deviceVerified == true
      ? connectedHealth!.signals
            .where(
              (signal) =>
                  signal.key == 'sleep' &&
                  signal.value.isFinite &&
                  signal.value > 0 &&
                  signal.value <= 14,
            )
            .firstOrNull
      : null;
  final fastingRemaining = activeFast?.targetReachedAt.toUtc().difference(
    now.toUtc(),
  );
  final bodyContextByDay = <String, Set<String>>{};
  for (final row in consentedContexts) {
    bodyContextByDay.putIfAbsent(row.dayKey, () => <String>{}).add(row.type);
  }
  for (final row in dailyLogs) {
    bodyContextByDay
        .putIfAbsent(row.dayKey, () => <String>{})
        .addAll(DailyBodyContextCodec.engineTypes(row.notes));
  }
  bodyContextByDay.removeWhere((_, types) => types.isEmpty);
  final bodyContextHistory =
      bodyContextByDay.entries.map((entry) {
          final types = entry.value.toList()..sort();
          return <String, Object?>{'day': entry.key, 'types': types};
        }).toList()
        ..sort((left, right) => '${right['day']}'.compareTo('${left['day']}'));
  final todayBodyContext = bodyContextByDay[todayKey]?.toList() ?? <String>[];
  todayBodyContext.sort();
  final todayContext = <String, Object?>{
    'day': todayKey,
    'nutrition': <String, Object?>{
      'consumedCaloriesKcal': consumedCalories,
      'knownTotals': todayNutrition?.knownTotals.toList() ?? const <String>[],
      'waterMl': todayWaterMl,
    },
    'exerciseEnergy': <String, Object?>{
      'baseCaloriesKcal': exerciseResult.baseCalorieGoal,
      'verifiedBurnedKcal': verifiedEnergy?.kcal ?? 0,
      'burnSource': verifiedEnergy?.source ?? 'not_available',
      'burnObservedAt': verifiedEnergy?.observedAt.toUtc().toIso8601String(),
      'includedInRemaining': exercisePreferences.includeInRemainingGoal,
      'effectiveCalorieGoalKcal': exerciseResult.effectiveCalorieGoal,
      'netCaloriesKcal': consumedCalories == null
          ? null
          : consumedCalories - (verifiedEnergy?.kcal ?? 0),
      'remainingCaloriesKcal': exerciseResult.remainingCalories,
      'manualExerciseChangesAllowance': false,
    },
    'sleep': connectedSleep != null
        ? <String, Object?>{
            'hours': connectedSleep.value,
            'source': 'connected_health',
            'deviceSource': connectedSleep.source,
            'observedAt': connectedSleep.observedAt.toUtc().toIso8601String(),
            'lastSyncAt': connectedHealth?.lastSyncAt
                ?.toUtc()
                .toIso8601String(),
          }
        : newestManualSleep == null
        ? const <String, Object?>{'status': 'not_recorded'}
        : <String, Object?>{
            'hours': newestManualSleep.sleepHours,
            'source': 'manual',
            'observedAt': newestManualSleep.date.toUtc().toIso8601String(),
          },
    'fasting': activeFast == null
        ? const <String, Object?>{'status': 'inactive'}
        : <String, Object?>{
            'status': fastingRemaining!.isNegative
                ? 'target_reached'
                : 'active',
            'startedAt': activeFast.startedAt.toUtc().toIso8601String(),
            'targetAt': activeFast.targetReachedAt.toUtc().toIso8601String(),
            'remainingMinutes': fastingRemaining.isNegative
                ? 0
                : fastingRemaining.inMinutes,
          },
    'bodyContext': <String, Object?>{'types': todayBodyContext},
  };
  final health = profile == null
      ? <String, Object?>{
          'status': 'profile_missing',
          'today': todayContext,
          if (targetResolution != null) ...{
            'dailyTargets': targetResolution.targets,
            'dailyTargetSources': targetResolution.sources,
          },
        }
      : <String, Object?>{
          ...const CoachHealthTools().calculate(
            age: profile.age,
            gender: profile.gender,
            heightCm: profile.height,
            currentWeightKg: latestWeightKg!,
            targetWeightKg: profile.targetWeight,
            activityLevel: profile.activityLevel,
            exercises: profile.exercises,
            waistCm: latestWaistCm,
            neckCm: latestNeckCm,
            hipCm: latestHipCm,
          ),
          'today': todayContext,
          if (targetResolution != null) ...{
            'dailyTargets': targetResolution.targets,
            'dailyTargetSources': targetResolution.sources,
            'mealTargets': CoachNutritionGoalResolver.mealTargets(goalSchedule),
          },
        };
  health['dailyNutrientTargets'] = {
    for (final goal in goalSnapshot.goals.values)
      if (goal.value != null)
        goal.key: {
          'value': goal.value,
          'unit': goal.unit,
          'kind': goal.kind.name,
          'source': goal.source,
          if (goal.warning != null) 'reviewWarning': goal.warning,
        },
  };
  health['dailyGoalReview'] = {
    for (final goal in goalSnapshot.goals.values)
      if (goal.needsReview)
        goal.key: {'status': goal.status.name, 'unit': goal.unit},
  };
  final activityHistory = _coachActivityHistory(dailyLogs, connectedHealth);

  final includeNutrition = coachContextPreferences.includes(
    CoachContextFocus.nutrition,
  );
  final includeTraining = coachContextPreferences.includes(
    CoachContextFocus.training,
  );
  final includeHabits = coachContextPreferences.includes(
    CoachContextFocus.habits,
  );
  final includeAnalytics = coachContextPreferences.includes(
    CoachContextFocus.analytics,
  );
  final selectedGoalNames =
      onboardingGoals.map((goal) => goal.name).toList(growable: false)..sort();
  final selectedGoalConsumers =
      onboardingGoals
          .expand(
            (goal) =>
                OnboardingGoalBindings.consumers[goal] ??
                const <OnboardingGoalConsumer>{},
          )
          .map((consumer) => consumer.name)
          .toSet()
          .toList(growable: false)
        ..sort();
  final scopedHealth = _scopeCoachHealth(
    health: health,
    includeNutrition: includeNutrition,
    includeTraining: includeTraining,
    includeHabits: includeHabits,
    includeAnalytics: includeAnalytics,
  );

  final savedPlanContext = await _readSavedSmartPlanContext(
    ref: ref,
    preferences: preferences,
    planOwner: planOwner,
    dietaryPreferences: dietaryPreferences,
    includeNutrition: includeNutrition,
    includeTraining: includeTraining,
  );
  return CoachContextSnapshot(
    smartPlan: savedPlanContext,
    weightReadStatus: !includeAnalytics
        ? CoachWeightReadStatus.withheld
        : weightRead.available
        ? CoachWeightReadStatus.verified
        : CoachWeightReadStatus.unavailable,
    generatedAt: DateTime.now(),
    diaryDayKey: todayKey,
    profile: profile == null
        ? <String, Object?>{
            'selectedGoals': selectedGoalNames,
            'goalConsumers': selectedGoalConsumers,
            if (includeNutrition)
              'dietaryPreferences': dietaryPreferences.toCoachContext(),
          }
        : {
            if (displayName != null && displayName.isNotEmpty)
              'displayName': displayName,
            'selectedGoals': selectedGoalNames,
            'goalConsumers': selectedGoalConsumers,
            if (includeNutrition || includeTraining || includeAnalytics) ...{
              'age': profile.age,
              'gender': profile.gender,
              'heightCm': profile.height,
              'currentWeightKg': latestWeightKg,
              'targetWeightKg': profile.targetWeight,
            },
            if (includeTraining) ...{
              'activityLevel': profile.activityLevel,
              'exercises': profile.exercises,
            },
            if (includeAnalytics) ...{
              'waistCm': latestWaistCm,
              'neckCm': latestNeckCm,
              'hipCm': latestHipCm,
              'chestCm': profile.chest,
              'armCm': profile.arm,
              'thighCm': profile.thigh,
            },
            if (includeNutrition)
              'dietaryPreferences': dietaryPreferences.toCoachContext(),
          },
    weights: !includeAnalytics
        ? const <CoachWeightPoint>[]
        : weights
              .map(
                (item) => CoachWeightPoint(
                  at: item.date,
                  kg: item.weight,
                  measurementContext: item.measurementContext,
                ),
              )
              .toList(growable: false),
    nutritionDays: includeNutrition ? nutrition : const <CoachNutritionDay>[],
    waterHistory: !includeNutrition
        ? const <Map<String, Object?>>[]
        : water
              .map(
                (item) => <String, Object?>{
                  'at': item.occurredAt.toUtc().toIso8601String(),
                  'amountMl': item.amountMl,
                },
              )
              .toList(growable: false),
    computedHealth: scopedHealth,
    canonicalIntelligence: _coachCanonicalIntelligence(
      includeAnalytics ? canonicalOutput : null,
    ),
    decisionMemory: !includeAnalytics
        ? const <Map<String, Object?>>[]
        : compactCoachDecisionMemories(decisionMemories),
    explicitMemories: explicitMemories,
    activityHistory: scopeCoachActivityHistoryForFocus(
      activityHistory,
      includeTraining: includeTraining,
      includeHabits: includeHabits,
    ),
    bodyContextHistory: includeHabits
        ? bodyContextHistory.take(42).toList(growable: false)
        : const <Map<String, Object?>>[],
    personalExperiments: includeAnalytics
        ? _coachPersonalExperiments(personalExperiments)
        : const <Map<String, Object?>>[],
  );
}, dependencies: [connectedHealthProvider]);
