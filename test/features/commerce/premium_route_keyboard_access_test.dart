import 'dart:io';
import 'dart:ui' as ui;

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/paid_plan_catalog.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_route_glass_gate.dart';
import 'package:body_intelligence_log/features/commerce/presentation/store_hero_backdrop.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/visual_evidence_font.dart';

const _capture = Key('free-premium-preview-capture');

void main() {
  setUpAll(loadVisualEvidenceFont);
  for (final (mode, language, brightness, scale, feature) in const [
    (
      'free',
      'en',
      Brightness.light,
      1.0,
      PremiumGateFeature.nutritionAnalytics,
    ),
    ('free', 'ar', Brightness.dark, 1.7, PremiumGateFeature.nutritionAnalytics),
    ('free', 'en', Brightness.light, 1.0, PremiumGateFeature.weeklyReport),
    (
      'unavailable',
      'en',
      Brightness.light,
      1.0,
      PremiumGateFeature.nutritionAnalytics,
    ),
    (
      'paid',
      'en',
      Brightness.light,
      1.0,
      PremiumGateFeature.nutritionAnalytics,
    ),
  ]) {
    testWidgets(
      'Premium keyboard boundary for $mode ($language, ${feature.name})',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final animate =
            mode == 'free' && feature == PremiumGateFeature.weeklyReport;
        final now = DateTime.utc(2026, 10, 4);
        final node = FocusNode();
        addTearDown(node.dispose);
        var presses = 0;
        final paid = SubscriptionState(
          plan: CommercePlan.premium,
          entitlements: PaidPlanCatalog.composedEntitlementsFor(
            CommercePlan.premium,
          ),
          authority: EntitlementAuthority.verifiedServer,
          startedAt: now.subtract(const Duration(days: 1)),
          currentPeriodEndsAt: now.add(const Duration(days: 30)),
          isPurchasable: true,
          canRestorePurchases: true,
        );
        final AsyncValue<SubscriptionState> state = mode == 'unavailable'
            ? AsyncError(
                StateError('synthetic lookup failure'),
                StackTrace.empty,
              )
            : AsyncData(
                mode == 'paid'
                    ? paid
                    : SubscriptionState(
                        plan: CommercePlan.free,
                        entitlements: FreePlan.entitlements,
                        authority: EntitlementAuthority.verifiedServer,
                        isPurchasable: false,
                        canRestorePurchases: false,
                      ),
              );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              verifiedEntitlementOwnerIdProvider.overrideWithValue(
                'keyboard-preview-synthetic-member',
              ),
              verifiedSubscriptionStateProvider.overrideWithValue(state),
              verifiedEntitlementClockProvider.overrideWithValue(() => now),
              storefrontTargetPlanProvider.overrideWith(
                (_) async => CommercePlan.premium,
              ),
            ],
            child: MaterialApp(
              theme:
                  visualEvidenceTheme(
                    brightness == Brightness.dark
                        ? BilFlagshipTheme.dark(isArabic: true)
                        : BilFlagshipTheme.light(),
                    fontFamily: language == 'ar'
                        ? 'NotoArabicEvidence'
                        : 'RobotoEvidence',
                  ).copyWith(
                    colorScheme: ColorScheme.fromSeed(
                      seedColor: Colors.deepPurple,
                      brightness: brightness,
                    ),
                  ),
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: !animate,
                ),
                child: RepaintBoundary(key: _capture, child: child!),
              ),
              home: Scaffold(
                body: PremiumRouteGlassGate(
                  feature: feature,
                  child: Center(
                    child: FilledButton(
                      key: const Key('protected-premium-action'),
                      focusNode: node,
                      onPressed: () => presses++,
                      child: const Text('Protected Premium action'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final freeCard = find.byKey(const Key('premium-feature-blue-glass'));
        if (animate) await tester.pump();
        final start = animate ? tester.getTopLeft(freeCard).dy : null;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(freeCard, mode == 'free' ? findsOneWidget : findsNothing);
        final video = find.byKey(const Key('premium-feature-plans-film'));
        expect(video, mode == 'free' ? findsOneWidget : findsNothing);
        if (mode == 'free') {
          if (start != null) {
            expect(tester.getTopLeft(freeCard).dy, lessThan(start - 100));
          }
          if (language == 'ar') expect(find.text('التغذية'), findsOneWidget);
          expect(
            tester.widget<StoreHeroBackdrop>(video),
            isA<StoreHeroBackdrop>(),
          );
          expect(find.descendant(of: freeCard, matching: video), findsNothing);
          expect(
            tester.getRect(video).contains(tester.getCenter(freeCard)),
            isTrue,
          );
          expect(
            find.image(const AssetImage(StoreHeroBackdrop.posterAsset)),
            findsOneWidget,
          );
          expect(
            tester.getCenter(freeCard).dy,
            closeTo(tester.getCenter(video).dy, 1),
          );
          expect(tester.getCenter(freeCard).dx, closeTo(195, 1));
          final title = find.byKey(const Key('premium-route-public-title'));
          expect(tester.getCenter(title).dx, closeTo(195, 1));
          expect(tester.widget<Text>(title).textAlign, TextAlign.center);
          final card = tester.widget<DecoratedBox>(freeCard);
          final gradient = (card.decoration as BoxDecoration).gradient!;
          expect(
            gradient.colors,
            brightness == Brightness.dark
                ? const [Color(0xFF1D3E5A), Color(0xFF102438)]
                : const [Colors.white, Color(0xFFEAF5FE)],
          );
          final action = find.byKey(const Key('premium-route-upgrade-cta'));
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(action.hitTestable(), findsOneWidget);
          expect(
            tester
                .widget<FilledButton>(action)
                .style!
                .backgroundColor!
                .resolve({}),
            const Color(0xFF075D9E),
          );
          await settleVisualAssetImages(tester);
          await _savePreview(tester, language, brightness, feature);
        }
        node.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(presses, mode == 'paid' ? 1 : 0);
        expect(node.context != null, mode == 'paid');
        expect(
          find.byKey(const Key('protected-premium-action')),
          mode == 'paid' ? findsOneWidget : findsNothing,
        );
        if (mode != 'paid') {
          expect(
            find.byKey(const Key('premium-route-public-title')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}

Future<void> _savePreview(
  WidgetTester tester,
  String language,
  Brightness brightness,
  PremiumGateFeature feature,
) async {
  final directory = Platform.environment['BIL_PREMIUM_FREE_CAPTURES'];
  if (directory == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_capture),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/free-${feature.name}-$language-${brightness.name}.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
