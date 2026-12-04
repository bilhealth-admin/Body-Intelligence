import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_benefit_delivery.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_catalog_configuration.dart';
import 'package:body_intelligence_log/features/commerce/presentation/store_benefit_confirmation.dart';
import 'package:body_intelligence_log/shared/widgets/bil_pearl_material.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

void main() {
  setUpAll(loadVisualEvidenceFont);

  for (final locale in const ['en', 'ar']) {
    for (final dark in [false, true]) {
      for (final kind in const ['trial', 'active', 'boost']) {
        testWidgets(
          '$locale ${dark ? 'dark' : 'light'} $kind fits at 200% and confirms once',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(320, 568);
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final arabic = locale == 'ar';
            final boost = kind == 'boost';
            final sandbox = kind != 'active';
            final reducedMotion = dark;
            var painted = 0;
            var continued = 0;
            const captureKey = Key('confirmation-capture');
            final surface = StoreBenefitConfirmation(
              delivery: StoreBenefitDelivery(
                ownerId: 'test',
                store: 'app_store',
                environment: sandbox ? 'sandbox' : 'production',
                eventKey: 'test-event',
                productId: boost
                    ? StoreCatalogConfiguration.aiBoost
                    : StoreCatalogConfiguration.premiumAiCoachMonthly,
                verifiedAt: DateTime.utc(2026),
                active: true,
                isBoost: boost,
                finishPending: false,
                quantity: boost ? 730 : null,
                creditedNow: boost,
              ),
              subscriptionLifecycle: boost ? null : kind,
              onPainted: () => painted++,
              onContinue: () => continued++,
            );
            await tester.pumpWidget(
              MaterialApp(
                theme: visualEvidenceTheme(
                  dark
                      ? BilFlagshipTheme.dark(isArabic: arabic)
                      : BilFlagshipTheme.light(isArabic: arabic),
                  fontFamily: arabic ? 'NotoArabicEvidence' : 'RobotoEvidence',
                ),
                locale: Locale(locale),
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                supportedLocales: const [Locale('en'), Locale('ar')],
                home: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: const TextScaler.linear(2),
                      disableAnimations: reducedMotion,
                    ),
                    child: RepaintBoundary(
                      key: captureKey,
                      child: Scaffold(
                        body: boost
                            ? BilPearlMaterialDialog(
                                insetPadding: const EdgeInsets.all(16),
                                backgroundColor: Colors.transparent,
                                elevation: 0,
                                child: surface,
                              )
                            : surface,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final confirmation = find.byType(StoreBenefitConfirmation);
            final button = find.byKey(const Key('store-confirmation-continue'));
            expect(painted, 1);
            expect(continued, 0);
            expect(tester.takeException(), isNull);
            expect(button.hitTestable(), findsOneWidget);
            expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
            final fullScreen = find.byKey(
              const Key('store-subscription-welcome-screen'),
            );
            final close = find.byKey(const Key('store-confirmation-close'));
            if (boost) {
              expect(find.byIcon(Icons.toll_rounded), findsOneWidget);
              expect(fullScreen, findsNothing);
              expect(close, findsNothing);
            } else {
              expect(tester.getSize(fullScreen), const Size(320, 568));
              expect(close.hitTestable(), findsOneWidget);
              final title = find.text('Premium AI Coach');
              expect(
                find.text(arabic ? 'أهلًا بك في' : 'Welcome to'),
                findsOneWidget,
              );
              final heading = tester.renderObject<RenderParagraph>(
                find.descendant(of: title, matching: find.byType(RichText)),
              );
              final copy = heading.text.toPlainText();
              final start = copy.indexOf('Premium');
              expect(start, greaterThanOrEqualTo(0));
              expect(
                heading.getBoxesForSelection(
                  TextSelection(baseOffset: start, extentOffset: start + 7),
                ),
                hasLength(1),
                reason: 'The plan name should wrap by word, even at 200%.',
              );
            }
            final verifiedMessage = find.text(switch ((kind, arabic)) {
              ('boost', true) => 'تمت إضافة \u2066730 BIL AI Tokens\u2069',
              ('boost', false) => '730 BIL AI Tokens added',
              ('trial', true) => 'بدأت فترتك التجريبية.',
              ('trial', false) => 'Your trial has started.',
              ('active', true) => 'خطتك مفعّلة.',
              _ => 'Your plan is active.',
            });
            expect(verifiedMessage, findsOneWidget);
            if (!boost) expect(verifiedMessage.hitTestable(), findsOneWidget);
            expect(
              find.byKey(const Key('store-confirmation-sandbox')),
              sandbox ? findsOneWidget : findsNothing,
            );
            final animation = tester.widget<TweenAnimationBuilder<double>>(
              find.descendant(
                of: confirmation,
                matching: find.byType(TweenAnimationBuilder<double>),
              ),
            );
            expect(
              animation.duration,
              reducedMotion
                  ? Duration.zero
                  : Duration(milliseconds: boost ? 220 : 720),
            );
            await captureClosureSurface(
              tester,
              find.byKey(captureKey),
              'benefit-$kind-$locale-${dark ? 'dark' : 'light'}-200',
            );
            await tester.tap(!boost && arabic && dark ? close : button);
            await tester.pump();
            expect(continued, 1);
            expect(painted, 1);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
