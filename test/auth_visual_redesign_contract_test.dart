import 'dart:io';

import 'package:body_intelligence_log/features/auth/auth_page_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('gateway follows premium iPhone-like welcome hierarchy', () {
    final gateway = File(
      'lib/features/auth/premium_account_gateway_page.dart',
    ).readAsStringSync();

    expect(gateway, contains('final pageBackground = scheme.brightness'));
    expect(gateway, contains('backgroundColor: pageBackground'));
    expect(gateway, contains('AuthEntryCopyKey.welcomeTo'));
    expect(gateway, contains('BilFullWordmark'));
    expect(gateway, contains('child: AuthLanguageSelector()'));
    expect(gateway, contains('const _gatewayStoryViewportFraction = .87;'));
    expect(gateway, contains('const _gatewayStoryCardAspectRatio = 1.0;'));
    expect(gateway, contains("Key('gateway-story-viewport')"));
    expect(gateway, contains("Key('gateway-story-copy-slot')"));
    expect(gateway, contains('IndexedStack('));
    expect(gateway, contains('bil_sleep_insights_v2.png'));
    expect(gateway, contains('bil_meal_discovery_v2.png'));
    expect(gateway, isNot(contains('bil_sleep_insights_v1.png')));
    expect(gateway, isNot(contains('bil_meal_discovery_v1.png')));
    expect(gateway, contains('_StoryGlassSignal'));
    expect(gateway, contains('BackdropFilter'));
    expect(gateway, contains("Key('gateway-account-action')"));
    expect(gateway, contains("Key('gateway-continue-locally')"));
    expect(gateway, contains("() => context.go('/login')"));

    // The build method uses a helper widget for the brand header. Verify the
    // actual visual hierarchy in two bounded regions instead of comparing
    // unrelated source-file offsets across separate class declarations.
    final buildHeader = gateway.indexOf(
      '_GatewayBrandHeader(compact: compact)',
    );
    final languageControl = gateway.indexOf('child: AuthLanguageSelector()');
    expect(buildHeader, greaterThanOrEqualTo(0));
    expect(languageControl, greaterThan(buildHeader));

    final brandClass = gateway.indexOf('class _GatewayBrandHeader');
    final storyClass = gateway.indexOf('class _GatewayStoryPager');
    expect(brandClass, greaterThanOrEqualTo(0));
    expect(storyClass, greaterThan(brandClass));
    final brandRegion = gateway.substring(brandClass, storyClass);
    expect(
      brandRegion.indexOf('AuthEntryCopyKey.welcomeTo'),
      lessThan(brandRegion.indexOf('BilFullWordmark')),
    );

    expect(gateway, isNot(contains('AuthEntryCopyKey.privacyFooter')));
  });

  test(
    'language control is iPhone-like, icon-free and alphabetically governed',
    () {
      final selector = File(
        'lib/features/auth/auth_language_selector.dart',
      ).readAsStringSync();
      final localeNames = File(
        'lib/app/localization/bil_locale_names.dart',
      ).readAsStringSync();

      expect(selector, contains('BilLocaleNames.englishFirstAlphabeticalTags'));
      for (final locale in [
        "'ar'",
        "'bn'",
        "'zh-Hans'",
        "'zh-Hant'",
        "'nl'",
        "'en'",
        "'fr'",
        "'de'",
        "'hi'",
        "'id'",
        "'it'",
        "'ja'",
        "'ko'",
        "'ms'",
        "'fa'",
        "'pl'",
        "'pt-BR'",
        "'pt-PT'",
        "'ru'",
        "'es'",
        "'th'",
        "'tr'",
        "'uk'",
        "'ur'",
        "'vi'",
      ]) {
        expect(localeNames, contains(locale), reason: locale);
      }
      expect(selector, contains('showBilPearlBottomSheet<void>'));
      expect(selector, contains('Color(0xFFF2F2F7)'));
      expect(selector, contains('Color(0xFF8E8E93)'));
      expect(selector, isNot(contains('Icons.language_rounded')));
      expect(selector, isNot(contains('Border.all(')));
      expect(selector, isNot(contains('PopupMenuButton')));
    },
  );

  testWidgets('sign-in is uncluttered while OTP keeps the canonical wordmark', (
    tester,
  ) async {
    final login = File(
      'lib/features/auth/premium_login_page.dart',
    ).readAsStringSync();
    final verify = File(
      'lib/features/auth/verify_email_page.dart',
    ).readAsStringSync();
    final topBar = File(
      'lib/features/auth/auth_page_top_bar.dart',
    ).readAsStringSync();

    for (final source in [login, verify]) {
      expect(source, contains('backgroundColor: pageBackground'));
      expect(source, contains('AuthPageTopBar('));
      expect(source, contains('scheme.onSurface'));
      expect(source, isNot(contains('BilWordmark(')));
      expect(source, isNot(contains('auth_language_selector.dart')));
    }
    expect(topBar, contains('Color(0xFFFAFAFC)'));
    expect(topBar, contains('scheme.surfaceContainerLow'));
    const backKey = Key('contract-auth-back');
    var backs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuthPageTopBar(
            title: 'Sign in',
            backKey: backKey,
            onBack: () => backs++,
          ),
        ),
      ),
    );
    final back = find.byKey(backKey);
    final button = tester.widget<IconButton>(back);
    expect(button.style?.shape?.resolve({}), isA<CircleBorder>());
    expect(tester.getSize(back).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(back).height, greaterThanOrEqualTo(48));
    expect(
      find.descendant(
        of: back,
        matching: find.byIcon(Icons.chevron_left_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(back);
    expect(backs, 1);
    expect(topBar, contains('bilPageHeadingStyle('));
    expect(topBar, isNot(contains('maxLines:')));
    expect(topBar, isNot(contains('TextOverflow.ellipsis')));

    expect(login, contains('AuthEntryCopyKey.emailAddress'));
    expect(login, isNot(contains('BilFullWordmark')));
    expect(login, isNot(contains("key: Key('login-wordmark')")));
    expect(login, contains('Color(0xFF0877F9)'));
    expect(login, contains('elevation: 5'));
    expect(verify, contains('BilFullWordmark'));
    expect(verify, contains('List.generate(6'));
    expect(
      RegExp(
        r'authEntryResendCountdown\(\s*context\s*,\s*_clock\s*,?\s*\)',
      ).hasMatch(verify),
      isTrue,
    );
  });

  test(
    'Google uses the multicolour brand asset and privacy remains reachable',
    () {
      final login = File(
        'lib/features/auth/premium_login_page.dart',
      ).readAsStringSync();
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final google = File('assets/branding/google_g.svg').readAsStringSync();

      expect(login, contains('assets/branding/google_g.svg'));
      expect(login, contains("context.push('/legal/privacy')"));
      expect(pubspec, contains('assets/branding/google_g.svg'));
      for (final color in ['#4285F4', '#34A853', '#FBBC05', '#EA4335']) {
        expect(google, contains(color), reason: color);
      }
    },
  );
}
