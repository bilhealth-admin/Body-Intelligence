import 'package:body_intelligence_log/features/commerce/domain/store_catalog_configuration.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_offer_metadata.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_dynamic_store_offers.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_copy.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_plans_page.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/commerce/services/verified_store_purchase_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _offer = BilStoreOfferMetadata(
  productId: StoreCatalogConfiguration.premiumMonthly,
  kind: BilStoreProductKind.premiumSubscription,
  localizedTitle: 'Premium',
  localizedPrice: r'$2.49',
  currencyCode: 'USD',
  priceMicros: 2490000,
  billingPeriodIso8601: 'P1M',
);

void main() {
  for (final result in [
    'restore_failed',
    'restore_timeout',
    'restore_cancelled',
    'market_plan_mismatch',
  ]) {
    testWidgets('restore support UI appends fixed code only for $result', (
      tester,
    ) async {
      const supportCode = 'BIL-RS-SYNC-01';
      final store = _OutcomeStore(supportCode: supportCode);
      final catalog = _OutcomeCatalog(store, result);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {StoreCatalogConfiguration.premiumMonthly},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final restore = find.text(BilStoreCopy.text('en', 'restore'));
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      final expected =
          BilStoreCopy.text('en', result) +
          (result == 'restore_failed' ? ' ($supportCode)' : '');
      expect(
        tester
            .widget<BilDynamicStoreOffers>(find.byType(BilDynamicStoreOffers))
            .purchaseStatusMessage,
        expected,
      );
      expect(
        find.byKey(const ValueKey('store-purchase-status')),
        findsOneWidget,
      );
      expect(find.text(expected), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      if (result == 'restore_timeout') {
        final offers = tester.widget<BilDynamicStoreOffers>(
          find.byType(BilDynamicStoreOffers),
        );
        expect(offers.onContinueVerification, isNull);
        expect(
          find.text(BilStoreCopy.text('en', 'purchase_confirmation_pending')),
          findsNothing,
        );
        await tester.ensureVisible(restore);
        await tester.tap(restore);
        await tester.pumpAndSettle();
      }
      if (result == 'market_plan_mismatch') {
        expect(
          tester
              .widget<BilDynamicStoreOffers>(find.byType(BilDynamicStoreOffers))
              .purchaseStatusIsError,
          isTrue,
        );
        expect(expected, contains('subscription settings'));
        expect(
          BilStoreCopy.text('ar', result),
          contains('إعدادات الاشتراك في المتجر'),
        );
        final manage = find.text(BilStoreCopy.text('en', 'manage'));
        await tester.ensureVisible(manage);
        await tester.tap(manage);
        await tester.pumpAndSettle();
        expect(catalog.manages, 1);
      }
      expect(catalog.restores, result == 'restore_timeout' ? 2 : 1);
      expect(catalog.purchases, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final code in ['restore_cancelled', 'restore_unconfirmed']) {
    testWidgets('actual Plans restore shows neutral $code and allows retry', (
      tester,
    ) async {
      final store = _OutcomeStore();
      final catalog = _OutcomeCatalog(store, code);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {StoreCatalogConfiguration.premiumMonthly},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final restore = find.text(BilStoreCopy.text('en', 'restore'));
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();

      final offers = tester.widget<BilDynamicStoreOffers>(
        find.byType(BilDynamicStoreOffers),
      );
      expect(offers.purchaseStatusMessage, BilStoreCopy.text('en', code));
      expect(offers.purchaseStatusIsError, isFalse);
      expect(offers.restoreInProgress, isFalse);
      expect(offers.purchaseInProgress, isFalse);
      expect(find.text(BilStoreCopy.text('en', code)), findsOneWidget);
      expect(
        find.byKey(const ValueKey('store-purchase-status')),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      for (final incorrect in [
        'restore_none',
        'restore_checked',
        'restore_verified',
        'restore_failed',
        'restore_checking',
      ]) {
        expect(find.text(BilStoreCopy.text('en', incorrect)), findsNothing);
      }
      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('store-purchase-cta')))
            .onTap,
        isNotNull,
      );
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(catalog.restores, 2);
      expect(catalog.purchases, 0);
      expect(store.verifiedBenefitRevision, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('late $code cannot clear a verified ownership conflict', (
      tester,
    ) async {
      final conflict = PurchaseOwnershipConflictStore()
        ..recordConflict(StoreCatalogConfiguration.premiumMonthly);
      final container = ProviderContainer(
        overrides: [
          purchaseOwnershipConflictStoreProvider.overrideWithValue(conflict),
        ],
      );
      final store = _OutcomeStore()
        ..lastVerifiedProductId = StoreCatalogConfiguration.premiumMonthly;
      final catalog = _OutcomeCatalog(store, code);
      addTearDown(container.dispose);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: BilStorePlansPage(
              store: store,
              catalog: catalog,
              productIds: const {StoreCatalogConfiguration.premiumMonthly},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      store.report(code);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<BilDynamicStoreOffers>(find.byType(BilDynamicStoreOffers))
            .purchaseStatusMessage,
        BilStoreCopy.text('en', code),
      );
      expect(
        conflict.blockedFor(BilStoreProductKind.premiumSubscription),
        isTrue,
      );
      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('store-purchase-cta')))
            .onTap,
        isNull,
      );
      expect(catalog.purchases, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final code in ['restore_expired', 'restore_inactive']) {
    testWidgets('actual Plans restore explains $code and allows retry', (
      tester,
    ) async {
      final store = _OutcomeStore();
      final catalog = _OutcomeCatalog(store, code);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: BilStorePlansPage(
              store: store,
              catalog: catalog,
              productIds: const {StoreCatalogConfiguration.premiumMonthly},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final restore = find.text(BilStoreCopy.text('en', 'restore'));
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();

      final offers = tester.widget<BilDynamicStoreOffers>(
        find.byType(BilDynamicStoreOffers),
      );
      expect(offers.purchaseStatusMessage, BilStoreCopy.text('en', code));
      expect(offers.purchaseStatusIsError, isFalse);
      expect(find.text(BilStoreCopy.text('en', code)), findsOneWidget);
      expect(
        find.byKey(const ValueKey('store-purchase-status')),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(BilStoreCopy.text('en', 'restore_none')), findsNothing);
      expect(catalog.restores, 1);
      expect(catalog.purchases, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Restore explains and disables while a purchase is processing', (
    tester,
  ) async {
    final store = _OutcomeStore()..state = VerifiedStoreState.purchasePending;
    final catalog = _OutcomeCatalog(store, 'restore_verified');
    addTearDown(store.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {StoreCatalogConfiguration.premiumMonthly},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.ensureVisible(
      find.byKey(const Key('store-restore-unavailable')),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final offers = tester.widget<BilDynamicStoreOffers>(
      find.byType(BilDynamicStoreOffers),
    );
    expect(
      offers.restoreUnavailableMessage,
      BilStoreCopy.text('en', 'restore_blocked_busy'),
    );
    final restoreButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, BilStoreCopy.text('en', 'restore')),
    );
    expect(restoreButton.onPressed, isNull);
    expect(
      find.text(BilStoreCopy.text('en', 'restore_blocked_busy')),
      findsOneWidget,
    );
    expect(catalog.restores, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

final class _OutcomeStore extends VerifiedStorePurchaseService {
  _OutcomeStore({this.supportCode}) {
    state = VerifiedStoreState.ready;
  }

  final String? supportCode;
  @override
  String? get restoreSupportCode => supportCode;

  @override
  bool get canStartPurchase => !busy;

  void report(String code) {
    state = VerifiedStoreState.ready;
    messageCode = code;
    notifyListeners();
  }
}

final class _OutcomeCatalog implements BilStoreCatalogGateway {
  _OutcomeCatalog(this.store, this.code);

  final _OutcomeStore store;
  final String code;
  int restores = 0;
  int manages = 0;
  int purchases = 0;

  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(
    Set<String> productIds,
  ) async => const [_offer];

  @override
  Future<void> openManageSubscriptions() async {
    manages++;
  }

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {
    purchases++;
  }

  @override
  Future<void> restorePurchases() async {
    restores++;
    store.report(code);
  }
}
