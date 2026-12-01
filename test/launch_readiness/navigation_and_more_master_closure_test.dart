import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every literal go or push destination is registered', () {
    final routeSources = Directory('lib/app/router')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .map((file) => file.readAsStringSync())
        .join('\n');
    final registered = RegExp(
      r'''path:\s*['"]([^'"]+)['"]''',
    ).allMatches(routeSources).map((match) => match.group(1)!).toSet();

    final missing = <String>[];
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in RegExp(
        r'''context\.(?:go|push)\(\s*['"]([^'"]+)['"]''',
      ).allMatches(source)) {
        final raw = match.group(1)!;
        if (raw.contains(r'$')) continue;
        final path = raw.split('?').first;
        if (!registered.contains(path)) missing.add('${file.path}: $raw');
      }
    }
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('priority white-screen routes have concrete builders', () {
    final router = Directory('lib/app/router')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .map((file) => file.readAsStringSync())
        .join('\n');
    for (final route in <String>[
      '/dashboard',
      '/daily-log',
      '/daily-log/body-context',
      '/quick-add/meal-camera',
      '/connected-health',
      '/settings',
      '/health-information-sources',
      '/analytics',
      '/profile-summary',
      '/plans',
      '/login',
      '/community',
      '/intelligence-center',
    ]) {
      expect(router, contains("path: '$route'"), reason: route);
    }
    expect(
      router,
      isNot(contains('builder: (_, _) => const SizedBox.shrink()')),
    );
    expect(router, isNot(contains('builder: (_, _) => Container()')));
  });

  test('More keeps routes, authority gates, RTL and sync boundaries', () {
    final source = [
      'lib/features/settings/settings_page.dart',
      'lib/features/settings/settings_page_polish.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    for (final route in <String>[
      '/profile-summary',
      '/plans',
      '/connected-health',
      '/settings/language',
      '/goals',
      '/history',
      '/weekly-report',
      '/analytics/nutrition',
      '/intelligence-center',
      '/settings/ai-coach',
      '/community',
      '/settings/preferences',
      '/notification-settings',
      '/settings/sharing-privacy',
      '/health-information-sources',
      '/help',
    ]) {
      expect(source, contains(route), reason: route);
    }
    expect(source, isNot(contains('aiCoachAdminAccessProvider')));
    expect(source, isNot(contains("'/admin/ai-coach'")));
    expect(source, contains('cloudManualSyncStatusProvider'));
    expect(source, contains('cloudManualSyncInlineStatus('));
    final syncStatus =
        File('lib/features/settings/cloud_sync_status_presentation.dart')
            .readAsStringSync()
            .split('Widget cloudManualSyncInlineStatus(')
            .last
            .split('String cloudManualSyncOutcomeText(')
            .first;
    expect(syncStatus, contains('TimeOfDay.fromDateTime(latest.toLocal())'));
    expect(syncStatus, isNot(contains('formatMediumDate')));
    expect(
      RegExp(r"copy\('Apps & Devices'\)").allMatches(source).length,
      1,
      reason: 'More must expose one canonical Apps & Devices destination',
    );
    expect(source, contains("Key('settings-connected-health-entry')"));
    // The Material chevron mirrors with inherited writing direction.
    expect(source, contains('Icons.chevron_right_rounded'));
    expect(source, isNot(contains('Icons.chevron_left_rounded')));
    expect(source, isNot(contains("Key('more-devices-sync-card')")));
    // Owner-approved More uses a 34dp flat tile and 20dp SF/Material glyph;
    // the obsolete raised 44dp badge must not return.
    final flatIcon = File(
      'lib/features/settings/settings_page_polish.dart',
    ).readAsStringSync().split('class _CloudSyncRow').first;
    expect(flatIcon, contains('return BilFlatIcon('));
    expect(flatIcon, contains('size: 34,'));
    expect(flatIcon, contains('iconSize: 20,'));
    expect(flatIcon, isNot(contains('boxShadow:')));
    expect(source, contains(r"Key('more-premium-icon-${kind.name}')"));
    // The current optional Premium row is a flat, direction-aware link, not
    // a decorative crown/paywall. It must stay keyboard/gesture actionable.
    expect(source, contains("Key('more-premium-entry')"));
    expect(source, contains('ReferenceSettingsCopy.of(context)'));
    expect(
      source,
      matches(
        RegExp(
          r'isRetry\s*\? Icons\.refresh_rounded\s*:\s*Icons\.chevron_right_rounded',
        ),
      ),
    );
    expect(source, contains("onTap: () => context.push('/plans')"));
    expect(source, isNot(contains('PremiumCrownEmblem')));
  });
}
