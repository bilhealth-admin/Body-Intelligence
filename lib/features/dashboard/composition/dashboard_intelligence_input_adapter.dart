import '../../../data/database/app_database.dart';
import '../../../data/database/date_keys.dart';
import '../../../data/database/meal_food_evidence.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../../engine/plan_engine.dart';
import '../../daily_log/domain/daily_body_context_codec.dart';
import '../domain/dashboard_intelligence_composer.dart';

/// Adapts persisted dashboard records to the engine-facing input contract.
///
/// This is deliberately a one-way boundary: database rows may enter here, while
/// the intelligence composer remains independent of Drift and repositories.
final class DashboardIntelligenceInputAdapter {
  const DashboardIntelligenceInputAdapter();

  DashboardIntelligenceInput adapt({
    required DateTime now,
    required UserProfileData profile,
    required List<WeightEntry> weights,
    required List<MealWithItems> todayMeals,
    required List<WaterEntry> todayWater,
    required List<MealWithItems> allMeals,
    required List<WaterEntry> allWater,
    required List<DailyLog> dailyLogs,
    required List<LifeContextEntry> todayContexts,
    required List<LifeContextEntry> allContexts,
    required List<DecisionMemory> memories,
    required bool skippedWeightToday,
    required PlanSetting? planSetting,
    DateTime? diaryDate,
    BodyMeasurementEntry? latestBodyMeasurement,
    NutritionGoalTarget? dailyNutritionTarget,
  }) {
    final diaryKey = dayKeyFor(diaryDate ?? now);
    // Dashboard streams normally query the active local day. Keep this
    // composition boundary defensive as well: during a midnight rollover or
    // provider refresh, Riverpod can briefly retain the previous stream value.
    // Old rows must remain available to history engines, but they must never be
    // presented to One Best Action as today's recorded evidence.
    final currentDayMeals = todayMeals.where(
      (row) => row.meal.dayKey == diaryKey,
    );
    final currentDayWater = todayWater.where((row) => row.dayKey == diaryKey);
    final calendarKey = dayKeyFor(now);
    final bridgedContexts = <DashboardContextInput>[
      for (final row in dailyLogs)
        for (final type in DailyBodyContextCodec.engineTypes(row.notes))
          DashboardContextInput(dayKey: row.dayKey, type: type),
    ];
    return DashboardIntelligenceInput(
      now: now,
      diaryDate: diaryDate,
      profile: DashboardProfileInput(
        age: profile.age,
        gender: profile.gender,
        heightCm: profile.height,
        currentWeightKg: weights.isEmpty
            ? profile.currentWeight
            : weights.first.weight,
        targetWeightKg: profile.targetWeight,
        activityLevel: profile.activityLevel,
        exercises: profile.exercises,
        neckCm: latestBodyMeasurement?.neckCm ?? profile.neck,
        waistCm: latestBodyMeasurement?.waistCm ?? profile.waist,
        hipsCm: latestBodyMeasurement?.hipsCm,
      ),
      weights: [..._adaptWeights(weights)],
      todayMeals: [..._adaptMeals(currentDayMeals.toList(growable: false))],
      todayWater: [..._adaptWater(currentDayWater.toList(growable: false))],
      allMeals: [..._adaptMeals(allMeals)],
      allWater: [..._adaptWater(allWater)],
      insightContexts: _dedupeContexts([
        for (final row in todayContexts)
          if (row.useInInsights)
            DashboardContextInput(dayKey: row.dayKey, type: row.type),
        ...bridgedContexts.where((row) => row.dayKey == calendarKey),
      ]),
      allContexts: _dedupeContexts([
        for (final row in allContexts)
          DashboardContextInput(dayKey: row.dayKey, type: row.type),
        ...bridgedContexts,
      ]),
      memories: [
        for (final row in memories)
          DashboardDecisionMemoryInput(
            recommendationKey: row.recommendationKey,
            helpfulness: row.helpfulness,
          ),
      ],
      skippedWeightToday: skippedWeightToday,
      planOverrides: dailyNutritionTarget != null
          ? PlanOverrides(
              calories: dailyNutritionTarget.calories.round(),
              protein: dailyNutritionTarget.proteinGrams.round(),
              carbs: dailyNutritionTarget.carbsGrams.round(),
              fats: dailyNutritionTarget.fatGrams.round(),
              fiber: planSetting?.overrideFiber,
              water: planSetting?.overrideWater,
            )
          : planSetting == null
          ? null
          : PlanOverrides(
              calories: planSetting.overrideCalories,
              protein: planSetting.overrideProtein,
              carbs: planSetting.overrideCarbs,
              fats: planSetting.overrideFats,
              fiber: planSetting.overrideFiber,
              water: planSetting.overrideWater,
            ),
    );
  }

  List<DashboardContextInput> _dedupeContexts(
    Iterable<DashboardContextInput> rows,
  ) {
    final seen = <String>{};
    return [
      for (final row in rows)
        if (seen.add('${row.dayKey}\u0000${row.type}')) row,
    ];
  }

  Iterable<DashboardWeightInput> _adaptWeights(List<WeightEntry> rows) sync* {
    for (final row in rows) {
      yield DashboardWeightInput(
        at: row.date,
        kg: row.weight,
        measurementContext: row.measurementContext,
        dayKey: row.dayKey,
      );
    }
  }

  Iterable<DashboardMealInput> _adaptMeals(List<MealWithItems> rows) sync* {
    for (final row in rows) {
      yield DashboardMealInput(
        at: row.meal.date,
        dayKey: row.meal.dayKey,
        items: [
          for (final item in row.items)
            DashboardMealItemInput(
              calories: item.calories,
              protein: item.protein,
              carbohydrates: item.carbs,
              fats: item.fats,
              sodium: item.sodium,
              fiber: item.fiber,
              potassium: item.potassium,
              source: item.foodSourceSnapshot,
              nutrientEvidenceMask: item.nutrientEvidenceMask,
              evidenceValues: MealFoodEvidence.read(
                item,
                ownerKey: row.ownerKey,
              ).values,
            ),
        ],
      );
    }
  }

  Iterable<DashboardWaterInput> _adaptWater(List<WaterEntry> rows) sync* {
    for (final row in rows) {
      yield DashboardWaterInput(
        at: row.occurredAt,
        dayKey: row.dayKey,
        amountMl: row.amountMl,
      );
    }
  }
}
