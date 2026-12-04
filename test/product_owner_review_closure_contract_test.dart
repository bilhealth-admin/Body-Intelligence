import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('product owner review closure keeps barcode journey integrated', () {
    final dailyLog = [
      'lib/features/daily_log/daily_log_page.dart',
      'lib/features/daily_log/daily_log_page_actions.dart',
      'lib/features/daily_log/daily_log_meal_entry.dart',
      'lib/features/daily_log/daily_log_meal_search.dart',
      'lib/features/daily_log/daily_log_capture_actions.dart',
      'lib/features/daily_log/daily_log_capture_providers.dart',
      'lib/features/daily_log/daily_log_copy.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final foodPage = [
      'lib/features/nutrition/food_page.dart',
      'lib/features/nutrition/presentation/manual_barcode_lookup_dialog.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final scanner = File(
      'lib/features/nutrition/presentation/food_barcode_scanner_page.dart',
    ).readAsStringSync();

    expect(dailyLog, contains('FoodBarcodeScannerPage'));
    expect(dailyLog, contains('lookupBarcodeJourney'));
    expect(dailyLog, contains('FoodPresentationLocalizer'));
    expect(foodPage, contains('Manual barcode lookup'));
    expect(foodPage, contains('_cameraBarcodeLookup'));
    expect(scanner, contains('MobileScanner('));
    expect(scanner, contains('toggleTorch'));
    expect(scanner, contains('Nothing is uploaded'));
  });

  test('platform camera declarations are present', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final pubspec = File('pubspec.yaml').readAsStringSync();

    expect(manifest, contains('android.permission.CAMERA'));
    expect(plist, contains('NSCameraUsageDescription'));
    expect(pubspec, contains('mobile_scanner:'));
  });

  test('dashboard and shell include overflow hardening', () {
    final summary = [
      'lib/features/dashboard/widgets/dashboard_daily_summary.dart',
      'lib/features/dashboard/widgets/dashboard_metric_grid.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final shell = File(
      'lib/app/router/responsive_app_shell.dart',
    ).readAsStringSync();
    final dock = File(
      'lib/shared/widgets/bil_reference_bottom_bar.dart',
    ).readAsStringSync();
    final topNavigation = File(
      'lib/app/router/responsive_app_shell_top_navigation.dart',
    ).readAsStringSync();

    expect(summary, contains('baseHeight +'));
    expect(summary, contains('maxLines: 2'));
    expect(summary, contains('TextOverflow.fade'));
    expect(summary, contains('softWrap: true'));
    expect(summary, contains('FittedBox('));
    expect(summary, contains('BoxFit.scaleDown'));
    expect(summary, contains('FittedBox('));
    expect(summary, contains('BoxFit.scaleDown'));
    expect(
      shell,
      isNot(contains('EdgeInsets.only(bottom: 82)')),
      reason: 'The old black content spacer must not return.',
    );
    expect(shell, contains("Key('shell-quick-add')"));
    expect(shell, contains('bottomNavigationBar: immersiveCoach'));
    expect(shell, contains('await showBilQuickAdd('));
    expect(shell, contains('originPath: paths[index]'));
    expect(
      shell,
      contains('floatingActionButton: isDashboard ? quickButton : null'),
    );
    expect(shell, contains('extendBody: false'));
    expect(
      topNavigation,
      contains("Key('shell-identity-header')"),
      reason: 'The identity rail must stay separate from navigation labels.',
    );
    expect(topNavigation, contains('height: 120'));
    expect(topNavigation, contains('height: 48'));
    expect(topNavigation, contains('alignment: Alignment.centerLeft'));
    expect(topNavigation, contains('alignment: Alignment.center'));
    // The owner's current Coach reference supersedes the old 68dp/18dp dock.
    // Native widget tests verify these ratios at three widths and 100%/200%.
    expect(shell, contains('child: BilReferenceBottomBar('));
    expect(dock, contains('final rise = 6 * opticalScale'));
    expect(
      dock,
      contains('final surfaceHeight = 79 * opticalScale + labelGrowth'),
    );
    expect(dock, contains('final contentHeight = rise + surfaceHeight'));
    expect(dock, contains('height: contentHeight + safeBottom'));
    expect(dock, contains('MediaQuery.paddingOf(context).bottom'));
    expect(shell, contains('moreAttentionCount:'));
    expect(dock, contains('Color(0xFF121B28)'));
    expect(dock, contains('Color(0xFFFFFFFF)'));
  });

  test('Arabic localization includes review findings', () {
    final localization =
        [
              'app_localizations.dart',
              'app_localizations_base_catalog.dart',
              'app_localizations_arabic_runtime.dart',
            ]
            .map(
              (name) => File('lib/app/localization/$name').readAsStringSync(),
            )
            .join('\n');

    expect(
      localization,
      contains("'Analytics overview': 'نظرة عامة على التحليلات'"),
    );
    expect(localization, contains("'Scan with camera': 'المسح بالكاميرا'"));
    expect(localization, contains('kg since the previous check-in'));
  });
}
