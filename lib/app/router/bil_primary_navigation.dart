import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/database/database_provider.dart';
import '../../features/daily_log/presentation/diary_route_day_scope.dart';
import '../../features/daily_log/providers/daily_log_provider.dart';
import '../../features/daily_log/providers/diary_capture_day.dart';
import '../../shared/widgets/bil_reference_bottom_bar.dart';
import '../localization/app_localizations.dart';
import 'bil_quick_add_diary_day.dart';

final _latestPrimarySelection = Expando<Object>('latest BIL primary selection');

bool _isPrimaryDiary(Uri uri) =>
    uri.path == '/daily-log' &&
    uri.queryParameters.keys.every((key) => key == 'from');

/// A stable, route-specific page identity prevents a pageless detail from
/// remaining attached when two no-transition destinations replace each other.
NoTransitionPage<T> bilNoTransitionPage<T>({
  required GoRouterState state,
  required Widget child,
}) => NoTransitionPage<T>(key: state.pageKey, child: child);

/// Primary navigation is an escape destination, not an account mutation.
/// Retire legacy Navigator.push details before selecting the canonical route,
/// including when its URI is already selected underneath a detail page.
void bilSelectPrimaryTab(BuildContext context, int index) {
  if (index < 0 || index >= BilReferenceBottomBar.routes.length || index == 2) {
    throw ArgumentError.value(index, 'index', 'Quick Add is a separate action');
  }
  bilSelectPrimaryRoute(context, BilReferenceBottomBar.routes[index]);
}

/// Select an app-owned primary route while retiring active pageless details.
/// The wide shell keeps its existing destination and origin query parameters.
void bilSelectPrimaryRoute(BuildContext context, String location) {
  final router = GoRouter.of(context);
  final request = Object();
  _latestPrimarySelection[router] = request;
  if (!_dismissPrimaryDetails(context, router)) return;

  if (!_isPrimaryDiary(Uri.parse(location))) {
    router.go(location);
    return;
  }
  // An already-open Diary keeps its scoped calendar and original return path.
  if (_isPrimaryDiary(router.state.uri)) return;
  unawaited(_selectPrimaryDiary(context, router, location, request));
}

Future<void> _selectPrimaryDiary(
  BuildContext context,
  GoRouter router,
  String location,
  Object request,
) async {
  final configuration = router.routerDelegate.currentConfiguration;
  bool isCurrentSelection() =>
      context.mounted &&
      identical(_latestPrimarySelection[router], request) &&
      identical(router.routerDelegate.currentConfiguration, configuration);

  try {
    final container = ProviderScope.containerOf(context, listen: false);
    final database = container.read(databaseProvider);
    bool isCurrent() =>
        isCurrentSelection() &&
        identical(
          container,
          ProviderScope.containerOf(context, listen: false),
        ) &&
        identical(container.read(databaseProvider), database);

    final source = router.state;
    final path = source.uri.path;
    final admittedDay = quickAddAdmittedDiaryDay(source, container, database);
    DateTime? explicitDate;
    if (admittedDay == null &&
        (path == '/daily-log' || path.startsWith('/daily-log/'))) {
      final scope = DiaryRouteDay.fromExtra(source.extra);
      if (scope != null) {
        explicitDate = scope.selectedDateFor(database);
      } else if (source.extra is! DiaryCurrentDayRoute) {
        explicitDate = container.read(selectedLogDateProvider);
      }
    }
    final day = await resolveDiaryCaptureDay(
      container: container,
      database: database,
      isCurrent: isCurrent,
      enteredAt: container.read(dailyLogCalendarClockProvider)(),
      explicitDate: explicitDate,
      admittedDay: admittedDay,
    );
    if (!context.mounted ||
        !isCurrent() ||
        day == null ||
        !_dismissPrimaryDetails(context, router)) {
      return;
    }
    router.go(
      location,
      extra: DiaryRouteDay(
        date: day.localDisplayDate,
        database: database,
        assignment: day,
      ),
    );
  } on Object {
    if (context.mounted && isCurrentSelection()) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(context.strings.text('Could not open your local data')),
        ),
      );
    }
  }
}

bool _dismissPrimaryDetails(BuildContext context, GoRouter router) {
  final navigators = <NavigatorState>[];
  final contextualNavigator = Navigator.maybeOf(context);
  if (contextualNavigator != null) {
    navigators.add(contextualNavigator);
  }

  // The dock is built outside the shell's child Navigator. Its BuildContext
  // therefore resolves to the root, while a legacy detail may sit inside the
  // active shell. On a same-tab selection go() alone leaves that detail up.
  // Walk only the active match branch, never offstage historical shells.
  var activeMatches = router.routerDelegate.currentConfiguration.matches;
  while (activeMatches.isNotEmpty && activeMatches.last is ShellRouteMatch) {
    final shell = activeMatches.last as ShellRouteMatch;
    final navigator = shell.navigatorKey.currentState;
    if (navigator != null && !navigators.contains(navigator)) {
      navigators.add(navigator);
    }
    activeMatches = shell.matches;
  }
  FocusManager.instance.primaryFocus?.unfocus();
  for (final navigator in navigators.reversed) {
    var vetoed = false;
    // Never imperatively pop a GoRouter page or bypass its route contract.
    navigator.popUntil((route) {
      if (route.settings is Page || route.isFirst) {
        return true;
      }
      if (route.popDisposition == RoutePopDisposition.doNotPop) {
        vetoed = true;
        return true;
      }
      return false;
    });
    // A pending save in a nested legacy detail must not be discarded merely
    // because the primary selector lives outside that detail's Navigator.
    if (vetoed) return false;
  }
  return true;
}
