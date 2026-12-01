import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:drift/drift.dart' show Variable;

import '../../../data/database/app_database.dart';
import '../../../data/database/database_provider.dart';
import '../../../data/database/date_keys.dart';
import '../../../data/repositories/daily_log_repository.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../../data/repositories/water_repository.dart';
import '../../foods/providers/food_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../../nutrition/providers/nutrition_goal_snapshot_provider.dart';

final dailyLogCalendarClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

final selectedLogDateProvider = StateProvider<DateTime>((ref) {
  // Seed the selected date when opening a diary. The current calendar day
  // may advance while the user continues working in this selected visit.
  final now = ref.read(dailyLogCalendarClockProvider)().toLocal();
  return DateTime(now.year, now.month, now.day);
});

final dailyLogRepositoryProvider = Provider<DailyLogRepository>((ref) {
  final database = ref.watch(databaseProvider);
  return DailyLogRepository(database);
});

/// Retire a pending date picker or exercise confirmation after an owner/day visit changes,
/// including A -> B -> A. This token does not convey authorization.
final diaryDateVisitProvider = Provider<Object>((ref) {
  ref.watch(dailyLogRepositoryProvider);
  ref.watch(selectedLogDateProvider);
  return Object();
});

final dailyLogExerciseVisitProvider = diaryDateVisitProvider;

/// Marks only days containing a current food entry in this owner's diary.
/// Opening a day or starting an empty meal never marks it as logged.
final diaryWeekFoodDaysProvider = StreamProvider.autoDispose
    .family<Set<String>, DateTime>((ref, selected) {
      final db = ref.watch(databaseProvider);
      final first = DateTime(selected.year, selected.month, selected.day - 3);
      final last = DateTime(selected.year, selected.month, selected.day + 3);
      return db
          .customSelect(
            'SELECT DISTINCT m.day_key FROM meals m JOIN meal_items i ON m.id = i.meal_id '
            'WHERE m.deleted_at IS NULL AND i.deleted_at IS NULL AND m.day_key BETWEEN ? AND ?',
            variables: [
              Variable.withString(dayKeyFor(first)),
              Variable.withString(dayKeyFor(last)),
            ],
            readsFrom: {db.meals, db.mealItems},
          )
          .watch()
          .map(
            (rows) => rows.map((row) => row.read<String>('day_key')).toSet(),
          );
    });

final latestDailyLogProvider = StreamProvider<DailyLog?>((ref) {
  final repository = ref.watch(dailyLogRepositoryProvider);
  return repository.watchLatest();
});

final selectedDailyLogProvider = StreamProvider<DailyLog?>((ref) {
  final date = ref.watch(selectedLogDateProvider);
  return ref.watch(dailyLogRepositoryProvider).watchForDay(date);
});

/// Authoritative open/closed snapshot for the selected diary day.
///
/// This is deliberately separate from [selectedDailyLogProvider]: completing
/// a diary freezes the nutrition snapshot, while reopening returns the day to
/// live meal totals.
final selectedDailyLedgerProvider = FutureProvider<AuthoritativeDailyLedger>((
  ref,
) {
  final date = ref.watch(selectedLogDateProvider);
  return ref.watch(dailyLogRepositoryProvider).readLedger(date);
});

final dailyMealsProvider = StreamProvider<List<MealWithItems>>((ref) {
  final date = ref.watch(selectedLogDateProvider);
  return ref.watch(mealRepositoryProvider).watchMealsForDate(date);
});

final usualMealsProvider =
    FutureProvider.family<List<UsualMealCandidate>, String>(
      (ref, type) => ref.watch(mealRepositoryProvider).usualMeals(type: type),
    );

final waterRepositoryProvider = Provider<WaterRepository>((ref) {
  return WaterRepository(ref.watch(databaseProvider));
});

final dailyWaterProvider = StreamProvider<List<WaterEntry>>((ref) {
  final date = ref.watch(selectedLogDateProvider);
  return ref.watch(waterRepositoryProvider).watchForDay(date);
});

final dailyLogPreferenceProvider = StreamProvider.family<bool, String>((
  ref,
  key,
) {
  const enabledByDefault = <String>{
    'diary.showAllMeals',
    'diary.foodInsights',
    'diary.alwaysShowWater',
  };
  return ref
      .watch(preferencesRepositoryProvider)
      .watch(key)
      .map(
        (value) =>
            value == null ? enabledByDefault.contains(key) : value == 'true',
      );
});

final dailyNutritionGoalPreferenceProvider =
    StreamProvider.family<String?, String>((ref, key) {
      return ref.watch(preferencesRepositoryProvider).watch(key);
    });

/// The default target stored by Calorie and macro goals.
///
/// Daily Log deliberately owns this adapter so Today, scheduled days, and
/// meal cards resolve the same target without depending on Dashboard widgets.
final defaultNutritionGoalTargetProvider = Provider<NutritionGoalTarget?>((
  ref,
) {
  return defaultNutritionGoalTargetFromPreferences({
    for (final key in defaultNutritionGoalPreferenceKeys)
      key: ref
          .watch(nutritionGoalCurrentSnapshotProvider)
          ?.goals[key]
          ?.value
          ?.toString(),
  });
});

final diaryMealNamesProvider = StreamProvider<List<String?>>((ref) {
  final repository = ref.watch(preferencesRepositoryProvider);
  return Stream<List<String?>>.multi((controller) {
    final subscriptions = <dynamic>[];
    final values = List<String?>.filled(4, null);
    final received = List<bool>.filled(4, false);
    for (var i = 0; i < 4; i++) {
      subscriptions.add(
        repository.watch('diary.mealName.$i').listen((value) {
          values[i] = value;
          received[i] = true;
          if (received.every((ready) => ready)) {
            controller.add([
              for (final configured in values) configured?.trim(),
            ]);
          }
        }, onError: controller.addError),
      );
    }
    controller.onCancel = () async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    };
  });
});
