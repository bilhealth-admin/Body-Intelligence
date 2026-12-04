import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/database_provider.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../data/repositories/daily_log_repository.dart';
import '../../../data/repositories/water_repository.dart';
import '../../daily_log/domain/diary_day_policy.dart';
import '../../daily_log/providers/daily_log_provider.dart'
    show dailyLogCalendarClockProvider;
import '../../daily_log/providers/diary_day_policy_provider.dart';

/// Single clock boundary for all Today/dashboard calculations.
///
/// Keeping the clock injectable prevents a dashboard render from combining
/// different calendar days across its header, streams, and intelligence
/// snapshot when midnight occurs, and makes visual evidence deterministic.
final dashboardClockProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(dailyLogCalendarClockProvider),
);

final dashboardDiaryPolicyProvider = Provider<DiaryDayPolicy>((ref) {
  return ref.watch(diaryDayPolicyProvider).asData?.value ??
      const DiaryDayPolicy.calendar();
});

/// All live Dashboard diary observations use the same active civil date.
/// Reopen streams at the next boundary even without a fresh database write.
final dashboardDiaryDayProvider = Provider.autoDispose<DiaryDayAssignment>((
  ref,
) {
  final day = ref
      .watch(dashboardDiaryPolicyProvider)
      .resolve(occurredAt: ref.watch(dashboardClockProvider)());
  final delay = day.nextBoundaryInstant.difference(day.eventInstant);
  if (delay > Duration.zero) {
    final timer = Timer(delay, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return day;
});

final todayMealsProvider = StreamProvider<List<MealWithItems>>((ref) {
  final day = ref.watch(
    dashboardDiaryDayProvider.select(
      (assignment) => assignment.localDisplayDate,
    ),
  );
  return MealRepository(ref.watch(databaseProvider)).watchMealsForDate(day);
});

final todayWaterProvider = StreamProvider<List<WaterEntry>>((ref) {
  final day = ref.watch(
    dashboardDiaryDayProvider.select(
      (assignment) => assignment.localDisplayDate,
    ),
  );
  return WaterRepository(ref.watch(databaseProvider)).watchForDay(day);
});

final allMealsProvider = StreamProvider<List<MealWithItems>>((ref) {
  return MealRepository(ref.watch(databaseProvider)).watchAll();
});

final allWaterProvider = StreamProvider<List<WaterEntry>>((ref) {
  return WaterRepository(ref.watch(databaseProvider)).watchAll();
});

/// Historical activity evidence used by the dashboard trend cards.
///
/// Keeping this beside the other dashboard streams ensures the reference-style
/// Steps card is backed by the same local ledger as Progress, not a placeholder.
final dashboardDailyLogsProvider = StreamProvider<List<DailyLog>>((ref) {
  return DailyLogRepository(ref.watch(databaseProvider)).watchAll();
});
