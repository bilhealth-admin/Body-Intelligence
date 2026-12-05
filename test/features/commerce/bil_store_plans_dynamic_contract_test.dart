import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_offer_metadata.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_catalog_configuration.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_plans_page.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_copy.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_terminal_copy.dart';
import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/features/commerce/services/verified_store_purchase_service.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  testWidgets(
    'restore without verification shows one unconfirmed status and no success',
    (tester) async {
      final catalog = _RecordingCatalog(const [_monthlyOffer]);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            catalog: catalog,
            productIds: const {'premium.monthly'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final restore = find.text(BilStoreCopy.text('en', 'restore'));
      await tester.ensureVisible(restore);
      await tester.pumpAndSettle();
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(
        find.text(BilStoreTerminalCopy.text('en', 'restore_unconfirmed')!),
        findsOneWidget,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'restore_checked')),
        findsNothing,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.text(BilStoreCopy.text('en', 'restore_checking')),
        findsNothing,
      );
      expect(catalog.requested, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  for (final verifiedEarly in [false, true]) {
    testWidgets(
      'Restore keeps one truthful operation beyond UI deadline; verifiedEarly=$verifiedEarly',
      (tester) async {
        final store = _HeldRestoreStore();
        final catalog = _HeldRestoreCatalog(store);
        addTearDown(store.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: BilStorePlansPage(
                store: store,
                catalog: catalog,
                productIds: const {'premium.monthly'},
              ),
            ),
          ),
        );
        await tester.pump();
        final restore = find.text(BilStoreCopy.text('en', 'restore'));
        await tester.ensureVisible(restore);
        await tester.pumpAndSettle();
        await tester.tap(restore);
        await tester.pump();
        if (verifiedEarly) {
          store.report(VerifiedStoreState.verified, 'subscription_verified');
          await tester.pump();
        }
        expect(
          find.text(BilStoreCopy.text('en', 'restore_checking')),
          findsWidgets,
        );
        expect(
          find.text(BilStoreCopy.text('en', 'purchase_in_progress')),
          findsNothing,
        );
        expect(
          find.text(BilStoreCopy.text('en', 'purchase_verified')),
          findsNothing,
        );
        await tester.pump(const Duration(seconds: 21));
        await tester.pump();
        expect(
          find.text(BilStoreCopy.text('en', 'restore_timeout')),
          findsNothing,
        );
        expect(
          find.text(BilStoreCopy.text('en', 'restore_verified')),
          findsNothing,
        );
        expect(catalog.restoreCalls, 1);
        expect(catalog.requested, isEmpty);
        expect(
          tester
              .widget<InkWell>(find.byKey(const Key('store-purchase-cta')))
              .onTap,
          isNull,
        );
        catalog.complete(verified: verifiedEarly);
        await tester.pump();
        await tester.pump();
        final result = BilStoreCopy.text(
          'en',
          verifiedEarly ? 'restore_verified' : 'purchase_confirmation_pending',
        );
        expect(find.text(result), findsWidgets);
        expect(
          find.text(BilStoreCopy.text('en', 'restore_timeout')),
          findsNothing,
        );
        expect(catalog.restoreCalls, 1);
        expect(catalog.requested, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final pending in [false, true]) {
    testWidgets(
      'Plans re-entry retains ${pending ? 'pending' : 'unknown'} feedback',
      (tester) async {
        final store = _PersistedAttemptStore();
        final catalog = _RecordingCatalog(const [_monthlyOffer]);
        addTearDown(store.dispose);
        Widget page() => MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {'premium.monthly'},
          ),
        );
        await tester.pumpWidget(page());
        await tester.pump();
        store.report(
          pending
              ? VerifiedStoreState.purchasePending
              : VerifiedStoreState.failed,
          pending ? 'purchase_pending' : 'purchase_status_unknown',
        );
        await tester.pump();
        final message = BilStoreCopy.text(
          'en',
          pending
              ? 'purchase_awaiting_approval'
              : 'purchase_confirmation_pending',
        );
        expect(find.text(message), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(page());
        await tester.pump();
        expect(
          find.text(message),
          findsOneWidget,
          reason:
              'route re-entry must not hide a retained unresolved operation',
        );
        expect(
          tester
              .widget<InkWell>(find.byKey(const Key('store-purchase-cta')))
              .onTap,
          pending ? isNull : isNotNull,
        );
        if (!pending) {
          await tester.tap(find.byKey(const Key('store-purchase-cta')));
          await tester.pump();
          expect(catalog.requested, isEmpty);
          expect(
            find.byKey(const Key('store-continue-verification')),
            findsOneWidget,
          );
        }
        expect(catalog.requested, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'passive replay notifications never claim a newly opened purchase',
    (tester) async {
      final store = _PersistedAttemptStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: BilStorePlansPage(
              store: store,
              catalog: _RecordingCatalog(const [_monthlyOffer]),
              productIds: const {'premium.monthly'},
            ),
          ),
        ),
      );
      await tester.pump();
      store.report(
        VerifiedStoreState.purchasePending,
        'reconciliation_pending',
      );
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_in_progress')),
        findsNothing,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_reconciliation_pending')),
        findsNothing,
      );
      expect(store.canStartPurchase, isFalse);
      store.report(
        VerifiedStoreState.failed,
        'reconciliation_verification_failed',
      );
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_reconciliation_failed')),
        findsNothing,
      );
      expect(store.canStartPurchase, isFalse);
      store.report(VerifiedStoreState.verified, 'subscription_verified');
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_verified')),
        findsNothing,
      );
      store.report(VerifiedStoreState.failed, 'restore_verification_failed');
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'restore_verification_failed')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final locale in ['en', 'ar', 'fr', 'es', 'tr']) {
    testWidgets(
      'late native confirmation stays neutral after Premium proof: $locale',
      (tester) async {
        final store = _PersistedAttemptStore()
          ..state = VerifiedStoreState.failed
          ..messageCode = 'purchase_status_unknown';
        final catalog = _RecordingCatalog(const [_monthlyOffer]);
        final paid = SubscriptionState(
          plan: CommercePlan.premium,
          entitlements: const {},
          authority: EntitlementAuthority.verifiedServer,
          currentPeriodEndsAt: DateTime.now().toUtc().add(
            const Duration(hours: 1),
          ),
          isPurchasable: false,
          canRestorePurchases: true,
        );
        final scope = ProviderContainer(
          overrides: [
            verifiedSubscriptionStateProvider.overrideWith((_) async => paid),
            verifiedEntitlementOwnerIdProvider.overrideWithValue(
              'confirmation-owner',
            ),
          ],
        );
        addTearDown(store.dispose);
        try {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: scope,
              child: MaterialApp(
                locale: Locale(locale),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: BilStorePlansPage(
                  store: store,
                  catalog: catalog,
                  productIds: const {'premium.monthly'},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final pending = find.text(
            BilStoreCopy.text(locale, 'purchase_confirmation_pending'),
          );
          expect(pending, findsOneWidget);
          expect(
            find.byKey(const Key('store-current-plan-status')),
            findsOneWidget,
          );
          expect(
            find.text(
              BilStoreCopy.text(locale, 'purchase_verification_unavailable'),
            ),
            findsNothing,
          );
          expect(
            find.text(BilStoreCopy.text(locale, 'purchase_in_progress')),
            findsNothing,
          );
          final status = tester.widget<Text>(pending);
          expect(
            status.style?.color,
            isNot(Theme.of(tester.element(pending)).colorScheme.error),
          );
          expect(store.userOperationInProgress, isFalse);
          expect(store.canStartPurchase, isFalse);
          expect(catalog.requested, isEmpty);
          await tester.pumpWidget(const SizedBox.shrink());
        } finally {
          scope.dispose();
        }
      },
    );
  }

  testWidgets(
    'fresh Free Plans never presents historical reconciliation as a new purchase failure',
    (tester) async {
      final store = _PersistedAttemptStore()
        ..state = VerifiedStoreState.failed
        ..messageCode = 'reconciliation_verification_failed';
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: _RecordingCatalog(const [_monthlyOffer]),
            productIds: const {'premium.monthly'},
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_error')),
        findsNothing,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_reconciliation_failed')),
        findsNothing,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_verification_unavailable')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Plans account replacement cannot inherit the retired attempt or conflict',
    (tester) async {
      final oldStore = _PersistedAttemptStore()
        ..state = VerifiedStoreState.failed
        ..messageCode = 'purchase_status_unknown';
      final nextStore = _PersistedAttemptStore();
      final scope = ProviderContainer(
        overrides: [
          verifiedEntitlementOwnerIdProvider.overrideWithValue('owner-a'),
          verifiedEntitlementLoaderProvider.overrideWithValue(_verifiedFree),
        ],
      );
      addTearDown(() {
        oldStore.dispose();
        nextStore.dispose();
      });
      Widget page(VerifiedStorePurchaseService service) =>
          UncontrolledProviderScope(
            container: scope,
            child: MaterialApp(
              home: BilStorePlansPage(
                store: service,
                catalog: _RecordingCatalog(const [_monthlyOffer]),
                productIds: const {'premium.monthly'},
              ),
            ),
          );
      await tester.pumpWidget(page(oldStore));
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_confirmation_pending')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      scope.updateOverrides([
        verifiedEntitlementOwnerIdProvider.overrideWithValue('owner-b'),
        verifiedEntitlementLoaderProvider.overrideWithValue(_verifiedFree),
      ]);
      await tester.pumpWidget(page(nextStore));
      await tester.pump();
      oldStore.report(
        VerifiedStoreState.failed,
        'purchase_owned_by_another_account',
      );
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_confirmation_pending')),
        findsNothing,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_owned_by_another_account')),
        findsNothing,
      );
      expect(
        scope.read(purchaseOwnershipConflictStoreProvider).blocked,
        isFalse,
      );
      expect(
        tester
            .widget<InkWell>(find.byKey(const Key('store-purchase-cta')))
            .onTap,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      scope.dispose();
      await tester.pump();
    },
  );

  test('extended AI plan summary includes every paid feature above Free', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final code = locale.toLanguageTag();
      if (const {'en', 'ar', 'fr', 'es', 'tr'}.contains(locale.languageCode)) {
        continue;
      }
      final expected = RuntimeCopy.resolve(
        'BIL Free + every paid feature + AI Coach',
        code,
      );
      expect(expected, isNotNull, reason: code);
      expect(
        BilStoreCopy.text(code, 'premium_ai_detail'),
        expected,
        reason: code,
      );
    }
  });
  test('ownership conflict is scoped to the authenticated BIL owner', () {
    final container = ProviderContainer(
      overrides: [
        verifiedEntitlementOwnerIdProvider.overrideWithValue('owner-a'),
      ],
    );
    addTearDown(container.dispose);

    final firstOwner = container.read(purchaseOwnershipConflictStoreProvider);
    firstOwner.recordConflict(StoreCatalogConfiguration.premiumMonthly);
    expect(firstOwner.blocked, isTrue);
    expect(
      identical(
        firstOwner,
        container.read(purchaseOwnershipConflictStoreProvider),
      ),
      isTrue,
    );

    container.updateOverrides([
      verifiedEntitlementOwnerIdProvider.overrideWithValue('owner-b'),
    ]);
    final secondOwner = container.read(purchaseOwnershipConflictStoreProvider);
    expect(identical(firstOwner, secondOwner), isFalse);
    expect(secondOwner.blocked, isFalse);
  });

  testWidgets(
    'changed Play offer reloads the screen without a second purchase',
    (tester) async {
      final store = _CancellationReadyStore();
      final catalog = _ChangedOfferCatalog(store);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {'premium.monthly'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('store-purchase-cta')));
      await tester.pumpAndSettle();
      expect(catalog.loads, 2);
      expect(catalog.requested, hasLength(1));
      expect(find.textContaining('EGP 149.99'), findsWidgets);
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_catalog_changed')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('store-purchase-cta')))
            .onTap,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    },
  );

  testWidgets(
    'settled inactive restore immediately refreshes mounted access without purchasing',
    (tester) async {
      final store = _CancellationReadyStore();
      final catalog = _InactiveRestoreCatalog(store);
      var entitlementLoads = 0;
      var creditLoads = 0;
      var state = SubscriptionState(
        plan: CommercePlan.premium,
        entitlements: const {},
        authority: EntitlementAuthority.verifiedServer,
        currentPeriodEndsAt: DateTime.now().toUtc().add(
          const Duration(hours: 1),
        ),
        isPurchasable: false,
        canRestorePurchases: true,
      );
      final container = ProviderContainer(
        overrides: [
          verifiedSubscriptionStateProvider.overrideWith((_) async {
            entitlementLoads++;
            return state;
          }),
          aiCoachCreditAccessProvider.overrideWith((_) async {
            creditLoads++;
            return false;
          }),
        ],
      );
      final credits = container.listen(aiCoachCreditAccessProvider, (_, _) {});
      addTearDown(() {
        credits.close();
        container.dispose();
        store.dispose();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: BilStorePlansPage(
              store: store,
              catalog: catalog,
              productIds: const {'premium.monthly'},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(catalog.requested, isEmpty);
      final beforeEntitlements = entitlementLoads;
      final beforeCredits = creditLoads;
      state = FreePlan.createState();
      final restore = find.text(BilStoreCopy.text('en', 'restore'));
      await tester.ensureVisible(restore);
      await tester.pumpAndSettle();
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(entitlementLoads, greaterThan(beforeEntitlements));
      expect(creditLoads, greaterThan(beforeCredits));
      expect(
        container.read(verifiedSubscriptionAccessProvider).value?.plan,
        CommercePlan.free,
      );
      expect(catalog.requested, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'unconfirmed receipt shows calm recovery guidance, not loss of access',
    (tester) async {
      final store = _CancellationReadyStore();
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: _RecordingCatalog(const [_monthlyOffer]),
            productIds: const {'premium.monthly'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      store.reportFeedback(VerifiedStoreState.failed, 'verification_failed');
      await tester.pumpAndSettle();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_verification_unavailable')),
        findsOneWidget,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_error')),
        findsNothing,
      );
      store.reportFeedback(
        VerifiedStoreState.purchasePending,
        'purchase_pending',
      );
      await tester.pump();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_awaiting_approval')),
        findsOneWidget,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_in_progress')),
        findsNothing,
      );
      store.reportCancelled();
      await tester.pumpAndSettle();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_awaiting_approval')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    },
  );

  testWidgets(
    'thrown purchase request resolves localized feedback, never raw code',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            catalog: _ThrowingCatalog(),
            productIds: const {'premium.monthly'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('store-purchase-cta')));
      await tester.pumpAndSettle();
      expect(find.text('purchase_failed'), findsNothing);
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_error')),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'restore verification failure never claims that purchase history was checked',
    (tester) async {
      final store = _CancellationReadyStore();
      final catalog = _RestoreVerificationFailureCatalog(store);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {'premium.monthly'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final restore = find.text(BilStoreCopy.text('en', 'restore'));
      await tester.ensureVisible(restore);
      await tester.pumpAndSettle();
      await tester.tap(restore);
      await tester.pumpAndSettle();

      expect(
        find.text(BilStoreCopy.text('en', 'restore_verification_failed')),
        findsWidgets,
      );
      expect(
        find.text(BilStoreCopy.text('en', 'restore_checked')),
        findsNothing,
      );
      expect(catalog.requested, isEmpty);
    },
  );
  testWidgets('restore ownership rejection is not shown as an empty history', (
    tester,
  ) async {
    final store = _CancellationReadyStore();
    final catalog = _RestoreVerificationFailureCatalog(
      store,
      code: 'purchase_owned_by_another_account',
    );
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: BilStorePlansPage(
          store: store,
          catalog: catalog,
          productIds: const {'premium.monthly'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final restore = find.text(BilStoreCopy.text('en', 'restore'));
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(
      find.text(BilStoreCopy.text('en', 'purchase_owned_by_another_account')),
      findsWidgets,
    );
    for (final key in [
      'restore_none',
      'restore_checked',
      'purchase_error',
      'restore_verification_failed',
    ]) {
      expect(find.text(BilStoreCopy.text('en', key)), findsNothing);
    }
    expect(catalog.requested, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ownership conflict survives plans route recreation and blocks repurchase',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          verifiedEntitlementOwnerIdProvider.overrideWithValue('fixture-owner'),
          verifiedEntitlementLoaderProvider.overrideWithValue(_verifiedFree),
        ],
      );
      addTearDown(container.dispose);
      final rejectedStore = _CancellationReadyStore();
      final rejectedCatalog = _RestoreVerificationFailureCatalog(
        rejectedStore,
        code: 'purchase_owned_by_another_account',
      );
      addTearDown(rejectedStore.dispose);

      Widget plans(
        VerifiedStorePurchaseService store,
        BilStoreCatalogGateway catalog,
      ) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: BilStorePlansPage(
              store: store,
              catalog: catalog,
              productIds: const {'premium.monthly'},
            ),
          ),
        );
      }

      await tester.pumpWidget(plans(rejectedStore, rejectedCatalog));
      await tester.pumpAndSettle();
      final restore = find.text(BilStoreCopy.text('en', 'restore'));
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('store-purchase-cta')))
            .onTap,
        isNull,
      );

      // Closing the plans route must not create a fresh, apparently purchasable
      // state for the same signed-in BIL owner.
      await tester.pumpWidget(const SizedBox.shrink());
      final reopenedStore = _CancellationReadyStore();
      final reopenedCatalog = _RecordingCatalog(const [_monthlyOffer]);
      addTearDown(reopenedStore.dispose);
      await tester.pumpWidget(plans(reopenedStore, reopenedCatalog));
      await tester.pumpAndSettle();

      expect(
        find.text(BilStoreCopy.text('en', 'purchase_owned_by_another_account')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('store-purchase-cta')))
            .onTap,
        isNull,
      );

      // Only a server-verified entitlement for the current BIL owner clears the
      // remembered conflict and makes the native purchase action available.
      reopenedStore.reportFeedback(
        VerifiedStoreState.verified,
        'subscription_verified',
      );
      await tester.pumpAndSettle();
      expect(
        find.text(BilStoreCopy.text('en', 'purchase_owned_by_another_account')),
        findsNothing,
      );
      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('store-purchase-cta')))
            .onTap,
        isNotNull,
      );
    },
  );

  testWidgets('plan route is fail-closed when owner store IDs are absent', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: BilStorePlansPage(connectToDeviceStore: false)),
    );
    await tester.pump();

    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Premium'), findsOneWidget);
    expect(find.text('Premium AI Coach'), findsNothing);
    expect(find.text('BIL AI Boost'), findsOneWidget);
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.text('Price unavailable on this device'), findsNWidgets(2));
    expect(find.textContaining('Loading price'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('plan route respects dark interface and 200% text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        darkTheme: ThemeData.dark(),
        themeMode: ThemeMode.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const BilStorePlansPage(connectToDeviceStore: false),
      ),
    );
    await tester.pump();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, isNot(Colors.white));
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('legacy glass paywall is not imported by the production plan route', () {
    final routeSource = File(
      'lib/features/commerce/presentation/bil_store_plans_page.dart',
    ).readAsStringSync();
    expect(routeSource, isNot(contains('glass_store_offer.dart')));
    final renderSource = File(
      'lib/features/commerce/presentation/bil_store_plans_render.dart',
    ).readAsStringSync();
    expect(renderSource, contains('BilDynamicStoreOffers'));
  });

  testWidgets('unavailable price is tappable and reloads the store catalog', (
    tester,
  ) async {
    final catalog = _SequencedCatalog([
      const [],
      const [_monthlyOffer],
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: BilStorePlansPage(
          catalog: catalog,
          productIds: const {'premium.monthly'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(catalog.loadCalls, 1);
    final retry = find.byKey(
      const ValueKey('store-price-retry-premiumSubscription'),
    );
    expect(retry, findsOneWidget);

    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(catalog.loadCalls, 2);
    expect(find.text('EGP 129.99'), findsWidgets);
    expect(retry, findsNothing);
  });

  testWidgets('empty catalog reloads after returning to the foreground', (
    tester,
  ) async {
    final catalog = _SequencedCatalog([
      const [],
      const [_monthlyOffer],
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: BilStorePlansPage(
          catalog: catalog,
          productIds: const {'premium.monthly'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(catalog.loadCalls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(catalog.loadCalls, 2);
    expect(find.text('EGP 129.99'), findsWidgets);
  });

  testWidgets('iOS refreshes a priced catalog after returning to Plans', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const refreshed = BilStoreOfferMetadata(
      productId: 'premium.monthly',
      kind: BilStoreProductKind.premiumSubscription,
      localizedTitle: 'Monthly',
      localizedPrice: 'EGP 149.99',
      currencyCode: 'EGP',
      priceMicros: 149990000,
      billingPeriodIso8601: 'P1M',
    );
    final catalog = _SequencedCatalog([
      const [_monthlyOffer],
      const [refreshed],
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: BilStorePlansPage(
          catalog: catalog,
          productIds: const {'premium.monthly'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(catalog.loadCalls, 1);
    expect(find.text('EGP 129.99'), findsWidgets);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(catalog.loadCalls, 2);
    expect(find.text('EGP 149.99'), findsWidgets);
    expect(find.text('EGP 129.99'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('malformed catalog remains reloadable after app resume', (
    tester,
  ) async {
    const malformed = BilStoreOfferMetadata(
      productId: 'premium.monthly',
      kind: BilStoreProductKind.premiumSubscription,
      localizedTitle: 'Monthly',
      localizedPrice: '',
      currencyCode: 'EGP',
      priceMicros: 129990000,
      billingPeriodIso8601: 'P1M',
    );
    final catalog = _SequencedCatalog([
      const [malformed],
      const [_monthlyOffer],
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: BilStorePlansPage(
          catalog: catalog,
          productIds: const {'premium.monthly'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Price unavailable on this device'), findsNWidgets(2));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(catalog.loadCalls, 2);
    expect(find.text('EGP 129.99'), findsWidgets);
  });

  testWidgets('resume does not duplicate an in-flight store query', (
    tester,
  ) async {
    final catalog = _DeferredCatalog();
    await tester.pumpWidget(
      MaterialApp(
        home: BilStorePlansPage(
          catalog: catalog,
          productIds: const {'premium.monthly'},
        ),
      ),
    );
    await tester.pump();
    expect(catalog.loadCalls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(catalog.loadCalls, 1);
    catalog.complete(const [_monthlyOffer]);
    await tester.pumpAndSettle();
    expect(find.text('EGP 129.99'), findsWidgets);
  });

  for (final entry in const {
    'en': 'Processing your purchase…',
    'ar': 'جارٍ معالجة عملية الشراء…',
    'fr': 'Traitement de votre achat…',
    'es': 'Procesando tu compra…',
    'tr': 'Satın alma işleminiz işleniyor…',
  }.entries) {
    testWidgets(
      'Continue dispatches exactly one selected store offer [${entry.key}]',
      (tester) async {
        final catalog = _DeferredPurchaseCatalog();
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(entry.key),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: BilStorePlansPage(
              catalog: catalog,
              productIds: const {'premium.monthly'},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cta = find.byKey(const ValueKey('store-purchase-cta'));
        expect(cta, findsOneWidget);
        expect(catalog.requested, isEmpty);
        await tester.tap(cta);
        await tester.pump();

        expect(catalog.requested, <BilStoreOfferMetadata>[_monthlyOffer]);
        expect(find.text(entry.value), findsOneWidget);
        expect(tester.widget<InkWell>(cta).onTap, isNull);

        catalog.completePurchase();
        await tester.pumpAndSettle();
        expect(tester.widget<InkWell>(cta).onTap, isNotNull);
      },
    );
  }

  testWidgets(
    'a cancelled native sheet clears feedback and permits a lower term',
    (tester) async {
      final store = _CancellationReadyStore();
      final catalog = _RecordingCatalog(const [_monthlyOffer, _annualOffer]);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {'premium.monthly', 'premium.annual'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      store.reportCancelled();
      await tester.pump();

      final cta = find.byKey(const ValueKey('store-purchase-cta'));
      expect(find.byKey(const ValueKey('store-purchase-status')), findsNothing);
      expect(tester.widget<InkWell>(cta).onTap, isNotNull);

      final monthly = find.byKey(const ValueKey('store-offer-premium.monthly'));
      await tester.ensureVisible(monthly);
      await tester.tap(monthly);
      await tester.pump();
      await tester.tap(cta);
      await tester.pump();

      expect(catalog.requested, <BilStoreOfferMetadata>[_monthlyOffer]);
    },
  );

  testWidgets(
    'changing term clears retryable purchase feedback without reopening the route',
    (tester) async {
      final store = _CancellationReadyStore();
      final catalog = _RecordingCatalog(const [_monthlyOffer, _annualOffer]);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: BilStorePlansPage(
            store: store,
            catalog: catalog,
            productIds: const {'premium.monthly', 'premium.annual'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      store.reportFeedback(VerifiedStoreState.failed, 'purchase_failed');
      await tester.pump();
      expect(
        find.byKey(const ValueKey('store-purchase-status')),
        findsOneWidget,
      );

      final annual = find.byKey(const ValueKey('store-offer-premium.annual'));
      await tester.ensureVisible(annual);
      await tester.tap(annual);
      await tester.pump();

      expect(find.byKey(const ValueKey('store-purchase-status')), findsNothing);
      expect(find.text('EGP 999.99'), findsWidgets);
      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('store-purchase-cta')))
            .onTap,
        isNotNull,
      );
    },
  );
}

const _monthlyOffer = BilStoreOfferMetadata(
  productId: 'premium.monthly',
  kind: BilStoreProductKind.premiumSubscription,
  localizedTitle: 'Monthly',
  localizedPrice: 'EGP 129.99',
  currencyCode: 'EGP',
  priceMicros: 129990000,
  billingPeriodIso8601: 'P1M',
);

Future<SubscriptionState> _verifiedFree() async => SubscriptionState(
  plan: CommercePlan.free,
  entitlements: FreePlan.entitlements,
  authority: EntitlementAuthority.verifiedServer,
  isPurchasable: false,
  canRestorePurchases: false,
);

const _annualOffer = BilStoreOfferMetadata(
  productId: 'premium.annual',
  kind: BilStoreProductKind.premiumSubscription,
  localizedTitle: 'Annual',
  localizedPrice: 'EGP 999.99',
  currencyCode: 'EGP',
  priceMicros: 999990000,
  billingPeriodIso8601: 'P1Y',
);

final class _SequencedCatalog implements BilStoreCatalogGateway {
  _SequencedCatalog(this.responses);

  final List<List<BilStoreOfferMetadata>> responses;
  int loadCalls = 0;

  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(Set<String> productIds) async {
    final index = loadCalls < responses.length
        ? loadCalls
        : responses.length - 1;
    loadCalls += 1;
    return responses[index];
  }

  @override
  Future<void> openManageSubscriptions() async {}

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {}

  @override
  Future<void> restorePurchases() async {}
}

final class _DeferredCatalog implements BilStoreCatalogGateway {
  final Completer<List<BilStoreOfferMetadata>> _result = Completer();
  int loadCalls = 0;

  void complete(List<BilStoreOfferMetadata> offers) => _result.complete(offers);

  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(Set<String> productIds) {
    loadCalls += 1;
    return _result.future;
  }

  @override
  Future<void> openManageSubscriptions() async {}

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {}

  @override
  Future<void> restorePurchases() async {}
}

final class _DeferredPurchaseCatalog implements BilStoreCatalogGateway {
  final Completer<void> _purchase = Completer<void>();
  final List<BilStoreOfferMetadata> requested = [];

  void completePurchase() => _purchase.complete();

  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(
    Set<String> productIds,
  ) async => const [_monthlyOffer];

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) {
    requested.add(offer);
    return _purchase.future;
  }

  @override
  Future<void> openManageSubscriptions() async {}

  @override
  Future<void> restorePurchases() async {}
}

final class _CancellationReadyStore extends VerifiedStorePurchaseService {
  void reportFeedback(VerifiedStoreState nextState, String code) {
    state = nextState;
    messageCode = code;
    if (code == 'purchase_owned_by_another_account') {
      ownershipConflictProductId = StoreCatalogConfiguration.premiumMonthly;
    }
    if (code == 'subscription_verified') {
      lastVerifiedProductId = StoreCatalogConfiguration.premiumMonthly;
    }
    notifyListeners();
  }

  @override
  bool get canStartPurchase => true;

  @override
  bool get busy => false;

  void reportCancelled() {
    state = VerifiedStoreState.cancelled;
    messageCode = 'purchase_cancelled';
    notifyListeners();
  }
}

final class _RecordingCatalog implements BilStoreCatalogGateway {
  _RecordingCatalog(this.offers);

  final List<BilStoreOfferMetadata> offers;
  final List<BilStoreOfferMetadata> requested = [];

  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(
    Set<String> productIds,
  ) async => offers;

  @override
  Future<void> openManageSubscriptions() async {}

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {
    requested.add(offer);
  }

  @override
  Future<void> restorePurchases() async {}
}

final class _ThrowingCatalog extends _RecordingCatalog {
  _ThrowingCatalog() : super(const [_monthlyOffer]);

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {
    throw StateError('native sheet unavailable');
  }
}

final class _ChangedOfferCatalog extends _RecordingCatalog {
  _ChangedOfferCatalog(this.store) : super(const [_monthlyOffer]);
  final _CancellationReadyStore store;
  int loads = 0;
  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(Set<String> productIds) async {
    loads++;
    return requested.isEmpty
        ? offers
        : const [
            BilStoreOfferMetadata(
              productId: 'premium.monthly',
              kind: BilStoreProductKind.premiumSubscription,
              localizedTitle: 'Monthly',
              localizedPrice: 'EGP 149.99',
              currencyCode: 'EGP',
              priceMicros: 149990000,
              billingPeriodIso8601: 'P1M',
            ),
          ];
  }

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {
    requested.add(offer);
    store.reportFeedback(VerifiedStoreState.ready, 'store_catalog_changed');
  }
}

final class _RestoreVerificationFailureCatalog extends _RecordingCatalog {
  _RestoreVerificationFailureCatalog(
    this.store, {
    this.code = 'restore_verification_failed',
  }) : super(const [_monthlyOffer]);

  final _CancellationReadyStore store;
  final String code;

  @override
  Future<void> restorePurchases() async {
    store.reportFeedback(VerifiedStoreState.failed, code);
  }
}

final class _InactiveRestoreCatalog extends _RecordingCatalog {
  _InactiveRestoreCatalog(this.store) : super(const [_monthlyOffer]);

  final _CancellationReadyStore store;

  @override
  Future<void> restorePurchases() async {
    store.reportFeedback(VerifiedStoreState.ready, 'no_restorable_purchases');
  }
}

// Catalog loading deliberately emits no service notification. This reproduces
// reopening a shared service whose initialize() preserves an unresolved result.
final class _HeldRestoreStore extends _PersistedAttemptStore {
  bool restoring = false;
  @override
  bool get isRestoring => restoring;
  @override
  bool get busy => restoring || super.busy;
  @override
  bool get canStartPurchase => !busy && super.canStartPurchase;
}

final class _HeldRestoreCatalog extends _RecordingCatalog {
  _HeldRestoreCatalog(this.store) : super(const [_monthlyOffer]);
  final _HeldRestoreStore store;
  final _done = Completer<void>();
  int restoreCalls = 0;
  @override
  Future<void> restorePurchases() {
    restoreCalls++;
    store.restoring = true;
    store.report(VerifiedStoreState.purchasePending, 'restore_pending');
    return _done.future;
  }

  void complete({required bool verified}) {
    store.restoring = false;
    store.report(
      verified ? VerifiedStoreState.verified : VerifiedStoreState.failed,
      verified ? 'subscription_verified' : 'purchase_status_unknown',
    );
    _done.complete();
  }
}

final class _PersistedAttemptStore extends VerifiedStorePurchaseService {
  _PersistedAttemptStore() {
    state = VerifiedStoreState.ready;
  }
  @override
  bool get busy => state == VerifiedStoreState.purchasePending;
  @override
  bool get canStartPurchase => state == VerifiedStoreState.ready;
  void report(VerifiedStoreState value, String code) {
    state = value;
    messageCode = code;
    if (code == 'purchase_owned_by_another_account') {
      ownershipConflictProductId = StoreCatalogConfiguration.premiumMonthly;
    }
    notifyListeners();
  }
}
