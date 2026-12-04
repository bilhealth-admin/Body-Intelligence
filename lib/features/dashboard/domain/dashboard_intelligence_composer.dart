import '../../../data/database/date_keys.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../engine/bil_engine.dart';
import '../../../engine/body_composition_engine.dart';
import '../../../engine/body_profile.dart';
import '../../../engine/body_twin_engine.dart';
import '../../../engine/daily_return_engine.dart';
import '../../../engine/daily_targets.dart';
import '../../../engine/data_honesty_engine.dart';
import '../../../engine/intelligence_engine.dart';
import '../../../engine/nutrient_evidence_engine.dart';
import '../../../engine/one_best_action_engine.dart';
import 'dashboard_decision_authority.dart';
import 'dashboard_trusted_body_twin_adapter.dart';
import '../../../engine/plan_engine.dart';
import '../../../engine/progress_analysis.dart';
import '../../../engine/recovery_engine.dart';
import '../../../engine/weekly_review_engine.dart';
import '../../../engine/what_changed_engine.dart';
import '../../ai_platform/domain/personal_health_ai.dart';
import '../../ai_platform/services/personal_health_ai_engine.dart';

class DashboardProfileInput {
  const DashboardProfileInput({
    required this.age,
    required this.gender,
    required this.heightCm,
    required this.currentWeightKg,
    required this.targetWeightKg,
    required this.activityLevel,
    required this.exercises,
    this.neckCm,
    this.waistCm,
    this.hipsCm,
  });

  final int age;
  final String gender;
  final double heightCm;
  final double currentWeightKg;
  final double targetWeightKg;
  final String activityLevel;
  final bool exercises;
  final double? neckCm;
  final double? waistCm;
  final double? hipsCm;
}

class DashboardWeightInput {
  const DashboardWeightInput({
    required this.at,
    required this.kg,
    required this.measurementContext,
    this.dayKey,
  });

  final DateTime at;
  final double kg;
  final String measurementContext;
  final String? dayKey;
}

class DashboardMealItemInput {
  const DashboardMealItemInput({
    required this.calories,
    required this.protein,
    required this.fats,
    required this.sodium,
    required this.fiber,
    required this.nutrientEvidenceMask,
    this.carbohydrates,
    this.potassium,
    this.source = 'local',
    this.evidenceValues,
  });

  final double calories;
  final double protein;
  final double fats;
  final double sodium;
  final double fiber;
  final double? carbohydrates;
  final double? potassium;
  final String source;
  final int nutrientEvidenceMask;
  final Map<TrackedNutrient, double?>? evidenceValues;

  NutrientObservation observe(TrackedNutrient nutrient) {
    final explicit = evidenceValues;
    if (explicit != null) {
      final value = explicit[nutrient];
      return NutrientObservation(
        value: value ?? 0,
        available: value != null && value.isFinite && value >= 0,
      );
    }
    final value = switch (nutrient) {
      TrackedNutrient.calories => calories,
      TrackedNutrient.protein => protein,
      TrackedNutrient.carbohydrates => carbohydrates,
      TrackedNutrient.fat => fats,
      TrackedNutrient.sodium => sodium,
      TrackedNutrient.fiber => fiber,
      TrackedNutrient.potassium => potassium,
      _ => null,
    };
    if (value == null) {
      return const NutrientObservation(value: 0, available: false);
    }
    return NutrientObservation(
      value: value,
      available:
          value.isFinite &&
          value >= 0 &&
          NutrientEvidenceMask.isKnown(
            mask: nutrientEvidenceMask,
            source: source,
            nutrient: nutrient,
            value: value,
          ),
    );
  }
}

/// Full intake and known subtotals remain separate through every consumer.
class DashboardNutritionEvidence {
  DashboardNutritionEvidence(Iterable<DashboardMealItemInput> items) {
    final rows = items.toList(growable: false);
    hasItems = rows.isNotEmpty;
    _reports = Map.unmodifiable({
      for (final nutrient in const [
        TrackedNutrient.calories,
        TrackedNutrient.protein,
        TrackedNutrient.carbohydrates,
        TrackedNutrient.fat,
        TrackedNutrient.sodium,
        TrackedNutrient.fiber,
        TrackedNutrient.potassium,
      ])
        nutrient: NutrientEvidenceEngine.total([
          for (final item in rows) item.observe(nutrient),
        ]),
    });
  }

  late final bool hasItems;
  late final Map<TrackedNutrient, NutrientEvidenceReport> _reports;

  NutrientEvidenceReport report(TrackedNutrient nutrient) =>
      _reports[nutrient]!;
  double? total(TrackedNutrient nutrient) => report(nutrient).completeTotal;
}

class DashboardMealInput {
  const DashboardMealInput({
    required this.at,
    required this.dayKey,
    required this.items,
  });

  final DateTime at;
  final String dayKey;
  final List<DashboardMealItemInput> items;
}

class DashboardWaterInput {
  const DashboardWaterInput({
    required this.at,
    required this.dayKey,
    required this.amountMl,
  });

  final DateTime at;
  final String dayKey;
  final int amountMl;
}

class DashboardContextInput {
  const DashboardContextInput({required this.dayKey, required this.type});
  final String dayKey;
  final String type;
}

class DashboardDecisionMemoryInput {
  const DashboardDecisionMemoryInput({
    required this.recommendationKey,
    this.helpfulness,
  });
  final String recommendationKey;
  final int? helpfulness;
}

class DashboardIntelligenceInput {
  const DashboardIntelligenceInput({
    required this.now,
    required this.profile,
    required this.weights,
    required this.todayMeals,
    required this.todayWater,
    required this.allMeals,
    required this.allWater,
    required this.insightContexts,
    required this.allContexts,
    required this.memories,
    required this.skippedWeightToday,
    this.diaryDate,
    this.planOverrides,
  });

  final DateTime now;
  final DateTime? diaryDate;
  final DashboardProfileInput profile;
  final List<DashboardWeightInput> weights;
  final List<DashboardMealInput> todayMeals;
  final List<DashboardWaterInput> todayWater;
  final List<DashboardMealInput> allMeals;
  final List<DashboardWaterInput> allWater;
  final List<DashboardContextInput> insightContexts;
  final List<DashboardContextInput> allContexts;
  final List<DashboardDecisionMemoryInput> memories;
  final bool skippedWeightToday;
  final PlanOverrides? planOverrides;
}

class DashboardIntelligenceSnapshot {
  const DashboardIntelligenceSnapshot({
    required this.nutrition,
    required this.waterMl,
    required this.currentWeightKg,
    required this.bil,
    required this.bodyComposition,
    required this.effectiveTargets,
    required this.loggingStreak,
    required this.intelligence,
    required this.honesty,
    required this.bestAction,
    required this.changed,
    required this.recovery,
    required this.dailyReturn,
    required this.bodyTwin,
    required this.trustedBodyTwin,
    required this.progress,
    required this.recentJourneyWeights,
    required this.weeklyReview,
    required this.calorieByDay,
    required this.personalHealthAi,
  });

  final DashboardNutritionEvidence nutrition;
  double? get calories => nutrition.total(TrackedNutrient.calories);
  double? get protein => nutrition.total(TrackedNutrient.protein);
  double? get carbohydrates => nutrition.total(TrackedNutrient.carbohydrates);
  double? get fats => nutrition.total(TrackedNutrient.fat);
  double? get sodium => nutrition.total(TrackedNutrient.sodium);
  final int waterMl;
  final double currentWeightKg;
  NutrientEvidenceReport get fiberEvidence =>
      nutrition.report(TrackedNutrient.fiber);
  final BILResult bil;
  final BodyCompositionResult bodyComposition;
  final DailyTargets effectiveTargets;
  final int loggingStreak;
  final IntelligenceReport intelligence;
  final DataHonestyReport honesty;
  final BestAction bestAction;
  final WhatChangedReport changed;
  final RecoveryReport recovery;
  final DailyReturnReport dailyReturn;
  final BodyTwinReport bodyTwin;
  final DashboardTrustedBodyTwinSnapshot trustedBodyTwin;
  final ProgressAnalysis progress;
  final List<DashboardWeightInput> recentJourneyWeights;
  final WeeklyReview weeklyReview;
  final Map<DateTime, double?> calorieByDay;
  final PersonalHealthAiSnapshot personalHealthAi;
}

class DashboardIntelligenceComposer {
  const DashboardIntelligenceComposer({
    this._decisionAuthority = const TrustedDashboardDecisionAuthority(),
    this._bodyTwinAdapter = const DashboardTrustedBodyTwinAdapter(),
  });

  final DashboardDecisionAuthority _decisionAuthority;
  final DashboardTrustedBodyTwinAdapter _bodyTwinAdapter;

  DashboardIntelligenceSnapshot compose(DashboardIntelligenceInput input) {
    // A meal container survives deleting its last item. It is not evidence
    // that food was eaten, nor a recorded nutrition day.
    final todayMeals = input.todayMeals
        .where((meal) => meal.items.isNotEmpty)
        .toList(growable: false);
    final allMeals = input.allMeals
        .where((meal) => meal.items.isNotEmpty)
        .toList(growable: false);
    final todayItems = todayMeals.expand((meal) => meal.items).toList();
    final nutrition = DashboardNutritionEvidence(todayItems);
    final calories = nutrition.total(TrackedNutrient.calories);
    final protein = nutrition.total(TrackedNutrient.protein);
    final sodium = nutrition.total(TrackedNutrient.sodium);
    final waterMl = input.todayWater.fold<int>(
      0,
      (sum, row) => sum + row.amountMl,
    );
    final currentWeightKg =
        input.weights.firstOrNull?.kg ?? input.profile.currentWeightKg;
    final goalType = input.profile.targetWeightKg < currentWeightKg
        ? 'lose'
        : input.profile.targetWeightKg > currentWeightKg
        ? 'gain'
        : 'maintain';
    final body = BodyProfile(
      age: input.profile.age,
      gender: input.profile.gender,
      height: input.profile.heightCm,
      weight: currentWeightKg,
      targetWeight: input.profile.targetWeightKg,
      activityLevel: input.profile.activityLevel,
      exercises: input.profile.exercises,
      goalType: goalType,
      waistCm: input.profile.waistCm,
      neckCm: input.profile.neckCm,
      hipCm: input.profile.hipsCm,
    );
    final bil = BILEngine.calculate(
      profile: body,
      eatenCalories: calories?.round(),
      eatenProtein: protein?.round(),
      eatenPotassium: nutrition.total(TrackedNutrient.potassium)?.round(),
      drankWater: waterMl,
    );
    final bodyComposition = bil.bodyModel.composition;
    final effectiveTargets = PlanEngine.effective(
      bil.targets,
      input.planOverrides,
    );
    final mealDays = allMeals.map((row) => row.dayKey).toSet();
    final waterDays = input.allWater.map((row) => row.dayKey).toSet();
    final weightDays = input.weights
        .map((row) => row.dayKey ?? dayKeyFor(row.at))
        .toSet();
    final observedDays = {...mealDays, ...waterDays, ...weightDays};
    final diaryDate = input.diaryDate ?? input.now;
    final loggingStreak = consecutiveLoggingDays(observedDays, diaryDate);
    final comparableWeightDays = input.weights
        .where((row) => row.measurementContext != 'differentConditions')
        .length;
    final chronologicalWeights = input.weights.reversed.toList();
    final chronologicalKg = chronologicalWeights.map((row) => row.kg).toList();
    final intelligence = IntelligenceEngine.evaluate(
      calorieTarget: effectiveTargets.calories,
      proteinTarget: effectiveTargets.protein,
      waterTarget: effectiveTargets.water,
      calories: calories,
      protein: protein,
      waterMl: waterMl,
      chronologicalWeights: chronologicalKg,
      goalWeight: input.profile.targetWeightKg,
      sodium: sodium,
      trackedDays: todayItems.isEmpty && input.todayWater.isEmpty ? 0 : 1,
    );
    final honesty = DataHonestyEngine.evaluate(
      observationDays: observedDays.length,
      weightDays: weightDays.length,
      nutritionDays: mealDays.length,
      waterDays: waterDays.length,
      consistentConditionDays: comparableWeightDays,
    );
    final lowRatings = <String, int>{};
    for (final memory in input.memories) {
      if ((memory.helpfulness ?? 5) <= 2) {
        lowRatings.update(
          memory.recommendationKey,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    final suppressedActions = BestActionType.values
        .where((type) => (lowRatings[type.name] ?? 0) >= 2)
        .toSet();
    final todayKey = dayKeyFor(input.now);
    final bestAction = _decisionAuthority.choose(
      weighedToday: weightDays.contains(todayKey) || input.skippedWeightToday,
      loggingComplete: todayMeals.isNotEmpty,
      protein: protein,
      proteinTarget: effectiveTargets.protein,
      waterMl: waterMl,
      waterTarget: effectiveTargets.water,
      trackedDays: observedDays.length,
      suppressedTypes: suppressedActions,
    );
    final changed = WhatChangedEngine.compare(
      chronologicalWeights: chronologicalKg,
      comparableConditions:
          input.weights.length >= 2 &&
          input.weights[0].measurementContext ==
              input.weights[1].measurementContext &&
          input.weights[0].measurementContext != 'differentConditions',
      contextTypes: input.insightContexts.map((entry) => entry.type).toList(),
    );
    DateTime? latestTrackedAt;
    void consider(DateTime value) {
      if (latestTrackedAt == null || value.isAfter(latestTrackedAt!)) {
        latestTrackedAt = value;
      }
    }

    for (final row in input.weights) {
      consider(row.at);
    }
    for (final row in allMeals) {
      consider(row.at);
    }
    for (final row in input.allWater) {
      consider(row.at);
    }
    final recovery = RecoveryEngine.evaluate(
      now: input.now,
      lastTrackedAt: latestTrackedAt,
    );
    final dailyReturn = DailyReturnEngine.compose(
      hasWeight: weightDays.contains(todayKey),
      hasMeals: todayMeals.isNotEmpty,
      hasWater: input.todayWater.isNotEmpty,
      bestAction: bestAction,
      changed: changed,
      honesty: honesty,
      recovery: recovery,
    );
    final bodyTwin = BodyTwinEngine.simulate(
      calorieTarget: effectiveTargets.calories,
      tdee: bil.tdee.round(),
      weightDays: weightDays.length,
      nutritionDays: mealDays.length,
      observationDays: observedDays.length,
    );
    final trustedBodyTwin = _bodyTwinAdapter.build(
      asOf: input.now,
      weights: input.weights.map(
        (weight) => DashboardBodyTwinWeightObservation(
          kg: weight.kg,
          observedAt: weight.at,
          source: weight.measurementContext,
        ),
      ),
    );
    final progress = ProgressAnalysis.evaluate(
      samples: chronologicalWeights
          .map((row) => ProgressSample(date: row.at, weightKg: row.kg))
          .toList(),
      goalWeightKg: input.profile.targetWeightKg,
    );
    final recentJourneyWeights = chronologicalWeights.length > 30
        ? chronologicalWeights.sublist(chronologicalWeights.length - 30)
        : chronologicalWeights;
    final weekCutoff = dayKeyFor(input.now.subtract(const Duration(days: 6)));
    final diaryWeekCutoff = dayKeyFor(
      DateTime(diaryDate.year, diaryDate.month, diaryDate.day - 6),
    );
    final weeklyReview = WeeklyReviewEngine.evaluate(
      weightDays: chronologicalWeights
          .where((row) => dayKeyFor(row.at).compareTo(weekCutoff) >= 0)
          .map((row) => dayKeyFor(row.at))
          .toSet()
          .length,
      nutritionDays: allMeals
          .where((row) => row.dayKey.compareTo(diaryWeekCutoff) >= 0)
          .map((row) => row.dayKey)
          .toSet()
          .length,
      waterDays: input.allWater
          .where((row) => row.dayKey.compareTo(diaryWeekCutoff) >= 0)
          .map((row) => row.dayKey)
          .toSet()
          .length,
      contextDays: input.allContexts
          .where((row) => row.dayKey.compareTo(weekCutoff) >= 0)
          .map((row) => row.dayKey)
          .toSet()
          .length,
      weeklyWeightChangeKg: progress.weeklyDirectionKg,
    );
    final itemsByDay = <DateTime, List<DashboardMealItemInput>>{};
    for (final meal in allMeals) {
      final persisted = DateTime.tryParse(meal.dayKey);
      final day = persisted != null && dayKeyFor(persisted) == meal.dayKey
          ? persisted
          : DateTime(meal.at.year, meal.at.month, meal.at.day);
      (itemsByDay[day] ??= []).addAll(meal.items);
    }
    final calorieByDay = <DateTime, double?>{
      for (final entry in itemsByDay.entries)
        entry.key: DashboardNutritionEvidence(
          entry.value,
        ).total(TrackedNutrient.calories),
    };
    final personalHealthAi = const PersonalHealthAiEngine().evaluate(
      asOf: input.now,
      weights: [
        for (final weight in input.weights)
          WeightObservation(
            at: weight.at,
            kg: weight.kg,
            comparability: weight.measurementContext == 'sameConditions'
                ? 1
                : 0.65,
          ),
      ],
      age: input.profile.age,
      heightCm: input.profile.heightCm,
      gender: input.profile.gender,
      activityLevel: input.profile.activityLevel,
      dailyCalories: calorieByDay,
    );
    return DashboardIntelligenceSnapshot(
      nutrition: nutrition,
      waterMl: waterMl,
      currentWeightKg: currentWeightKg,
      bil: bil,
      bodyComposition: bodyComposition,
      effectiveTargets: effectiveTargets,
      loggingStreak: loggingStreak,
      intelligence: intelligence,
      honesty: honesty,
      bestAction: bestAction,
      changed: changed,
      recovery: recovery,
      dailyReturn: dailyReturn,
      bodyTwin: bodyTwin,
      trustedBodyTwin: trustedBodyTwin,
      progress: progress,
      recentJourneyWeights: recentJourneyWeights,
      weeklyReview: weeklyReview,
      calorieByDay: calorieByDay,
      personalHealthAi: personalHealthAi,
    );
  }
}

int consecutiveLoggingDays(Set<String> observedDays, DateTime now) {
  var count = 0;
  var cursor = DateTime(now.year, now.month, now.day);
  while (observedDays.contains(dayKeyFor(cursor))) {
    count += 1;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return count;
}
