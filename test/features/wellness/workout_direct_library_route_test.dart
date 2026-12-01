import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'workout shortcut opens video routines and keeps logging in-library',
    () {
      final router = <String>[
        'lib/app/router/app_router.dart',
        'lib/app/router/app_wellness_routes.dart',
      ].map((path) => File(path).readAsStringSync()).join('\n');
      final routeStart = router.indexOf("path: '/wellness/workouts',");
      final nextRoute = router.indexOf(
        "path: '/wellness/workouts/routines',",
        routeStart,
      );
      final route = router.substring(routeStart, nextRoute);
      expect(route, contains('BilWorkoutRoutinesPage('));
      expect(route, isNot(contains('WorkoutEntryChooserPage')));

      final library = [
        'lib/features/wellness/presentation/bil_workout_routines_page.dart',
        'lib/features/wellness/presentation/bil_workout_routines_library.dart',
      ].map((path) => File(path).readAsStringSync()).join('\n');
      expect(library, contains("ValueKey('workout-programs-action')"));
      expect(library, contains("ValueKey('workout-library-options')"));
      expect(
        library,
        isNot(contains("ValueKey('workout-programs-inline-action')")),
      );
      expect(library, contains("ValueKey('workout-video-library-header')"));
      expect(library, isNot(contains('wellnessVerifiedWorkoutVideoCount(')));
      expect(
        library,
        isNot(contains("'\$verifiedVideoCount verified workout videos'")),
      );
      expect(library, contains("ValueKey('workout-library-filter')"));
      expect(library, isNot(contains("'300+ home workout videos'")));
      expect(library, contains("=> '/wellness/workouts/log'"));
      expect(library, isNot(contains("ValueKey('manual-workout-entry')")));
    },
  );
}
