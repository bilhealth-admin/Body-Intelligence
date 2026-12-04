import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_provider.dart';
import '../../../data/database/date_keys.dart';
import '../../../shared/widgets/bil_compact_activity_indicator.dart';
import '../domain/diary_day_policy.dart';
import '../providers/daily_log_provider.dart';
import '../providers/diary_capture_day.dart';

part 'diary_current_day_route.dart';

/// An in-app entry can supply its own civil day instead of changing the root
/// diary selection shared by ordinary links and history visits.
final class DiaryRouteDay {
  DiaryRouteDay({required this.date, required this.database, this.assignment});

  final DateTime date;
  final AppDatabase database;
  final DiaryDayAssignment? assignment;
  DateTime? _selection;
  DiaryDayAssignment? _selectedAssignment;

  static DiaryRouteDay? fromExtra(Object? extra) => switch (extra) {
    DiaryRouteDay() => extra,
    DiaryMealPhotoRoute() => extra.day,
    DiaryCurrentDayRoute() => extra._resolved,
    _ => null,
  };

  DateTime? selectedDateFor(AppDatabase activeDatabase) =>
      identical(database, activeDatabase) ? _selection ?? date : null;

  DiaryDayAssignment? selectedAssignmentFor(AppDatabase activeDatabase) {
    final selected = selectedDateFor(activeDatabase);
    final evidence = _selectedAssignment ?? assignment;
    return selected != null && evidence?.dayKey == dayKeyFor(selected)
        ? evidence
        : null;
  }

  static Widget wrap(Object? extra, Widget child) {
    if (extra is DiaryCurrentDayRoute) {
      return _DiaryCurrentDayBoundary(request: extra, child: child);
    }
    final day = fromExtra(extra);
    return day == null ? child : _DiaryRouteDayScope(day: day, child: child);
  }

  /// Child pages inherit the route's current selection, including a manual
  /// date change, while ordinary routes continue sharing the root selection.
  static DiaryRouteDay? fromSelection(BuildContext context, WidgetRef ref) {
    if (context.getInheritedWidgetOfExactType<_DiaryRouteDayMarker>() == null) {
      return null;
    }
    return DiaryRouteDay(
      date: ref.read(selectedLogDateProvider),
      database: ref.read(databaseProvider),
      assignment: ref.read(selectedDiaryDayAssignmentProvider),
    );
  }

  /// A navigator overlay is above the diary page's local ProviderScope.
  static Widget inheritForOverlay(BuildContext origin, Widget child) {
    if (origin.getInheritedWidgetOfExactType<_DiaryRouteDayMarker>() == null) {
      return child;
    }
    return UncontrolledProviderScope(
      container: ProviderScope.containerOf(origin, listen: false),
      child: _DiaryRouteDayMarker(child: child),
    );
  }
}

final class DiaryMealPhotoRoute {
  const DiaryMealPhotoRoute({
    required this.day,
    required this.image,
    required this.occurredAt,
    this.returnByPop = false,
  });

  final DiaryRouteDay day;
  final XFile image;
  final DateTime occurredAt;
  final bool returnByPop;
}

class _DiaryRouteDayScope extends StatelessWidget {
  const _DiaryRouteDayScope({required this.day, required this.child});

  final DiaryRouteDay day;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      key: ObjectKey(day),
      overrides: [
        selectedDiaryDayAssignmentProvider.overrideWith((ref) {
          final database = ref.watch(databaseProvider);
          if (!identical(database, day.database)) return null;
          return day.assignment ??
              const DiaryDayPolicy.calendar().resolve(
                occurredAt: ref.read(dailyLogCalendarClockProvider)(),
                selectedDate: day.date,
              );
        }),
        selectedLogDateProvider.overrideWith((ref) {
          // Recompute the default if this route survives a database/owner
          // switch. Never carry one owner's selected day into another.
          final database = ref.watch(databaseProvider);
          return DateUtils.dateOnly(
            identical(database, day.database)
                ? day.date
                : ref.read(currentDiaryDayResolverProvider)().localDisplayDate,
          );
        }),
      ],
      child: Consumer(
        child: _DiaryRouteDayMarker(child: child),
        builder: (_, ref, child) {
          final date = ref.watch(selectedLogDateProvider);
          final assignment = ref.watch(selectedDiaryDayAssignmentProvider);
          if (identical(ref.watch(databaseProvider), day.database)) {
            day._selection = date;
            day._selectedAssignment = assignment;
          }
          return child!;
        },
      ),
    );
  }
}

class _DiaryRouteDayMarker extends InheritedWidget {
  const _DiaryRouteDayMarker({required super.child});

  @override
  bool updateShouldNotify(_DiaryRouteDayMarker oldWidget) => false;
}
