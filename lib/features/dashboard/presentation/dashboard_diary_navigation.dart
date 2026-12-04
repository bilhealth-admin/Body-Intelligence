import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/database/database_provider.dart';
import '../../daily_log/presentation/diary_route_day_scope.dart';
import '../providers/dashboard_provider.dart';

void openDashboardDiaryToday(
  BuildContext context,
  String location, {
  bool push = false,
}) {
  ProviderContainer? container;
  try {
    container = ProviderScope.containerOf(context, listen: false);
  } on StateError {
    // Standalone presentation previews still use their ordinary route.
  }
  final entry = container == null
      ? null
      : DiaryRouteDay(
          date: container
              .read(dashboardDiaryPolicyProvider)
              .resolve(occurredAt: container.read(dashboardClockProvider)())
              .localDisplayDate,
          database: container.read(databaseProvider),
        );
  if (push) {
    context.push(location, extra: entry);
  } else {
    context.go(location, extra: entry);
  }
}
