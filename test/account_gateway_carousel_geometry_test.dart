import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/auth/account_gateway_page.dart';
import 'package:body_intelligence_log/features/auth/premium_login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'gateway story viewport and image crop stay square in RTL at 160% text',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            validRecoverySnapshotProvider.overrideWith((_) async => false),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child ?? const SizedBox.shrink(),
            ),
            home: const AccountGatewayPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final viewport = find.byKey(const Key('gateway-story-viewport'));
      expect(viewport, findsOneWidget);
      expect(Directionality.of(tester.element(viewport)), TextDirection.rtl);
      final viewportSize = tester.getSize(viewport);

      Size cardSize(int index) =>
          tester.getSize(find.byKey(ValueKey('gateway-story-card-$index')));
      Size imageSize(int index) =>
          tester.getSize(find.byKey(ValueKey('gateway-story-image-$index')));

      final firstCardSize = cardSize(0);
      expect(firstCardSize.width, closeTo(firstCardSize.height, .01));
      expect(imageSize(0), firstCardSize);

      final pageView = tester.widget<PageView>(find.byType(PageView));
      final controller = pageView.controller!;
      final pageExtent =
          controller.position.viewportDimension * controller.viewportFraction;

      // Stop between pages: both cards are painted, but neither the viewport
      // nor either card is allowed to grow or drop during the drag.
      controller.jumpTo(pageExtent * .48);
      await tester.pump();
      expect(tester.getSize(viewport), viewportSize);
      expect(cardSize(0), firstCardSize);
      expect(cardSize(1), firstCardSize);
      expect(imageSize(1), firstCardSize);

      for (var index = 1; index < 3; index++) {
        controller.jumpToPage(index);
        await tester.pump();
        expect(tester.getSize(viewport), viewportSize);
        expect(cardSize(index), firstCardSize);
        expect(imageSize(index), firstCardSize);
        expect(tester.takeException(), isNull);
      }

      // Copy is deliberately sized by the longest localized story, so page
      // changes cannot move the controls below it even with enlarged text.
      expect(find.byKey(const Key('gateway-story-copy-slot')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sign-in button grows for large text within Android insets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget gateway(double scale) => ProviderScope(
      overrides: [
        validRecoverySnapshotProvider.overrideWith((_) async => false),
      ],
      child: MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(top: 28, bottom: 28),
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: const AccountGatewayPage(),
      ),
    );

    final button = find.byKey(const Key('gateway-account-action'));
    final label = find.descendant(of: button, matching: find.text('Sign in'));
    await tester.pumpWidget(gateway(1));
    await tester.pumpAndSettle();
    final normalHeight = tester.getSize(button).height;

    await tester.pumpWidget(gateway(2));
    await tester.pumpAndSettle();
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    final hitArea = tester.getRect(button);
    final labelArea = tester.getRect(label);

    expect(hitArea.height, greaterThan(normalHeight));
    expect(hitArea.top, greaterThanOrEqualTo(28));
    expect(hitArea.bottom, lessThanOrEqualTo(720 - 28));
    expect(labelArea.top, greaterThan(hitArea.top));
    expect(labelArea.bottom, lessThan(hitArea.bottom));
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Android sign-in actions stay readable when the keyboard is open',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const LoginPage(),
        ),
      );
      await tester.pumpAndSettle();
      final google = find.byKey(const Key('oauth-google'));
      final label = find.descendant(of: google, matching: find.byType(Text));
      expect(tester.widget<Text>(label).maxLines, isNull);
      expect(
        tester.getRect(label).bottom,
        lessThan(tester.getRect(google).bottom),
      );

      final email = find.byKey(const Key('login-email'));
      await tester.showKeyboard(email);
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      final verify = find.byKey(const Key('login-submit'));
      await tester.ensureVisible(verify);
      await tester.pumpAndSettle();
      expect(verify.hitTestable(), findsOneWidget);
      expect(tester.getRect(verify).bottom, lessThanOrEqualTo(450));
      expect(tester.takeException(), isNull);
    },
  );
}
