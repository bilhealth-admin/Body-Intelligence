import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_offer_metadata.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_dynamic_store_offers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BilStoreOfferMetadata offer({
  bool annual = false,
  bool? eligible = true,
  bool freeRenewal = false,
}) => BilStoreOfferMetadata(
  productId: annual ? 'bil_premium_ai_coach_annual' : 'bil_premium_ai_coach',
  kind: BilStoreProductKind.premiumAiCoachSubscription,
  localizedTitle: annual ? 'Annual' : 'Monthly',
  localizedPrice: freeRenewal
      ? r'$0.00'
      : annual
      ? 'CA\$49.99'
      : 'CA\$5.99',
  currencyCode: 'CAD',
  priceMicros: freeRenewal
      ? 0
      : annual
      ? 49990000
      : 5990000,
  billingPeriodIso8601: annual ? 'P1Y' : 'P1M',
  trialEligible: eligible,
  trialPeriodIso8601: annual ? 'P1W' : 'P7D',
  purchaseOfferToken: annual ? 'annual-test' : 'monthly-test',
);

void main() {
  const english = 'Start a 7-day free trial';
  const arabic = 'ابدأ تجربة مجانية لمدة 7 أيام';
  final bar = find.byKey(const ValueKey('store-sticky-purchase-bar'));
  final cta = find.byKey(const ValueKey('store-purchase-cta'));

  for (final locale in ['en', 'ar']) {
    testWidgets('$locale checkout follows selected trial offer and renewal', (
      tester,
    ) async {
      final monthly = offer();
      final annual = offer(annual: true);
      final purchased = <BilStoreOfferMetadata>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: locale == 'ar'
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: BilDynamicStoreOffers(
              locale: locale,
              offers: [monthly, annual],
              initialSelectedProductId: monthly.productId,
              onPurchaseRequested: purchased.add,
              onRestore: null,
              onManage: null,
            ),
          ),
        ),
      );
      final label = locale == 'ar' ? arabic : english;
      final monthlyRenewal = locale == 'ar'
          ? r'ثم CA$5.99 شهريًا. يتجدد تلقائيًا حتى الإلغاء.'
          : r'Then CA$5.99 per month. Renews automatically until canceled.';
      final annualRenewal = locale == 'ar'
          ? r'ثم CA$49.99 سنويًا. يتجدد تلقائيًا حتى الإلغاء.'
          : r'Then CA$49.99 per year. Renews automatically until canceled.';
      expect(
        find.descendant(of: cta, matching: find.text(label)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.text(monthlyRenewal)),
        findsOneWidget,
      );
      await tester.tap(cta);
      final tile = find.byKey(ValueKey('store-offer-${annual.productId}'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump();
      expect(
        find.descendant(of: bar, matching: find.text(annualRenewal)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.text(monthlyRenewal)),
        findsNothing,
      );
      await tester.tap(cta);
      expect(purchased, [same(monthly), same(annual)]);
    });
  }

  testWidgets(
    'verified active tier clears both acquisition cards and purchase footer in place',
    (tester) async {
      final monthly = offer();
      final annual = offer(annual: true);
      final offers = [monthly, annual];
      Future<void> pump(CommercePlan plan) => tester.pumpWidget(
        MaterialApp(
          home: BilDynamicStoreOffers(
            locale: 'en',
            offers: offers,
            initialSelectedProductId: monthly.productId,
            currentPlan: plan,
            purchaseStatusMessage: plan == CommercePlan.free
                ? null
                : 'Purchase verified.',
            onPurchaseRequested: (_) => fail('No purchase was requested'),
            onRestore: () {},
            onManage: () {},
          ),
        ),
      );
      await pump(CommercePlan.free);
      final page = tester.state(find.byType(BilDynamicStoreOffers));
      expect(find.text(english), findsOneWidget);
      expect(find.text('7 days free'), findsNWidgets(2));
      await pump(CommercePlan.premiumAiCoach);
      expect(tester.state(find.byType(BilDynamicStoreOffers)), same(page));
      expect(find.text(english), findsNothing);
      expect(find.text('7 days free'), findsNothing);
      expect(
        find.byKey(const ValueKey('store-cta-trial-renewal')),
        findsNothing,
      );
      expect(bar, findsNothing);
      expect(cta, findsNothing);
      expect(find.text('Purchase verified.'), findsOneWidget);
      expect(
        find.byKey(ValueKey('store-offer-${monthly.productId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('store-offer-${annual.productId}')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'trial is withheld when the account, offer or checkout is unconfirmed',
    (tester) async {
      for (final state in [
        'unknown plan',
        'active',
        'renewing',
        'pending purchase',
        'pending restore',
        'verification',
        'refresh',
        'blocked',
        'unknown eligibility',
        'ineligible',
        'zero renewal',
      ]) {
        final selected = offer(
          eligible: state == 'unknown eligibility'
              ? null
              : state != 'ineligible',
          freeRenewal: state == 'zero renewal',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: BilDynamicStoreOffers(
              key: ValueKey(state),
              locale: 'en',
              offers: [selected],
              currentPlan: switch (state) {
                'unknown plan' => null,
                'active' => CommercePlan.premium,
                'renewing' => CommercePlan.premiumAiCoach,
                _ => CommercePlan.free,
              },
              purchaseInProgress: state == 'pending purchase',
              restoreInProgress: state == 'pending restore',
              onContinueVerification: state == 'verification' ? () {} : null,
              continueVerificationLabel: 'Continue verification',
              refreshingKnownFree: state == 'refresh',
              purchaseAllowedForKind: (_) => state != 'blocked',
              onPurchaseRequested: (_) {},
              onRestore: null,
              onManage: null,
            ),
          ),
        );
        expect(find.text(english), findsNothing, reason: state);
        expect(find.text('7 days free'), findsNothing, reason: state);
        expect(
          find.textContaining('Renews automatically until canceled.'),
          findsNothing,
          reason: state,
        );
        if (state == 'ineligible' || state == 'unknown eligibility') {
          expect(
            find.descendant(
              of: cta,
              matching: find.text(r'Continue · CA$5.99'),
            ),
            findsOneWidget,
            reason: state,
          );
        }
      }
    },
  );
}
