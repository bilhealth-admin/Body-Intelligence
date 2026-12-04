import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('progress uses real repositories and all requested selectors', () {
    final source = <String>[
      'lib/features/history/progress_page.dart',
      'lib/features/history/progress_page_domain.dart',
      'lib/features/history/progress_page_series.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    for (final metric in [
      'steps',
      'weight',
      'neck',
      'waist',
      'hips',
      'chest',
      'arm',
      'thigh',
    ]) {
      expect(source, contains('ProgressMetric.$metric'), reason: metric);
    }
    for (final range in [
      'week',
      'month',
      'twoMonths',
      'threeMonths',
      'sixMonths',
      'year',
      'all',
    ]) {
      expect(source, contains('ProgressRange.$range'), reason: range);
    }
    expect(source, contains('dailyLogRepositoryProvider'));
    expect(source, contains('weightHistoryProvider'));
    expect(source, contains('bodyMeasurementHistoryProvider'));
    for (final field in const [
      'row.neckCm',
      'row.waistCm',
      'row.hipsCm',
      'row.chestCm',
      'row.armCm',
      'row.thighCm',
    ]) {
      expect(source, contains(field));
    }
  });

  test('current progress route preserves real weight management', () {
    final router = [
      File('lib/app/router/app_router.dart').readAsStringSync(),
      File('lib/app/router/app_community_routes.dart').readAsStringSync(),
    ].join('\n');
    expect(router, contains("path: '/history'"));
    expect(router, contains('const ProgressPage()'));
    final weightRouteStart = router.indexOf("path: '/weight-history'");
    expect(weightRouteStart, greaterThanOrEqualTo(0));
    final nextRouteStart = router.indexOf(
      "path: '/analytics'",
      weightRouteStart,
    );
    expect(nextRouteStart, greaterThan(weightRouteStart));
    final weightRoute = router.substring(weightRouteStart, nextRouteStart);
    expect(weightRoute, contains("state.uri.queryParameters['date']"));
    expect(
      weightRoute,
      contains(
        RegExp(
          r'HistoryPage\(\s*initialEntryDate:\s*date != null && '
          r'dayKeyFor\(date\) == dayKey\s*\?\s*date\s*:\s*null,',
        ),
      ),
    );
  });
}
