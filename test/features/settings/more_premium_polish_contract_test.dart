import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/visual_evidence_font.dart';

void main() {
  test('Arabic visual evidence supplies the native body text role', () {
    final original = ThemeData.dark();
    final native = MaterialBasedCupertinoThemeData(
      materialTheme: original,
    ).textTheme;
    final themed = visualEvidenceTheme(
      original,
      fontFamily: 'NotoArabicEvidence',
    );
    final text = MaterialBasedCupertinoThemeData(
      materialTheme: themed,
    ).textTheme.textStyle;

    expect(text, native.textStyle.copyWith(fontFamily: 'NotoArabicEvidence'));
    expect(themed.brightness, Brightness.dark);
    final latin = visualEvidenceTheme(original);
    expect(
      MaterialBasedCupertinoThemeData(materialTheme: latin).textTheme.textStyle,
      native.textStyle,
    );
  });

  test('More premium polish preserves every registered destination', () {
    final source = [
      'lib/features/settings/settings_page.dart',
      'lib/features/settings/settings_page_polish.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    for (final route in const [
      '/profile-summary',
      '/settings/language',
      '/location-settings',
      '/goals',
      '/history',
      '/weekly-report',
      '/challenges',
      '/analytics/nutrition',
      '/nutrition?from=settings',
      '/intelligence-center',
      '/settings/ai-coach',
      '/wellness/fasting',
      '/wellness/sleep',
      '/wellness/recipes',
      '/wellness/workouts/routines',
      '/connected-health',
      '/connected-health/steps',
      '/community',
      '/community/connections',
      '/community/messages',
      '/settings/preferences',
      '/notification-settings',
      '/settings/sharing-privacy',
      '/advertising-privacy',
      '/health-information-sources',
      '/help',
    ]) {
      expect(source, contains(route), reason: route);
    }
    expect(source, isNot(contains('/admin/ai-coach')));
    expect(source, contains('class _MorePremiumIcon'));
    expect(source, isNot(contains('const Color(0xFF0869E8)')));
    expect(source, contains('minTileHeight: protectedEntry ? 60 : 54'));
    expect(source, contains('leading: _MorePremiumIcon('));
    expect(
      source,
      contains('CupertinoColors.systemGroupedBackground.resolveFrom('),
    );
    expect(
      source,
      contains('CupertinoColors.secondarySystemGroupedBackground.resolveFrom('),
    );
    expect(source, contains('elevation: 0'));
    // Verify the approved flat treatment rather than the retired filled badge.
    final flatIcon = File(
      'lib/features/settings/settings_page_polish.dart',
    ).readAsStringSync().split('class _CloudSyncRow').first;
    expect(flatIcon, contains('return BilFlatIcon('));
    expect(flatIcon, contains('kind: kind,'));
    expect(flatIcon, contains('size: 34,'));
    expect(flatIcon, contains('iconSize: 20,'));
    expect(flatIcon, contains('color: foreground,'));
    for (final forbidden in const [
      'BoxDecoration(',
      'LinearGradient(',
      'ShaderMask(',
      'BoxShadow(',
      'AnimatedContainer(',
    ]) {
      expect(flatIcon, isNot(contains(forbidden)), reason: forbidden);
    }
    expect(source, contains('BorderRadius.circular(12)'));
    expect(source, isNot(contains('fontWeight: FontWeight.w900')));
    expect(
      source,
      matches(
        RegExp(
          r"copy\('More'\),\s*style: BilSettingsTypography\.pageTitle\(context\)",
        ),
      ),
    );
    expect(source, contains('BilSettingsTypography.sectionHeading(context)'));
    expect(source, contains('fontWeight: FontWeight.w600'));
    expect(source, contains('CommunityUnreadBadge'));
    expect(source, contains("'/community/messages'"));
    expect(source, contains("'/intelligence-center'"));
  });

  test('More typography consumes the exact BIL Settings roles', () {
    final page = File(
      'lib/features/settings/settings_page.dart',
    ).readAsStringSync();
    final helpers = File(
      'lib/features/settings/settings_page_polish.dart',
    ).readAsStringSync();
    final settings = File(
      'lib/features/settings/reference_settings_home_page.dart',
    ).readAsStringSync();
    final typography = File(
      'lib/features/settings/settings_typography.dart',
    ).readAsStringSync();
    final start = page.indexOf('class _MoreRow extends StatelessWidget');
    expect(start, greaterThanOrEqualTo(0));
    final rows = page.substring(start);
    final styleStart = page.indexOf('TextStyle _moreRowTitleStyle(');
    final styleEnd = page.indexOf('class _MoreSection', styleStart);
    expect(styleStart, greaterThanOrEqualTo(0));
    expect(styleEnd, greaterThan(styleStart));
    final rowStyle = page.substring(styleStart, styleEnd);
    expect(
      rowStyle,
      contains('BilSettingsTypography.row(context, danger: danger)'),
    );
    expect(
      typography,
      contains('CupertinoTheme.of(context).textTheme.textStyle'),
    );
    expect(typography, contains('.navTitleTextStyle'));
    expect(typography, isNot(contains('letterSpacing:')));
    expect(typography, isNot(contains('fontFamily:')));
    for (final role in ['pageTitle', 'sectionHeading']) {
      expect(page, contains('BilSettingsTypography.$role(context)'));
      expect(settings, contains('BilSettingsTypography.$role(context)'));
    }
    expect(settings, contains('BilSettingsTypography.row(context)'));
    expect(rows, contains('_moreRowTitleStyle(context'));
    expect(helpers, contains('_moreRowTitleStyle(context)'));
    // Navigation, membership authority, and global themes are unchanged.
    expect(page, contains("onTap: () => context.push(route)"));
    expect(page, contains("onTap: () => context.push('/plans')"));
  });

  test('More Premium entry is subtle and preserves verified-state routing', () {
    final source = File(
      'lib/features/settings/settings_page.dart',
    ).readAsStringSync();
    final start = source.indexOf('class _PremiumMembershipLink');
    final end = source.indexOf('class _MoreSection');
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final entry = source.substring(start, end);
    expect(source, contains("Key('more-premium-entry')"));
    expect(source, contains("copy('Explore Premium')"));
    expect(source, contains("onTap: () => context.push('/plans')"));
    expect(source, contains('EntitlementAuthority.verifiedServer'));
    expect(source, contains("copy('Retry subscription check')"));
    expect(entry, contains('BoxConstraints(minHeight: 52)'));
    expect(entry, contains('fontWeight: FontWeight.w600'));
    expect(entry, contains('Color(0xFF8B6429)'));
    expect(entry, contains('Color(0xFFE2C78E)'));
    // A public Plans destination must retain its chevron and callback while
    // authority refreshes. The separate behavioral matrix exercises loading,
    // verified Free/Paid; the paid destination still owns access.
    expect(entry, contains('onTap: onTap'));
    expect(entry, contains('Icons.chevron_right_rounded'));
    expect(entry, isNot(contains('Icons.chevron_left_rounded')));
    expect(entry, isNot(contains('BilFeatureWelcomeStatus')));
    expect(entry, contains('isRetry'));
    for (final forbidden in const [
      'PremiumCrownEmblem(',
      'LinearGradient(',
      'BoxDecoration(',
      'BoxShadow(',
      'ShaderMask(',
      'BackdropFilter(',
    ]) {
      expect(entry, isNot(contains(forbidden)), reason: forbidden);
    }
  });

  test('bottom dock is compact and Quick Add owns the premium gradient', () {
    final source = File(
      'lib/app/router/responsive_app_shell.dart',
    ).readAsStringSync();
    final dock = File(
      'lib/shared/widgets/bil_reference_bottom_bar.dart',
    ).readAsStringSync();
    // The owner's current Coach reference supersedes the old 68dp/18dp dock.
    // Native widget tests verify these ratios at three widths and 100%/200%.
    expect(source, contains('child: BilReferenceBottomBar('));
    expect(dock, contains('final rise = 6 * opticalScale'));
    expect(
      dock,
      contains('final surfaceHeight = 79 * opticalScale + labelGrowth'),
    );
    expect(dock, contains('final contentHeight = rise + surfaceHeight'));
    expect(dock, contains('height: contentHeight + safeBottom'));
    expect(dock, contains('MediaQuery.paddingOf(context).bottom'));
    expect(source, contains('moreAttentionCount:'));
    expect(source, contains('Color(0xFF08A6F7)'));
    expect(source, contains('Color(0xFF176CF5)'));
    expect(source, contains('Color(0xFF7048F6)'));
    expect(source, contains('Icons.auto_awesome_rounded'));
    expect(source, contains("Key('shell-dashboard-destination')"));
    expect(source, contains("Key('shell-more-destination')"));
    expect(source, contains("Key('shell-quick-add')"));
  });
}
