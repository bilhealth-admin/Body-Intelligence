import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_offer_metadata.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_plans_page.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

const _captureKey = ValueKey('app-store-review-capture');

final _reviewNow = DateTime.utc(2026, 8, 14, 9, 41, 12);

// The original purchase screenshots represent a server-verified Free member.
// Unknown access remains fail-closed in the dedicated member-access tests.
final _reviewVerifiedFree = SubscriptionState(
  plan: CommercePlan.free,
  entitlements: FreePlan.entitlements,
  authority: EntitlementAuthority.verifiedServer,
  isPurchasable: true,
  canRestorePurchases: true,
);

const _premiumMonthly = BilStoreOfferMetadata(
  productId: 'bil_premium',
  kind: BilStoreProductKind.premiumSubscription,
  localizedTitle: 'BIL Premium Monthly',
  localizedPrice: 'EGP 129.99',
  currencyCode: 'EGP',
  priceMicros: 129990000,
  storeCountryCode: 'EGY',
  billingPeriodIso8601: 'P1M',
);

const _premiumAnnual = BilStoreOfferMetadata(
  productId: 'bil_premium_annual',
  kind: BilStoreProductKind.premiumSubscription,
  localizedTitle: 'BIL Premium Annual',
  localizedPrice: 'EGP 999.99',
  currencyCode: 'EGP',
  priceMicros: 999990000,
  storeCountryCode: 'EGY',
  billingPeriodIso8601: 'P1Y',
);

const _aiCoachMonthly = BilStoreOfferMetadata(
  productId: 'bil_premium_ai_coach',
  kind: BilStoreProductKind.premiumAiCoachSubscription,
  localizedTitle: 'BIL Premium + AI Coach Monthly',
  localizedPrice: r'$5.99',
  currencyCode: 'USD',
  priceMicros: 5990000,
  storeCountryCode: 'USA',
  billingPeriodIso8601: 'P1M',
);

const _aiCoachAnnual = BilStoreOfferMetadata(
  productId: 'bil_premium_ai_coach_annual',
  kind: BilStoreProductKind.premiumAiCoachSubscription,
  localizedTitle: 'BIL Premium + AI Coach Annual',
  localizedPrice: r'$49.99',
  currencyCode: 'USD',
  priceMicros: 49990000,
  storeCountryCode: 'USA',
  billingPeriodIso8601: 'P1Y',
);

const _aiBoost = BilStoreOfferMetadata(
  productId: 'bil_ai_boost',
  kind: BilStoreProductKind.aiBoostConsumable,
  localizedTitle: 'BIL AI Boost — 2,500 Tokens',
  localizedPrice: r'$1.99',
  currencyCode: 'USD',
  priceMicros: 1990000,
  storeCountryCode: 'USA',
);

final class _ReviewCatalog implements BilStoreCatalogGateway {
  const _ReviewCatalog(this.offers);

  final List<BilStoreOfferMetadata> offers;

  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(Set<String> productIds) async {
    return offers
        .where((offer) => productIds.contains(offer.productId))
        .toList(growable: false);
  }

  @override
  Future<void> openManageSubscriptions() async {}

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {}

  @override
  Future<void> restorePurchases() async {}
}

final class _ReviewScenario {
  const _ReviewScenario({
    required this.productId,
    required this.localizedPrice,
    required this.offers,
    required this.expectedCurrencyCode,
    required this.expectedStoreCountryCode,
    this.annualProductId,
    this.expectedAnnualSavingsLabel,
    this.focusBoost = false,
  });

  final String productId;
  final String localizedPrice;
  final List<BilStoreOfferMetadata> offers;
  final String expectedCurrencyCode;
  final String expectedStoreCountryCode;
  final String? annualProductId;
  final String? expectedAnnualSavingsLabel;
  final bool focusBoost;
}

Future<void> _loadAppStoreReviewFonts() async {
  await loadVisualEvidenceFont();
  final displayFont = File(
    '${Directory.current.path}${Platform.pathSeparator}assets'
    '${Platform.pathSeparator}fonts${Platform.pathSeparator}'
    'Montserrat-Bold.ttf',
  );
  if (!displayFont.existsSync()) {
    throw StateError('BILDisplay font was not found at ${displayFont.path}.');
  }
  await (FontLoader('BILDisplay')..addFont(
        displayFont.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
      ))
      .load();
}

void main() {
  setUpAll(_loadAppStoreReviewFonts);

  // Keep the existing synthetic Egyptian subscriptions. A native Boost
  // price for Egypt is not part of this fixture, so Boost has no offer there.
  const scenarios = <_ReviewScenario>[
    _ReviewScenario(
      productId: 'bil_premium',
      localizedPrice: 'EGP 129.99',
      expectedCurrencyCode: 'EGP',
      expectedStoreCountryCode: 'EGY',
      annualProductId: 'bil_premium_annual',
      offers: [_premiumMonthly, _premiumAnnual],
    ),
    _ReviewScenario(
      productId: 'bil_premium_annual',
      localizedPrice: 'EGP 999.99',
      expectedCurrencyCode: 'EGP',
      expectedStoreCountryCode: 'EGY',
      annualProductId: 'bil_premium_annual',
      expectedAnnualSavingsLabel: 'Save 36%',
      offers: [_premiumMonthly, _premiumAnnual],
    ),
    _ReviewScenario(
      productId: 'bil_premium_ai_coach',
      localizedPrice: r'$5.99',
      expectedCurrencyCode: 'USD',
      expectedStoreCountryCode: 'USA',
      annualProductId: 'bil_premium_ai_coach_annual',
      offers: [_aiCoachMonthly, _aiCoachAnnual, _aiBoost],
    ),
    _ReviewScenario(
      productId: 'bil_premium_ai_coach_annual',
      localizedPrice: r'$49.99',
      expectedCurrencyCode: 'USD',
      expectedStoreCountryCode: 'USA',
      annualProductId: 'bil_premium_ai_coach_annual',
      expectedAnnualSavingsLabel: 'Save 30%',
      offers: [_aiCoachMonthly, _aiCoachAnnual, _aiBoost],
    ),
    _ReviewScenario(
      productId: 'bil_ai_boost',
      localizedPrice: r'$1.99',
      expectedCurrencyCode: 'USD',
      expectedStoreCountryCode: 'USA',
      focusBoost: true,
      offers: [_aiCoachMonthly, _aiCoachAnnual, _aiBoost],
    ),
  ];

  for (final scenario in scenarios) {
    testWidgets('App Store review screenshot selects ${scenario.productId}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final theme = visualEvidenceTheme(
        BilFlagshipTheme.light(isArabic: false),
        fontFamily: 'RobotoEvidence',
      );
      final catalog = _ReviewCatalog(scenario.offers);
      expect(
        scenario.offers.map((offer) => offer.storeCountryCode).toSet(),
        {scenario.expectedStoreCountryCode},
        reason: 'One synthetic catalog must represent one native storefront.',
      );
      expect(
        scenario.offers.map((offer) => offer.currencyCode).toSet(),
        {scenario.expectedCurrencyCode},
        reason: 'Every offer in the simulated storefront uses its currency.',
      );
      final selectedMetadata = scenario.offers.singleWhere(
        (offer) => offer.productId == scenario.productId,
      );
      expect(selectedMetadata.currencyCode, scenario.expectedCurrencyCode);
      expect(
        selectedMetadata.storeCountryCode,
        scenario.expectedStoreCountryCode,
      );
      if (scenario.productId == 'bil_premium' ||
          scenario.productId == 'bil_premium_annual') {
        expect(
          selectedMetadata.currencyCode,
          isNot('USD'),
          reason: 'Premium is unavailable in USA and must use a live market.',
        );
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verifiedEntitlementOwnerIdProvider.overrideWithValue(
              'review-free-owner',
            ),
            verifiedEntitlementClockProvider.overrideWithValue(
              () => _reviewNow,
            ),
            verifiedSubscriptionStateProvider.overrideWithValue(
              AsyncData(_reviewVerifiedFree),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: theme,
            builder: (context, child) =>
                visualEvidenceTextSurface(child, fontFamily: 'RobotoEvidence'),
            home: RepaintBoundary(
              key: _captureKey,
              child: BilStorePlansPage(
                catalog: catalog,
                connectToDeviceStore: false,
                productIds: scenario.offers
                    .map((offer) => offer.productId)
                    .toSet(),
                initialFocus: scenario.focusBoost ? 'boost' : null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await settleVisualAssetImages(tester);
      await tester.pumpAndSettle();

      expect(find.text('Plans'), findsOneWidget);
      final selectedCard = find.byKey(
        ValueKey('store-offer-${scenario.productId}'),
      );
      expect(selectedCard, findsOneWidget);
      await tester.ensureVisible(selectedCard);
      await tester.tap(selectedCard);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: selectedCard,
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
        reason: '${scenario.productId} must be the selected review product.',
      );

      final annualProductId = scenario.annualProductId;
      if (annualProductId != null && annualProductId != scenario.productId) {
        final annualCard = find.byKey(ValueKey('store-offer-$annualProductId'));
        expect(
          find.descendant(
            of: annualCard,
            matching: find.byIcon(Icons.check_rounded),
          ),
          findsNothing,
          reason: 'A monthly review image must never select Annual.',
        );
      }

      final annualBadge = find.byKey(
        ValueKey('annual-savings-${scenario.productId}'),
      );
      if (scenario.expectedAnnualSavingsLabel != null) {
        expect(annualBadge, findsOneWidget);
        expect(
          find.descendant(
            of: annualBadge,
            matching: find.text(scenario.expectedAnnualSavingsLabel!),
          ),
          findsOneWidget,
        );
      } else {
        expect(annualBadge, findsNothing);
      }

      if (scenario.productId == 'bil_ai_boost') {
        // A plain App Store consumable has no verified original-price offer.
        // Never fabricate a 50% badge without store-supplied offer metadata.
        expect(
          find.byKey(const ValueKey('ai-boost-discount-badge-bil_ai_boost')),
          findsNothing,
        );
      }

      final purchaseCta = find.byKey(const ValueKey('store-purchase-cta'));
      expect(purchaseCta, findsOneWidget);
      expect(
        find.descendant(
          of: purchaseCta,
          matching: find.textContaining(scenario.localizedPrice),
        ),
        findsOneWidget,
        reason: 'The CTA must match the selected StoreKit product price.',
      );
      expect(
        find.byKey(const ValueKey('store-cta-trial-renewal')),
        findsNothing,
        reason: 'The review fixture supplies prices without trial eligibility.',
      );

      final purchaseBar = find.byKey(
        const ValueKey('store-sticky-purchase-bar'),
      );
      final tier = find.byKey(
        ValueKey('store-tier-${selectedMetadata.kind.name}'),
      );
      final tierTitle = find.descendant(
        of: tier,
        matching: find.text(switch (selectedMetadata.kind) {
          BilStoreProductKind.premiumSubscription => 'Premium',
          BilStoreProductKind.premiumAiCoachSubscription => 'Premium AI Coach',
          BilStoreProductKind.aiBoostConsumable => 'BIL AI Boost',
        }),
      );
      expect(tierTitle, findsOneWidget);
      if (scenario.focusBoost) {
        expect(
          find.descendant(
            of: selectedCard,
            matching: find.text('BIL AI Boost — 2,500 Tokens'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tier, matching: find.text('One-time purchase')),
          findsOneWidget,
        );
      } else {
        final billing = find.descendant(
          of: selectedCard,
          matching: find.text(
            selectedMetadata.billingPeriodIso8601 == 'P1Y'
                ? 'Billed annually'
                : 'Billed monthly',
          ),
        );
        expect(billing, findsOneWidget);

        // Opening the real benefits list keeps the next tier out of a
        // subscription's main frame without hiding any app content.
        final benefitsToggle = find.byKey(
          ValueKey('store-benefits-toggle-${selectedMetadata.kind.name}'),
        );
        await tester.ensureVisible(benefitsToggle);
        await tester.pumpAndSettle();
        await tester.tap(benefitsToggle);
        await tester.pumpAndSettle();
      }

      final restore = find.ancestor(
        of: find.text('Restore purchases'),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
      );
      final position = Scrollable.of(tester.element(restore)).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(restore.hitTestable(), findsOneWidget);
      expect(tester.widget<OutlinedButton>(restore).onPressed, isNotNull);
      expect(
        tester.getBottomLeft(restore).dy,
        lessThanOrEqualTo(tester.getTopLeft(purchaseBar).dy),
        reason: 'The entire Restore action must clear the sticky purchase bar.',
      );
      expect(
        find.descendant(
          of: purchaseCta,
          matching: find.textContaining(scenario.localizedPrice),
        ),
        findsOneWidget,
      );
      for (final key in ['store-terms-link', 'store-privacy-link']) {
        final legal = find.byKey(Key(key));
        expect(legal.hitTestable(), findsOneWidget);
        expect(tester.widget<TextButton>(legal).onPressed, isNotNull);
        expect(
          tester.getBottomLeft(legal).dy,
          lessThanOrEqualTo(tester.getTopLeft(purchaseBar).dy),
        );
      }
      if (scenario.focusBoost) {
        // Optional local evidence of the real lower controls, independent of
        // the SKU image that is compared below.
        await captureClosureFrames(
          tester,
          find.byKey(_captureKey),
          'apple-review-ai-boost-restore-and-terms',
          step: 'lower purchase controls',
          frames: 1,
        );
      }

      // Frame the actual selected tier, offer and fixed purchase action.
      await tester.ensureVisible(tier);
      await tester.pumpAndSettle();
      final barTop = tester.getTopLeft(purchaseBar).dy;
      expect(
        tester.getTopLeft(tierTitle).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy),
        reason: 'The captured tier title must clear the app bar.',
      );
      expect(
        tester.getBottomLeft(selectedCard).dy,
        lessThanOrEqualTo(barTop),
        reason: 'The complete selected offer must clear the fixed CTA.',
      );
      expect(purchaseCta.hitTestable(), findsOneWidget);
      if (scenario.focusBoost) {
        expect(
          tester.getTopLeft(restore).dy,
          greaterThanOrEqualTo(barTop),
          reason: 'The SKU image must not show a clipped Restore row.',
        );
        expect(
          tester
              .getBottomLeft(
                find.descendant(
                  of: tier,
                  matching: find.text('One-time purchase'),
                ),
              )
              .dy,
          lessThanOrEqualTo(barTop),
        );
      } else {
        final boost = find.byKey(
          const ValueKey('store-tier-aiBoostConsumable'),
        );
        expect(
          tester.getTopLeft(boost).dy,
          greaterThanOrEqualTo(barTop),
          reason: 'The next tier must not be partially covered in this image.',
        );
      }
      expect(tester.takeException(), isNull);

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_captureKey),
      );
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        await expectLater(
          image,
          matchesGoldenFile(
            'goldens/app_store_review/v1.0/${scenario.productId}.png',
          ),
        );
      } finally {
        image.dispose();
      }
    });
  }
}
