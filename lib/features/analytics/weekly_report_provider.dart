import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/environment/app_environment.dart';
import '../../data/database/date_keys.dart';
import '../../data/database/meal_food_evidence.dart';
import '../../data/database/nutrient_evidence.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/meal_repository.dart';
import '../../engine/body_profile.dart';
import '../../engine/plan_engine.dart';
import '../dashboard/providers/dashboard_provider.dart';
import '../daily_log/providers/daily_log_provider.dart';
import '../daily_log/domain/daily_body_context_codec.dart';
import '../connected_health/providers/connected_health_provider.dart';
import '../exercise_calorie_controls/providers/exercise_calorie_providers.dart';
import '../nutrition/domain/percentage_nutrition_goals.dart';
import '../nutrition/providers/nutrition_goal_snapshot_provider.dart';
import '../profile/providers/user_profile_provider.dart';
import '../weight/providers/weight_provider.dart';
import '../wellness/domain/fasting_session.dart';
import 'weekly_report_engine.dart';

/// Current report end day follows the same opt-in diary policy as Today.
/// This is a civil-date carrier, not an event instant.
final weeklyReportClockProvider = Provider<DateTime Function()>((ref) {
  final resolve = ref.watch(currentDiaryDayResolverProvider);
  return () {
    final day = resolve().civilDate;
    return DateTime(day.year, day.month, day.day);
  };
});

final accountCreatedAtProvider = Provider<DateTime?>((ref) {
  // Weekly reports are local-first and must render before optional cloud
  // initialization completes (and in tests/local-only builds where it never
  // starts). Accessing Supabase.instance before that boundary asserts.
  if (!AppEnvironment.supabaseRuntimeReady) return null;
  final supabase = Supabase.instance;
  return DateTime.tryParse(supabase.client.auth.currentUser?.createdAt ?? '');
});

/// End date of the seven-day report window. Users may inspect any historical
/// week; future windows are never selected by the UI.
final selectedWeeklyReportDateProvider = StateProvider<DateTime>(
  // Seed once: loading/changing the policy must not move a reviewed week.
  (ref) => ref.read(weeklyReportClockProvider)(),
);

/// Presentation controller for the measured weekly report.
///
/// Repository-backed streams are the only inputs. Their loading/error states
/// flow through this provider, while calculation remains deterministic and
/// offline in [WeeklyReportEngine].
Duration? weeklyReportRetryDelay(int retryCount) {
  const delays = <Duration>[
    Duration(milliseconds: 250),
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];
  return retryCount < delays.length ? delays[retryCount] : null;
}

final weeklyReportProvider = FutureProvider.autoDispose<WeeklyReportSnapshot>(
  (ref) async {
    final selected = ref.watch(selectedWeeklyReportDateProvider);
    return _readReport(ref, ReportDateWindow.weekEnding(selected));
  },
  dependencies: [connectedHealthProvider],
  retry: (retryCount, _) {
    // iOS can need longer than a single 250 ms window to finish opening the
    // local Drift database after a cold launch. Keep recovery bounded, but let
    // the report heal in place before surfacing the manual Retry state.
    return weeklyReportRetryDelay(retryCount);
  },
);

final calendarReportProvider = FutureProvider.autoDispose
    .family<
      WeeklyReportSnapshot,
      ({CalendarReportPeriod period, DateTime selected, DateTime current})
    >(
      (ref, selection) {
        final window = ReportDateWindow.calendar(
          selection.period,
          selected: selection.selected,
          current: selection.current,
        );
        return _readReport(ref, window, includeCurrentGoalSchedule: false);
      },
      dependencies: [connectedHealthProvider],
      retry: (count, _) => weeklyReportRetryDelay(count),
    );

Future<WeeklyReportSnapshot> _readReport(
  Ref ref,
  ReportDateWindow window, {
  bool includeCurrentGoalSchedule = true,
}) async {
  final meals = await ref.watch(allMealsProvider.future);
  final water = await ref.watch(allWaterProvider.future);
  final weights = await ref.watch(weightHistoryProvider.future);
  final latestWeight = includeCurrentGoalSchedule
      ? await ref.watch(latestWeightProvider.future)
      : null;
  final bodyMeasurements = includeCurrentGoalSchedule
      ? await ref.watch(bodyMeasurementHistoryProvider.future)
      : null;
  final dailyLogs = await ref.watch(dashboardDailyLogsProvider.future);
  final connectedHealth = ref.watch(connectedHealthProvider).value;
  final profile = includeCurrentGoalSchedule
      ? await ref.watch(userProfileProvider.future)
      : null;
  final activeGoal = includeCurrentGoalSchedule
      ? await ref.watch(activeGoalProvider.future)
      : null;
  final plan = profile == null
      ? null
      : await ref.watch(planSettingProvider(profile.uuid).future);
  final goalSchedule = includeCurrentGoalSchedule
      ? await ref.watch(nutritionGoalScheduleProvider.future)
      : null;
  final goalsSnapshot = includeCurrentGoalSchedule
      ? await ref.watch(nutritionGoalSnapshotProvider.future)
      : null;
  final savedCalorieGoal = goalsSnapshot?.goals['goal.calories']?.value;
  final savedCarbsPercent = goalsSnapshot?.goals['goal.carbsPercent']?.value;
  final savedProteinPercent =
      goalsSnapshot?.goals['goal.proteinPercent']?.value;
  final savedFatPercent = goalsSnapshot?.goals['goal.fatPercent']?.value;
  final savedPercentageGoals = PercentageNutritionGoals.resolve(
    calories: savedCalorieGoal ?? 0,
    carbohydratesPercent: savedCarbsPercent ?? 0,
    proteinPercent: savedProteinPercent ?? 0,
    fatPercent: savedFatPercent ?? 0,
  );
  DateTime localDay(DateTime day) => DateTime(day.year, day.month, day.day);
  final asOf = localDay(window.last);
  final startKey = dayKeyFor(localDay(window.first));
  final endKey = dayKeyFor(asOf);
  bool inWindow(String key) =>
      key.compareTo(startKey) >= 0 && key.compareTo(endKey) <= 0;
  bool recent(DateTime value) => inWindow(dayKeyFor(value));
  final recordedMeals = meals.where((entry) => entry.items.isNotEmpty);
  final weekMeals = recordedMeals.where((entry) => inWindow(entry.meal.dayKey));
  final recommendedCalorieGoal = profile == null
      ? null
      : PlanEngine.recommend(
          BodyProfile(
            age: profile.age,
            gender: profile.gender,
            height: profile.height,
            weight: latestWeight?.weight ?? profile.currentWeight,
            targetWeight: profile.targetWeight,
            activityLevel: profile.activityLevel,
            exercises: profile.exercises,
            goalType: activeGoal?.type ?? 'maintain',
            waistCm: bodyMeasurements?.firstOrNull?.waistCm ?? profile.waist,
            neckCm: bodyMeasurements?.firstOrNull?.neckCm ?? profile.neck,
            hipCm: bodyMeasurements?.firstOrNull?.hipsCm,
          ),
        ).targets.calories.toDouble();
  final macroGoalsNeedReview =
      includeCurrentGoalSchedule &&
      ref.watch(nutritionMacroGoalsNeedReviewProvider);
  final fallbackCalorieGoal = macroGoalsNeedReview
      ? null
      : savedPercentageGoals?.calories ??
            plan?.overrideCalories?.toDouble() ??
            recommendedCalorieGoal;
  final reportDays = window.days.map(localDay);
  final dailyLogsByDay = {
    for (final entry in dailyLogs.where((entry) => inWindow(entry.dayKey)))
      entry.dayKey: entry,
  };
  final verifiedStepsByDay = <String, int>{};
  if (connectedHealth?.deviceVerified == true) {
    for (final signal in connectedHealth!.stepHistory) {
      final day = signal.observedAt.toLocal();
      if (signal.key != 'steps' || !signal.value.isFinite || signal.value < 0) {
        continue;
      }
      verifiedStepsByDay[dayKeyFor(day)] = signal.value.round();
    }
  }
  final sleepByDay = <String, WeeklySleepObservation>{};
  for (final entry in dailyLogsByDay.values) {
    final hours = entry.sleepHours;
    if (hours != null && hours.isFinite && hours > 0 && hours <= 24) {
      sleepByDay[entry.dayKey] = WeeklySleepObservation(
        dayKey: entry.dayKey,
        hours: hours,
        observedAt: entry.date,
      );
    }
  }
  if (connectedHealth?.deviceVerified == true) {
    for (final signal in connectedHealth!.signals.where(
      (signal) => signal.key == 'sleep' && signal.unit == 'h',
    )) {
      final day = _connectedSleepDay(signal.observedAt, signal.attributes);
      final key = dayKeyFor(day);
      if (!recent(day) ||
          !signal.value.isFinite ||
          signal.value <= 0 ||
          signal.value > 24) {
        continue;
      }
      final candidate = WeeklySleepObservation(
        dayKey: key,
        hours: signal.value,
        observedAt: signal.observedAt,
        deviceVerified: true,
      );
      final current = sleepByDay[key];
      if (current == null ||
          !current.deviceVerified ||
          candidate.observedAt.isAfter(current.observedAt)) {
        sleepByDay[key] = candidate;
      }
    }
  }
  final preferences = ref.watch(preferencesRepositoryProvider);
  final fastingHistory = FastingHistoryCodec.decode(
    await preferences.get('wellness_fasting_history_v1'),
  );
  String fastingDayKey(FastingHistoryEntry entry) =>
      entry.endedDayKey ?? dayKeyFor(entry.endedAt);
  final weeklyActivity = <WeeklyActivityObservation>[
    for (final day in reportDays)
      if (dailyLogsByDay[dayKeyFor(day)] != null ||
          verifiedStepsByDay[dayKeyFor(day)] != null ||
          authoritativeExerciseEnergyForDay(connectedHealth, day) != null)
        WeeklyActivityObservation(
          dayKey: dayKeyFor(day),
          steps:
              verifiedStepsByDay[dayKeyFor(day)] ??
              dailyLogsByDay[dayKeyFor(day)]?.steps,
          exerciseNotes: dailyLogsByDay[dayKeyFor(day)]?.exerciseNotes,
          estimatedBurnedCaloriesKcal: estimatedExerciseCaloriesFromNotes(
            dailyLogsByDay[dayKeyFor(day)]?.exerciseNotes,
          ),
          verifiedActiveEnergyKcal: authoritativeExerciseEnergyForDay(
            connectedHealth,
            day,
          )?.kcal,
        ),
  ];
  final savedMacroGoal = macroGoalsNeedReview || savedPercentageGoals == null
      ? null
      : WeeklyMacroMix.fromGrams((
          protein: savedPercentageGoals.proteinGrams,
          carbs: savedPercentageGoals.carbohydratesGrams,
          fat: savedPercentageGoals.fatGrams,
        ));
  final calorieGoalsByDay = <String, double>{};
  final macroGoalsByDay = <String, WeeklyMacroMix>{};
  for (final day in includeCurrentGoalSchedule ? reportDays : <DateTime>[]) {
    final dayKey = dayKeyFor(day);
    final scheduled = goalSchedule?.targetFor(day);
    final calorieGoal = scheduled?.calories ?? fallbackCalorieGoal;
    if (calorieGoal != null) calorieGoalsByDay[dayKey] = calorieGoal;
    final macroGoal = scheduled == null
        ? savedMacroGoal
        : WeeklyMacroMix.fromGrams((
            protein: scheduled.proteinGrams,
            carbs: scheduled.carbsGrams,
            fat: scheduled.fatGrams,
          ));
    if (macroGoal != null) macroGoalsByDay[dayKey] = macroGoal;
  }
  return const WeeklyReportEngine().build(
    asOf: asOf,
    window: window,
    mealCount: weekMeals.length,
    nutrition: [
      for (final meal in weekMeals)
        for (final item in meal.items) _savedFoodObservation(meal, item),
    ],
    water: [
      for (final item in water.where((entry) => inWindow(entry.dayKey)))
        WeeklyWaterObservation(dayKey: item.dayKey, amountMl: item.amountMl),
    ],
    weights: [
      for (final item in weights.where((entry) => recent(entry.date)))
        WeeklyWeightObservation(
          dayKey: dayKeyFor(item.date),
          observedAt: item.date,
          weightKg: item.weight,
        ),
    ],
    activity: weeklyActivity,
    sleep: sleepByDay.values,
    fasting: [
      for (final entry in fastingHistory.where(
        (entry) => inWindow(fastingDayKey(entry)),
      ))
        WeeklyFastingObservation(
          dayKey: fastingDayKey(entry),
          duration: entry.duration,
          reachedTarget: entry.reachedTarget,
        ),
    ],
    bodyContext: [
      for (final item in dailyLogs.where((entry) => inWindow(entry.dayKey)))
        if (DailyBodyContextCodec.engineTypes(item.notes).isNotEmpty)
          WeeklyBodyContextObservation(
            dayKey: item.dayKey,
            types: DailyBodyContextCodec.engineTypes(item.notes),
          ),
    ],
    allTimeMealCount: recordedMeals.length,
    allTimeFoodCount: meals.fold<int>(
      0,
      (total, meal) => total + meal.items.length,
    ),
    allTimeWeightCount: weights.length,
    allTimeExerciseDays: dailyLogs
        .where((entry) => entry.exerciseNotes?.trim().isNotEmpty == true)
        .length,
    allTimeSteps: _allTimeSteps(dailyLogs, verifiedStepsByDay),
    dailyCalorieGoal: includeCurrentGoalSchedule
        ? fallbackCalorieGoal?.round()
        : null,
    calorieGoalsByDay: calorieGoalsByDay,
    macroGoalsByDay: macroGoalsByDay,
    loggingStreakDays: computeWeeklyLoggingStreak(asOf, <String>{
      ...recordedMeals.map((entry) => entry.meal.dayKey),
      ...water.map((entry) => entry.dayKey),
      ...weights.map((entry) => dayKeyFor(entry.date)),
      ...dailyLogs
          .where(_hasRecordedDailyEvidence)
          .map((entry) => entry.dayKey),
      ...verifiedStepsByDay.keys,
    }),
  );
}

WeeklyNutritionObservation _savedFoodObservation(
  MealWithItems meal,
  MealItem item,
) {
  final evidence = MealFoodEvidence.read(item, ownerKey: meal.ownerKey);
  final food = evidence.isValid ? meal.foodsById[item.foodId] : null;
  final source = switch (evidence) {
    MealFoodEvidence(isValid: false) => null,
    MealFoodEvidence(vision: != null) => 'Photo estimate',
    MealFoodEvidence(recipe: != null) => 'Saved recipe',
    _ when item.foodSourceSnapshot == 'quick_add' => 'Quick Add',
    MealFoodEvidence(portion: != null) ||
    MealFoodEvidence(unit: != null) => 'Food diary',
    _ when item.foodSourceSnapshot == 'local' => 'Food diary',
    _ => item.foodSourceSnapshot,
  };
  final protein = evidence.value(TrackedNutrient.protein);
  final carbs = evidence.value(TrackedNutrient.carbohydrates);
  final fat = evidence.value(TrackedNutrient.fat);
  return WeeklyNutritionObservation(
    dayKey: meal.meal.dayKey,
    recordedMacros: protein == null || carbs == null || fat == null
        ? null
        : (protein: protein, carbs: carbs, fat: fat),
    calories: evidence.value(TrackedNutrient.calories),
    proteinG: item.protein,
    carbsG: item.carbs,
    fatG: item.fats,
    sodiumMg: item.sodium,
    foodCategory: food?.category,
    foodName: evidence.foodName ?? food?.name,
    calorieSource: source,
  );
}

int? _allTimeSteps(List<DailyLog> dailyLogs, Map<String, int> verifiedByDay) {
  final byDay = <String, int>{
    for (final entry in dailyLogs)
      if (entry.steps != null) entry.dayKey: entry.steps!,
    ...verifiedByDay,
  };
  return byDay.isEmpty ? null : byDay.values.fold<int>(0, (a, b) => a + b);
}

DateTime _connectedSleepDay(
  DateTime observedAt,
  Map<String, Object?> attributes,
) {
  final endedAt = DateTime.tryParse(attributes['endedAt']?.toString() ?? '');
  return (endedAt ?? observedAt).toLocal();
}

/// Reads only explicit estimates persisted by the workout engine. Plain text
/// notes and malformed/unsupported payloads never become invented burn data.
double? estimatedExerciseCaloriesFromNotes(String? notes) {
  if (notes == null || notes.trim().isEmpty) return null;
  var total = 0.0;
  var found = false;
  for (final line in notes.split('\n')) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) continue;
      final value = decoded['estimatedCaloriesKcal'];
      if (value is! num) continue;
      final estimate = value.toDouble();
      if (!estimate.isFinite || estimate <= 0 || estimate > 5000) continue;
      total += estimate;
      found = true;
    } on FormatException {
      // Manual notes remain valid exercise evidence, but not calorie evidence.
    }
  }
  return found ? total : null;
}

int computeWeeklyLoggingStreak(DateTime asOf, Set<String> recordedDays) {
  var streak = 0;
  var day = DateTime(asOf.year, asOf.month, asOf.day);
  while (recordedDays.contains(dayKeyFor(day))) {
    streak++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return streak;
}

bool _hasRecordedDailyEvidence(DailyLog entry) {
  return entry.steps != null ||
      entry.exerciseNotes?.trim().isNotEmpty == true ||
      entry.notes?.trim().isNotEmpty == true ||
      entry.sleepHours != null ||
      entry.weight != null ||
      entry.water != null ||
      entry.calories != null ||
      entry.protein != null ||
      entry.carbs != null ||
      entry.fats != null;
}
