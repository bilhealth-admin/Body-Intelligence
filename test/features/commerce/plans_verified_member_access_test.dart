import 'dart:async';

import 'package:body_intelligence_log/shared/widgets/bil_compact_activity_indicator.dart';

import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/entitlement_resolver.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_offer_metadata.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_lifecycle.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_record.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_dynamic_store_offers.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_plans_page.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_provider.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_copy.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

final _now = DateTime.utc(2026, 11, 6);

SubscriptionState _verified(CommercePlan plan) =>
    const EntitlementResolver().resolve(
      record: SubscriptionRecord(
        plan: plan,
        lifecycle: SubscriptionLifecycle.active,
        authorityVerified: true,
        // Server-issued review grants have no purchased store provider.
        provider: null,
        startedAt: _now.subtract(const Duration(days: 1)),
        currentPeriodEndsAt: _now.add(const Duration(days: 1)),
      ),
      now: _now,
    );

ProviderContainer _container(Future<SubscriptionState> Function() load) =>
    ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        verifiedEntitlementOwnerIdProvider.overrideWithValue('fixture-owner'),
        verifiedEntitlementClockProvider.overrideWithValue(() => _now),
        verifiedEntitlementLoaderProvider.overrideWithValue(load),
      ],
    );

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container,
  _Catalog catalog, {
  String? focus,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: BilStorePlansPage(
          catalog: catalog,
          connectToDeviceStore: false,
          productIds: catalog.offers.map((offer) => offer.productId).toSet(),
          initialFocus: focus,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _disposeFixture(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // Dispose inside the widget test's fake clock, before its timer invariants.
  // addTearDown remains an idempotent safety net if an assertion fails early.
  container.dispose();
  await tester.pump();
}

void main() {
  setUpAll(loadVisualEvidenceFont);

  for (final (language, lifecycle, manageOnDevice) in const [
    ('en', SubscriptionLifecycle.active, true),
    ('ar', SubscriptionLifecycle.active, true),
    ('ar', SubscriptionLifecycle.cancelled, true),
    ('en', SubscriptionLifecycle.gracePeriod, true),
    ('en', SubscriptionLifecycle.active, false),
  ]) {
    testWidgets(
      'verified Plans $language ${lifecycle.name} explains the period; device=$manageOnDevice',
      (tester) async {
        final arabic = language == 'ar';
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final grace = lifecycle == SubscriptionLifecycle.gracePeriod;
        final start = _now.subtract(const Duration(days: 10));
        final periodEnd = grace
            ? _now.subtract(const Duration(days: 1))
            : _now.add(const Duration(days: 20));
        final graceEnd = grace ? _now.add(const Duration(days: 2)) : null;
        final container = _container(
          () async => SubscriptionState(
            plan: CommercePlan.premiumAiCoach,
            entitlements: const {
              CommerceEntitlement.adFree,
              CommerceEntitlement.mealPlanning,
            },
            authority: EntitlementAuthority.verifiedServer,
            lifecycle: lifecycle,
            provider: arabic || !manageOnDevice
                ? SubscriptionProvider.apple
                : SubscriptionProvider.google,
            startedAt: start,
            currentPeriodEndsAt: periodEnd,
            gracePeriodEndsAt: graceEnd,
            isPurchasable: true,
            canRestorePurchases: true,
          ),
        );
        addTearDown(container.dispose);
        final catalog = _Catalog(const [_aiAnnual]);
        const frame = Key('verified-membership-evidence');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: visualEvidenceTheme(
                BilFlagshipTheme.light(isArabic: arabic),
                fontFamily: arabic ? 'NotoArabicEvidence' : 'RobotoEvidence',
              ),
              debugShowCheckedModeBanner: false,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(arabic ? 1.7 : 1),
                ),
                child: RepaintBoundary(key: frame, child: child!),
              ),
              home: BilStorePlansPage(
                catalog: catalog,
                connectToDeviceStore: false,
                productIds: const {'ai.annual'},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final card = find.byKey(const Key('store-membership-summary'));
        final dateText = find.byKey(const Key('store-current-plan-period'));
        final dates = MaterialLocalizations.of(tester.element(card));
        final dateRange = tester.widget<Text>(dateText).data!;
        expect(
          dateRange,
          contains(
            dates.formatMediumDate((grace ? periodEnd : start).toLocal()),
          ),
        );
        expect(
          dateRange,
          contains(dates.formatMediumDate((graceEnd ?? periodEnd).toLocal())),
        );
        final expectedStatus = switch (lifecycle) {
          SubscriptionLifecycle.cancelled => 'التجديد التلقائي متوقف',
          SubscriptionLifecycle.gracePeriod => 'Payment grace period',
          _ => AppLocalizations(Locale(language)).text('Active'),
        };
        expect(
          find.descendant(of: card, matching: find.text(expectedStatus)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text(
              BilStoreCopy.text(language, 'premium_benefit_3'),
            ),
          ),
          findsOneWidget,
        );
        final inCardManage = find.byKey(const Key('store-current-plan-manage'));
        expect(inCardManage, manageOnDevice ? findsOneWidget : findsNothing);
        expect(
          find.text(BilStoreCopy.text(language, 'manage')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('store-purchase-cta')), findsNothing);
        expect(catalog.requested, isEmpty);
        if (manageOnDevice) {
          expect(inCardManage.hitTestable(), findsOneWidget);
          await settleVisualAssetImages(tester);
          await captureClosureSurface(
            tester,
            find.byKey(frame),
            'membership-$language-${lifecycle.name}',
          );
          await tester.tap(inCardManage);
          await tester.pumpAndSettle();
          expect(catalog.manageRequests, 1);
        }
        expect(tester.takeException(), isNull);
        await _disposeFixture(tester, container);
      },
      variant: TargetPlatformVariant({
        language == 'ar' ? TargetPlatform.iOS : TargetPlatform.android,
      }),
    );
  }

  testWidgets(
    'verified trial card displays only granted benefits at Arabic 200%',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = _container(
        () async => SubscriptionState(
          plan: CommercePlan.premiumAiCoach,
          entitlements: const {CommerceEntitlement.mealPlanning},
          authority: EntitlementAuthority.verifiedServer,
          lifecycle: SubscriptionLifecycle.trial,
          startedAt: _now.subtract(const Duration(days: 1)),
          trialEndsAt: _now.add(const Duration(days: 1)),
          isPurchasable: false,
          canRestorePurchases: true,
        ),
      );
      final catalog = _Catalog(const [], failRestore: true);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark(),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: BilStorePlansPage(
              catalog: catalog,
              connectToDeviceStore: false,
              productIds: const {'ai.annual'},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.byKey(const Key('store-membership-summary'));
      expect(card, findsOneWidget);
      expect(Directionality.of(tester.element(card)), TextDirection.rtl);
      expect(
        find.ancestor(of: card, matching: find.byType(SingleChildScrollView)),
        findsOneWidget,
      );
      Finder inCard(String text) =>
          find.descendant(of: card, matching: find.text(text));
      expect(inCard('تجربة مجانية'), findsOneWidget);
      expect(inCard('مخطط وجبات شخصي'), findsOneWidget);
      expect(inCard('بدون إعلانات'), findsNothing);
      expect(inCard('ربط المصادر الصحية'), findsNothing);
      expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
      expect(
        find.byKey(const Key('store-current-plan-continue')).hitTestable(),
        findsOneWidget,
      );

      final restore = find.widgetWithIcon(
        OutlinedButton,
        Icons.restore_rounded,
      );
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('store-purchase-status')),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(catalog.requested, isEmpty);
      expect(tester.takeException(), isNull);
      await _disposeFixture(tester, container);
    },
  );

  testWidgets('ready store cannot label unresolved account Free or sell again', (
    tester,
  ) async {
    final authority = Completer<SubscriptionState>();
    final container = _container(() => authority.future);
    final catalog = _Catalog(const [_aiAnnual]);
    addTearDown(container.dispose);
    await _pump(tester, container, catalog);
    expect(find.text('Checking subscription'), findsNothing);
    expect(find.byType(BilCompactActivityIndicator), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    expect(find.text('Current plan'), findsNothing);
    expect(find.byKey(const Key('store-current-plan-status')), findsNothing);
    expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
    // Even a queued callback from an older rendered offer must recheck access.
    tester
        .widget<BilDynamicStoreOffers>(find.byType(BilDynamicStoreOffers))
        .onPurchaseRequested(_aiAnnual);
    await tester.pump();
    expect(catalog.requested, isEmpty);

    authority.complete(_verified(CommercePlan.premiumAiCoach));
    await tester.pumpAndSettle();
    expect(find.text('Current plan: Premium AI Coach'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
    expect(
      find.byKey(const Key('store-current-plan-continue')),
      findsOneWidget,
    );
    expect(catalog.requested, isEmpty);
    await _disposeFixture(tester, container);
  });

  testWidgets(
    'server-issued paid access continues into the app without purchase',
    (tester) async {
      final container = _container(
        () async => _verified(CommercePlan.premiumAiCoach),
      );
      final catalog = _Catalog(const [_aiAnnual]);
      final router = GoRouter(
        initialLocation: '/plans',
        routes: [
          GoRoute(
            path: '/plans',
            builder: (_, _) => BilStorePlansPage(
              catalog: catalog,
              connectToDeviceStore: false,
              productIds: const {'ai.annual'},
            ),
          ),
          GoRoute(
            path: '/dashboard',
            builder: (_, _) => const Scaffold(body: Text('Dashboard fixture')),
          ),
        ],
      );
      addTearDown(() {
        container.dispose();
        router.dispose();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('store-current-plan-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Dashboard fixture'), findsOneWidget);
      expect(catalog.requested, isEmpty);
      await _disposeFixture(tester, container);
    },
  );

  testWidgets(
    'current grant stays usable when Play has no purchasable catalog',
    (tester) async {
      final container = _container(
        () async => _verified(CommercePlan.premiumAiCoach),
      );
      final catalog = _Catalog(const []);
      addTearDown(container.dispose);
      await _pump(tester, container, catalog);
      await tester.pumpAndSettle();
      expect(find.text('Active'), findsOneWidget);
      expect(
        find.byKey(const Key('store-current-plan-continue')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
      expect(catalog.requested, isEmpty);
      await _disposeFixture(tester, container);
    },
  );

  for (final fails in [false, true]) {
    testWidgets('unverified access is retryable, never Free; error=$fails', (
      tester,
    ) async {
      var retried = false;
      final container = _container(() async {
        if (retried) return _verified(CommercePlan.free);
        if (fails) throw StateError('synthetic authority outage');
        return FreePlan.createState();
      });
      final catalog = _Catalog(const [_aiAnnual]);
      addTearDown(container.dispose);
      await _pump(tester, container, catalog);
      await tester.pumpAndSettle();
      expect(find.text('Subscription check unavailable'), findsOneWidget);
      expect(find.text('Current plan'), findsNothing);
      expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
      expect(catalog.requested, isEmpty);
      retried = true;
      await tester.tap(find.byKey(const Key('store-account-access-retry')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('store-account-access-status')),
        findsNothing,
      );
      expect(find.text('Current plan'), findsOneWidget);
      final checkout = find.byKey(const Key('store-purchase-cta'));
      expect(tester.widget<InkWell>(checkout).onTap, isNotNull);
      await tester.tap(checkout);
      await tester.pumpAndSettle();
      expect(catalog.requested, [_aiAnnual]);
      await _disposeFixture(tester, container);
    });
  }

  testWidgets(
    'a completed offline reread preserves the visible CTA without selling',
    (tester) async {
      var state = _verified(CommercePlan.free);
      final container = _container(() async => state);
      final catalog = _Catalog(const [_aiAnnual]);
      final cta = find.byKey(const Key('store-purchase-cta'));
      try {
        await _pump(tester, container, catalog);
        await tester.pumpAndSettle();
        final before = tester.element(cta);
        state = FreePlan.createState();
        container.invalidate(verifiedSubscriptionStateProvider);
        await tester.pumpAndSettle();
        expect(tester.element(cta), same(before));
        await tester.tap(cta);
        await tester.pumpAndSettle();
        expect(catalog.requested, isEmpty);
        expect(find.text('Subscription check unavailable'), findsOneWidget);
        state = _verified(CommercePlan.free);
        final retry = find.text('Try again');
        expect(retry.hitTestable(), findsOneWidget);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(cta.hitTestable(), findsOneWidget);
        await tester.tap(cta);
        await tester.pumpAndSettle();
        expect(catalog.requested, [_aiAnnual]);
      } finally {
        await _disposeFixture(tester, container);
      }
    },
  );

  testWidgets(
    'an initial held read stays neutral and keeps explicit recovery available',
    (tester) async {
      final held = Completer<SubscriptionState>();
      var reads = 0;
      final container = _container(() {
        reads++;
        return held.future;
      });
      final catalog = _Catalog(const [_aiAnnual]);
      try {
        await _pump(tester, container, catalog);
        await tester.pump();
        final refresh = find.byKey(const Key('store-request-account-refresh'));
        expect(refresh, findsOneWidget);
        final before = tester.getRect(refresh);
        await tester.pump(const Duration(seconds: 31));
        await tester.pump();
        expect(tester.getRect(refresh), before);
        expect(find.text('Subscription check unavailable'), findsNothing);
        expect(find.text('Checking subscription'), findsNothing);
        expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
        expect(catalog.requested, isEmpty);
        final readsBeforeTap = reads;
        await tester.tap(refresh);
        await tester.pump();
        expect(reads, readsBeforeTap + 1);
        expect(tester.widget<TextButton>(refresh).onPressed, isNull);
        expect(catalog.requested, isEmpty);
      } finally {
        held.complete(_verified(CommercePlan.free));
        await _disposeFixture(tester, container);
      }
    },
  );

  testWidgets('a held reread leaves an active member header untouched', (
    tester,
  ) async {
    final held = Completer<SubscriptionState>();
    var reads = 0;
    final paid = _verified(CommercePlan.premiumAiCoach);
    final container = _container(
      () => ++reads == 1 ? Future.value(paid) : held.future,
    );
    final catalog = _Catalog(const [_aiAnnual]);
    try {
      await _pump(tester, container, catalog);
      await tester.pumpAndSettle();
      final header = find.byKey(const Key('store-current-plan-continue'));
      final before = tester.element(header);
      container.invalidate(verifiedSubscriptionStateProvider);
      await tester.pump();
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(tester.element(header), same(before));
      expect(find.byKey(const Key('store-slow-access-retry')), findsNothing);
      expect(find.text('Subscription check unavailable'), findsNothing);
      expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
      expect(catalog.requested, isEmpty);
    } finally {
      if (!held.isCompleted) held.complete(paid);
      await _disposeFixture(tester, container);
    }
  });

  testWidgets(
    'a stalled read stays silent until checkout requests one explicit recheck',
    (tester) async {
      final held = Completer<SubscriptionState>();
      final recovery = Completer<SubscriptionState>();
      var reads = 0;
      final container = _container(() {
        reads++;
        return switch (reads) {
          1 => Future.value(_verified(CommercePlan.free)),
          2 => held.future,
          _ => recovery.future,
        };
      });
      final catalog = _Catalog(const [_aiAnnual]);
      final cta = find.byKey(const Key('store-purchase-cta'));
      final retry = find.byKey(const Key('store-slow-access-retry'));
      try {
        await _pump(tester, container, catalog);
        await tester.pumpAndSettle();
        container.invalidate(verifiedSubscriptionStateProvider);
        await tester.pump();
        await tester.pump(const Duration(seconds: 29));
        expect(retry, findsNothing);
        expect(reads, 2);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(retry, findsNothing);
        expect(find.text('Subscription check unavailable'), findsNothing);
        expect(cta, findsOneWidget);
        expect(catalog.requested, isEmpty);
        await tester.tap(cta);
        await tester.pumpAndSettle();
        expect(retry, findsOneWidget);
        expect(catalog.requested, isEmpty);
        await tester.tap(retry);
        await tester.pump();
        expect(reads, 3);
        await tester.pump(const Duration(seconds: 31));
        await tester.pump();
        expect(retry, findsNothing);
        expect(find.text('Subscription check unavailable'), findsOneWidget);
        expect(reads, 3);
        expect(catalog.requested, isEmpty);
        recovery.complete(_verified(CommercePlan.premiumAiCoach));
        await tester.pumpAndSettle();
        held.complete(_verified(CommercePlan.free));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('store-current-plan-continue')),
          findsOneWidget,
        );
        expect(cta, findsNothing);
        expect(catalog.requested, isEmpty);
      } finally {
        if (!held.isCompleted) held.complete(FreePlan.createState());
        if (!recovery.isCompleted) recovery.complete(FreePlan.createState());
        await _disposeFixture(tester, container);
      }
    },
  );

  testWidgets('queued Free checkout cannot purchase an already verified tier', (
    tester,
  ) async {
    var plan = CommercePlan.free;
    final container = _container(() async => _verified(plan));
    final catalog = _Catalog(const [_aiAnnual]);
    addTearDown(container.dispose);
    await _pump(tester, container, catalog);
    await tester.pumpAndSettle();
    final queued = tester
        .widget<BilDynamicStoreOffers>(find.byType(BilDynamicStoreOffers))
        .onPurchaseRequested;
    plan = CommercePlan.premiumAiCoach;
    container.invalidate(verifiedSubscriptionStateProvider);
    await tester.pumpAndSettle();
    queued(_aiAnnual);
    await tester.pumpAndSettle();
    expect(catalog.requested, isEmpty);
    expect(find.byKey(const Key('store-purchase-cta')), findsNothing);
    await _disposeFixture(tester, container);
  });

  for (final plan in [CommercePlan.premium, CommercePlan.premiumAiCoach]) {
    testWidgets('different-tier store changes remain available for $plan', (
      tester,
    ) async {
      final container = _container(() async => _verified(plan));
      final offer = plan == CommercePlan.premium ? _aiAnnual : _premiumMonthly;
      final catalog = _Catalog([offer]);
      addTearDown(container.dispose);
      await _pump(tester, container, catalog);
      await tester.pumpAndSettle();
      final checkout = find.byKey(const Key('store-purchase-cta'));
      expect(tester.widget<InkWell>(checkout).onTap, isNotNull);
      await tester.tap(checkout);
      await tester.pumpAndSettle();
      expect(catalog.requested, [offer]);
      await _disposeFixture(tester, container);
    });
  }

  for (final verified in [false, true]) {
    testWidgets(
      'Boost checkout stays independent of membership; known=$verified',
      (tester) async {
        final container = _container(
          () async => verified
              ? _verified(CommercePlan.premiumAiCoach)
              : FreePlan.createState(),
        );
        final catalog = _Catalog(const [_aiAnnual, _boost]);
        addTearDown(container.dispose);
        await _pump(tester, container, catalog, focus: 'boost');
        await tester.pumpAndSettle();
        final checkout = find.byKey(const Key('store-purchase-cta'));
        expect(tester.widget<InkWell>(checkout).onTap, isNotNull);
        await tester.tap(checkout);
        await tester.pumpAndSettle();
        expect(catalog.requested, [_boost]);
        await _disposeFixture(tester, container);
      },
    );
  }
}

const _aiAnnual = BilStoreOfferMetadata(
  productId: 'ai.annual',
  kind: BilStoreProductKind.premiumAiCoachSubscription,
  localizedTitle: 'Annual',
  localizedPrice: '£54.99',
  currencyCode: 'GBP',
  priceMicros: 54990000,
  billingPeriodIso8601: 'P1Y',
);

const _premiumMonthly = BilStoreOfferMetadata(
  productId: 'premium.monthly',
  kind: BilStoreProductKind.premiumSubscription,
  localizedTitle: 'Monthly',
  localizedPrice: '£4.99',
  currencyCode: 'GBP',
  priceMicros: 4990000,
  billingPeriodIso8601: 'P1M',
);

const _boost = BilStoreOfferMetadata(
  productId: 'ai.boost',
  kind: BilStoreProductKind.aiBoostConsumable,
  localizedTitle: 'AI Boost',
  localizedPrice: '£2.49',
  currencyCode: 'GBP',
  priceMicros: 2490000,
);

final class _Catalog implements BilStoreCatalogGateway {
  _Catalog(this.offers, {this.failRestore = false});

  final bool failRestore;

  final List<BilStoreOfferMetadata> offers;
  final List<BilStoreOfferMetadata> requested = [];
  int manageRequests = 0;

  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(
    Set<String> productIds,
  ) async => offers;

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {
    requested.add(offer);
  }

  @override
  Future<void> openManageSubscriptions() async {
    manageRequests++;
  }

  @override
  Future<void> restorePurchases() async {
    if (failRestore) throw StateError('Fixture store restore failed');
  }
}
