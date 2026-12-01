import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('More and Settings remain separate reference hierarchies', () {
    final more = File(
      'lib/features/settings/settings_page.dart',
    ).readAsStringSync();
    final settings = File(
      'lib/features/settings/reference_settings_home_page.dart',
    ).readAsStringSync();

    for (final section in const [
      'Account & profile',
      'Diary & goals',
      'Health preferences',
      'Privacy & notifications',
    ]) {
      expect(more, contains("title: copy('$section')"), reason: section);
    }
    for (final label in const [
      'My Profile',
      'Intermittent Fasting',
      'Sleep',
      'Recipe Discovery',
      'Goals',
      'Progress',
      'Weekly Report',
      'Nutrition',
      'My Meals, Recipes & Foods',
      'Reminders',
      'Apps & Devices',
      'Steps',
      'Community',
      'Friends',
      'Messages',
      'Settings',
      'Sharing & Privacy',
      'Help',
      'Sync',
    ]) {
      final index = more.indexOf("copy('$label')");
      expect(index, greaterThan(-1), reason: label);
    }
    expect(
      more,
      contains("_CloudSyncRow(label: copy('Sync'), status: cloudSyncStatus)"),
    );
    expect(
      more,
      contains('wellnessWorkoutVideosAndRoutinesTitle(context)'),
      reason: 'the workout destination must use the shared localized title',
    );

    var previous = -1;
    for (final label in const [
      'Profile',
      'App Appearance',
      'Diary Settings',
      'Sharing & Privacy',
      'My Exercises',
      'Weekly Nutrition Settings',
      'Push Notifications',
      'Logout',
    ]) {
      final index = settings.indexOf("copy('$label')");
      expect(index, greaterThan(previous), reason: label);
      previous = index;
    }
    expect(more, contains("'/settings/preferences'"));
    expect(settings, isNot(contains('Today dashboard')));
  });

  test('reference destinations remain functional routes', () {
    final more = File(
      'lib/features/settings/settings_page.dart',
    ).readAsStringSync();
    final settings = File(
      'lib/features/settings/reference_settings_home_page.dart',
    ).readAsStringSync();
    final combined = '$more\n$settings';
    for (final route in const [
      '/plans',
      '/profile-settings',
      '/wellness/fasting',
      '/wellness/sleep',
      '/wellness/recipes',
      '/wellness/workouts/routines',
      '/history',
      '/weekly-report',
      '/challenges',
      '/nutrition?from=settings',
      '/notification-settings',
      '/connected-health',
      '/community',
      '/community/connections',
      '/community/messages',
      '/settings/preferences',
      '/help',
      '/settings/appearance',
      '/settings/diary',
      '/settings/sharing-privacy',
      '/wellness/workouts/log',
      '/settings/nutrition-goals',
    ]) {
      expect(combined, contains("'$route'"), reason: route);
    }
    final connections = File(
      'lib/features/community/presentation/community_connections_page.dart',
    ).readAsStringSync();
    expect(connections, contains("'/community/people'"));
    expect(
      more,
      contains("_MoreRow(copy('Friends'), '/community/connections')"),
      reason:
          'Friends opens existing connections; discovery remains inside it.',
    );
  });
}
