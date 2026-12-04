import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/database/app_database.dart';
import '../../data/database/date_keys.dart';
import '../../features/daily_log/domain/diary_day_policy.dart';
import '../../features/daily_log/presentation/diary_route_day_scope.dart';
import '../../features/daily_log/providers/daily_log_provider.dart';

DateTime? quickAddExplicitDiaryDate(
  GoRouterState route,
  ProviderContainer container,
  AppDatabase database,
) {
  if (quickAddAdmittedDiaryDay(route, container, database) != null) return null;
  final scopedDay = DiaryRouteDay.fromExtra(route.extra);
  if (scopedDay != null) return scopedDay.selectedDateFor(database);
  if (route.extra is DiaryCurrentDayRoute) return null;
  return switch (route.uri.path) {
    '/daily-log' ||
    '/daily-log/water' ||
    '/daily-log/body-context' => container.read(selectedLogDateProvider),
    _ => null,
  };
}

/// Reuse the displayed day of an already admitted visit without converting a
/// policy-computed day into a date chosen by the user.
DiaryDayAssignment? quickAddAdmittedDiaryDay(
  GoRouterState route,
  ProviderContainer container,
  AppDatabase database,
) {
  final scopedDay = DiaryRouteDay.fromExtra(route.extra);
  if (scopedDay == null && route.extra is DiaryCurrentDayRoute) return null;
  final assignment = scopedDay != null
      ? scopedDay.selectedAssignmentFor(database)
      : switch (route.uri.path) {
          '/daily-log' || '/daily-log/water' || '/daily-log/body-context' =>
            container.read(selectedDiaryDayAssignmentProvider),
          _ => null,
        };
  if (assignment == null ||
      assignment.source == DiaryDaySource.explicitSelection) {
    return null;
  }
  final DateTime date =
      scopedDay?.selectedDateFor(database) ??
      container.read(selectedLogDateProvider);
  return assignment.dayKey == dayKeyFor(date) ? assignment : null;
}
