import 'dart:io';

import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:flutter_test/flutter_test.dart';

String _librarySource(String path) {
  final library = File(path);
  final entrypoint = library.readAsStringSync();
  final parts = RegExp(r"part '([^']+)';")
      .allMatches(entrypoint)
      .map((match) => File('${library.parent.path}/${match.group(1)!}'));
  return <String>[
    entrypoint,
    for (final part in parts) part.readAsStringSync(),
  ].join('\n');
}

void main() {
  test('diary permits future planning and keeps both date directions', () {
    final source = _librarySource('lib/features/daily_log/daily_log_page.dart');

    expect(source, contains('today.year + 1'));
    final controls = File(
      'lib/features/daily_log/presentation/diary_calendar_navigation.dart',
    ).readAsStringSync();
    expect(controls, contains('DateUtils.addDaysToDate(day, delta)'));
    expect(controls, contains('step(-1)'));
    expect(controls, contains('step(1)'));
    expect(source, contains('lastDate: latestPlannableDate'));

    final mutations = File(
      'lib/features/daily_log/daily_log_mutation_actions.dart',
    ).readAsStringSync();
    expect(mutations, contains('committedDate: committedDate'));
    expect(mutations, contains('dailyLogShouldExportNutritionSample('));

    final today = DateTime(2026, 8, 30, 9);
    expect(
      dailyLogShouldExportNutritionSample(
        selectedDate: today.subtract(const Duration(days: 1)),
        now: today,
      ),
      isTrue,
    );
    expect(
      dailyLogShouldExportNutritionSample(selectedDate: today, now: today),
      isTrue,
    );
    expect(
      dailyLogShouldExportNutritionSample(
        selectedDate: today.add(const Duration(days: 1)),
        now: today,
      ),
      isFalse,
      reason:
          'A planned future meal must not be exported as consumed health data.',
    );
  });

  test(
    'Today summary uses the real calorie target without duplicate totals',
    () {
      final source = File(
        'lib/features/daily_log/presentation/daily_log_summary_widgets.dart',
      ).readAsStringSync();

      expect(source, contains('calorieGoal: calorieGoal'));
      expect(source, contains("Key('daily-summary-calories-progress')"));
      expect(source, contains("Key('daily-summary-calories-value')"));
      expect(source, isNot(contains("Key('daily-log-summary-ring-raised')")));
    },
  );

  test(
    'meal logging opens a focused meal page without duplicate capture UI',
    () {
      final page = _librarySource('lib/features/daily_log/daily_log_page.dart');
      final entry = File(
        'lib/features/daily_log/daily_log_meal_entry.dart',
      ).readAsStringSync();

      expect(page, contains("Key('daily-log-focused-meal-page')"));
      expect(
        page,
        matches(RegExp(r"Key\(\s*'daily-meal-detail-title'\s*,?\s*\)")),
      );
      expect(entry, contains('SearchAnchor('));
      expect(entry, isNot(contains("Key('daily-search-barcode')")));
      expect(entry, isNot(contains("Key('daily-search-voice')")));
      expect(entry, isNot(contains("Key('daily-search-meal-selector')")));
    },
  );

  test('shell back returns root tabs to dashboard before Android exits', () {
    final shell = File(
      'lib/app/router/responsive_app_shell.dart',
    ).readAsStringSync();

    expect(shell, contains('final hasRouteHistory = context.canPop()'));
    expect(shell, contains('canPop: hasRouteHistory'));
    expect(shell, contains("context.go('/dashboard')"));
    expect(shell, contains('defaultTargetPlatform == TargetPlatform.android'));
    expect(shell, contains('SystemNavigator.pop()'));
  });

  test('weight context uses one selected icon and local condition labels', () {
    final checkIn = File(
      'lib/features/daily_check_in/daily_check_in_page.dart',
    ).readAsStringSync();

    expect(
      checkIn,
      contains("('morning', 'Morning', Icons.wb_sunny_outlined)"),
    );
    expect(checkIn, contains("'After eating',"));
    expect(checkIn, contains('Icons.restaurant_outlined'));
    expect(checkIn, contains("'Different time',"));
    expect(checkIn, contains('Icons.schedule_rounded'));
    expect(checkIn, contains('showCheckmark: false'));
  });

  test('workout library exposes catalog videos and a programs action', () {
    final page = File(
      'lib/features/wellness/presentation/bil_workout_routines_page.dart',
    ).readAsStringSync();
    final library = File(
      'lib/features/wellness/presentation/bil_workout_routines_library.dart',
    ).readAsStringSync();
    final wall = File(
      'lib/features/wellness/presentation/bil_workout_videos_wall.dart',
    ).readAsStringSync();

    expect(library, contains("ValueKey('workout-video-library-header')"));
    expect(library, contains("'Search verified workouts'"));
    expect(
      library,
      contains(
        RegExp(r"ValueKey\(\s*'workout-video-pack-not-installed'\s*,?\s*\)"),
      ),
    );
    expect(library, contains('catalogItems: items'));
    expect(library, contains('visibleItems: visible'));
    expect(wall, contains('canonicalWorkoutVideoPayloads('));
    expect(wall, contains('totalCount: section.items.length'));
    expect(
      RegExp(
        r'''["'][^"'\r\n]*\$(?:\{[A-Za-z_]\w*\}|[A-Za-z_]\w*)[^"'\r\n]*\bvideos?\b[^"'\r\n]*["']|["'][^"'\r\n]*\bvideos?\b[^"'\r\n]*\$(?:\{[A-Za-z_]\w*\}|[A-Za-z_]\w*)[^"'\r\n]*["']''',
        caseSensitive: false,
      ).allMatches('$page\n$library'),
      isEmpty,
    );
    expect(library, isNot(contains("'300+ home workout videos'")));
    expect(page, contains("ValueKey('workout-library-options')"));
    expect(page, contains("ValueKey('workout-programs-action')"));
    expect(page, contains('value: _WorkoutLibraryAction.programs'));
    expect(
      page,
      contains("_WorkoutLibraryAction.programs => '/wellness/workouts/log'"),
    );
  });

  test('dashboard uses shared value locks without repeated Premium badges', () {
    final benchmark = _librarySource(
      'lib/features/dashboard/widgets/premium_dashboard_benchmark.dart',
    );
    final sections = File(
      'lib/features/dashboard/widgets/dashboard_reference_phone_sections.dart',
    ).readAsStringSync();

    expect(benchmark, contains('PremiumDashboardCardLock('));
    expect(benchmark, contains("Key('dashboard-macros-premium-lock')"));
    expect(benchmark, contains("Key('dashboard-heart-premium-lock')"));
    expect(benchmark, isNot(contains('PremiumLabelBadge(')));
    expect(sections, isNot(contains('PremiumLabelBadge')));
    expect(sections, isNot(contains('Icons.lock')));
    expect(sections, isNot(contains('Icons.lock_outline')));
  });

  test(
    'dashboard fitness widget keeps live readings inside the watch and card is the navigation target',
    () {
      final source = File(
        'lib/features/connected_health/widgets/connected_health_card.dart',
      ).readAsStringSync();

      expect(source, contains("Key('dashboard-live-fitness-watch-slot')"));
      expect(source, contains('LiveHealthWatch('));
      expect(source, contains('showMetrics: true'));
      expect(source, contains('onStepsTap:'));
      expect(source, contains('onHeartTap:'));
      expect(source, contains("Key('dashboard-compact-health-hub')"));
      final watch = source.indexOf("Key('dashboard-live-fitness-watch-slot')");
      final hub = source.lastIndexOf("Key('dashboard-compact-health-hub')");
      expect(watch, greaterThan(hub));
      expect(source, isNot(contains('Manage fitness sources')));
    },
  );

  test('shipping BLE and Android permissions remain fitness-only', () {
    final androidBridge = File(
      'android/app/src/experimental/kotlin/com/bilhealth/bodyintelligencelog/BILFitnessBleBridge.kt',
    ).readAsStringSync();
    final iosBridge = File(
      'ios/Runner/BILFitnessBleBridge.swift',
    ).readAsStringSync();
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    for (final bridge in [androidBridge, iosBridge]) {
      expect(bridge, contains('181D'));
      expect(bridge, contains('181B'));
      expect(bridge, contains('180D'));
      expect(bridge, contains('2A9D'));
      expect(bridge, contains('2A9C'));
      expect(bridge, contains('2A37'));
      for (final clinicalGatt in ['1810', '1808', '1822', '1809']) {
        expect(bridge, isNot(contains('"$clinicalGatt"')));
      }
      for (final clinicalCharacteristic in ['2A35', '2A18', '2A5F', '2A6E']) {
        expect(bridge, isNot(contains('"$clinicalCharacteristic"')));
      }
    }
    for (final permission in [
      'READ_BLOOD_PRESSURE',
      'READ_BLOOD_GLUCOSE',
      'READ_OXYGEN_SATURATION',
      'READ_BODY_TEMPERATURE',
    ]) {
      expect(manifest, isNot(contains(permission)));
    }
  });
}
