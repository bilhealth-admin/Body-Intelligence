import 'dart:io';
import 'dart:ui' as ui;

import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/auth/account_gateway_page.dart';
import 'package:body_intelligence_log/features/auth/login_page.dart';
import 'package:body_intelligence_log/features/auth/premium_login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'visual_closure/visual_evidence_font.dart';

const _captureKey = Key('android-auth-170-capture');
const _height = 780.0;
const _statusInset = 28.0;
const _navigationInset = 35.0;
const _keyboardInset = 315.0;

void main() {
  setUpAll(loadVisualEvidenceFont);

  for (final language in ['en', 'ar']) {
    testWidgets(
      'Android 170% keeps each sign-in action reachable ($language)',
      (tester) async {
        final view = tester.view;
        view.devicePixelRatio = 1;
        view.physicalSize = const Size(360, _height);
        view.viewPadding = const FakeViewPadding(
          top: _statusInset,
          bottom: _navigationInset,
        );
        view.padding = view.viewPadding;
        addTearDown(view.reset);

        final router = GoRouter(
          initialLocation: '/account-gateway',
          routes: [
            GoRoute(
              path: '/account-gateway',
              builder: (_, _) => const AccountGatewayPage(),
            ),
            GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
            GoRoute(
              path: '/reviewer-login',
              builder: (_, _) => const StoreReviewerLoginPage(),
            ),
          ],
        );
        addTearDown(router.dispose);
        final arabic = language == 'ar';
        final theme = visualEvidenceTheme(
          BilFlagshipTheme.light(
            isArabic: arabic,
          ).copyWith(platform: TargetPlatform.android),
          fontFamily: arabic ? 'NotoArabicEvidence' : 'RobotoEvidence',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              validRecoverySnapshotProvider.overrideWith((_) async => false),
            ],
            child: MaterialApp.router(
              theme: theme,
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              routerConfig: router,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.7),
                  disableAnimations: true,
                ),
                child: RepaintBoundary(key: _captureKey, child: child!),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> showAction(
          Key key, {
          double bottomInset = _navigationInset,
        }) async {
          final action = find.byKey(key);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          final bounds = tester.getRect(action);
          final text = find.descendant(of: action, matching: find.byType(Text));
          expect(action.hitTestable(), findsOneWidget, reason: key.toString());
          expect(bounds.top, greaterThanOrEqualTo(_statusInset));
          expect(bounds.bottom, lessThanOrEqualTo(_height - bottomInset + .01));
          expect(text, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(text);
          final textBounds = tester.getRect(text);
          expect(paragraph.didExceedMaxLines, isFalse);
          if (key == const Key('login-submit') ||
              key == const Key('login-privacy-policy')) {
            expect(
              paragraph.text.style?.fontFamily,
              theme.textTheme.labelLarge?.fontFamily,
            );
          }
          expect(textBounds.top, greaterThanOrEqualTo(bounds.top));
          expect(textBounds.bottom, lessThanOrEqualTo(bounds.bottom + .01));
          expect(
            MediaQuery.textScalerOf(tester.element(text)).scale(10),
            closeTo(17, .01),
          );
        }

        const signIn = Key('gateway-account-action');
        await showAction(signIn);
        await _capture(tester, 'gateway-$language-170');
        await tester.tap(find.byKey(signIn));
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/login');
        final email = find.byKey(const Key('login-email'));
        await tester.showKeyboard(email);
        view.viewInsets = const FakeViewPadding(bottom: _keyboardInset);
        view.padding = const FakeViewPadding(top: _statusInset);
        await tester.pumpAndSettle();
        await showAction(
          const Key('login-submit'),
          bottomInset: _keyboardInset,
        );
        await _capture(tester, 'login-$language-170-keyboard');

        const reviewer = Key('store-reviewer-access');
        for (final key in const [
          Key('oauth-google'),
          const Key('oauth-apple'),
          if (AppEnvironment.facebookLoginEnabled) const Key('oauth-facebook'),
          reviewer,
          const Key('login-privacy-policy'),
        ]) {
          await showAction(key, bottomInset: _keyboardInset);
          expect(tester.testTextInput.isVisible, isTrue);
        }
        await showAction(reviewer, bottomInset: _keyboardInset);
        await _capture(tester, 'login-$language-170-reviewer');
        await tester.tap(find.byKey(reviewer));
        view.viewInsets = const FakeViewPadding();
        view.padding = view.viewPadding;
        await tester.pumpAndSettle();
        expect(find.byType(StoreReviewerLoginPage), findsOneWidget);
        expect(find.byKey(const Key('login-email')), findsOneWidget);
        expect(find.byKey(const Key('login-password')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  final directory = Platform.environment['BIL_ANDROID_AUTH_170_CAPTURES'];
  if (directory == null) return;
  await settleVisualAssetImages(tester);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
