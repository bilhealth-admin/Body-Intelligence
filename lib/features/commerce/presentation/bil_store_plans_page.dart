import '../../../shared/widgets/bil_page_heading.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/localization/app_localizations.dart';
import '../domain/commerce_entitlement.dart';
import '../domain/commerce_plan.dart';
import '../domain/subscription_lifecycle.dart';
import '../domain/subscription_provider.dart';
import '../domain/subscription_state.dart';
import '../domain/market_offer_policy.dart';
import '../domain/store_catalog_configuration.dart';
import '../domain/store_offer_metadata.dart';
import '../services/verified_store_catalog_adapter.dart';
import '../services/verified_store_purchase_service.dart';
import '../providers/commerce_providers.dart';
import '../providers/app_purchase_providers.dart';
import '../../intelligence_center/services/ai_boost_purchase_service.dart';
import 'bil_dynamic_store_offers.dart';
import 'bil_store_copy.dart';

part 'bil_store_plans_presentation.dart';
part 'bil_store_plans_catalog_policy.dart';
part 'bil_store_plans_render.dart';

/// The production plan route. It no longer embeds legacy or synthetic prices.
class BilStorePlansPage extends ConsumerWidget {
  const BilStorePlansPage({
    super.key,
    this.store,
    this.catalog,
    this.connectToDeviceStore = true,
    this.productIds,
    this.initialFocus,
    this.openLegalUrl,
  });

  final VerifiedStorePurchaseService? store;
  final BilStoreCatalogGateway? catalog;
  final bool connectToDeviceStore;
  final Set<String>? productIds;
  final String? initialFocus;
  final Future<bool> Function(Uri)? openLegalUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usesSharedStore =
        store == null && catalog == null && connectToDeviceStore;
    final visit = usesSharedStore
        ? ref.watch(verifiedEntitlementOwnerVisitProvider)
        : null;
    // A mounted Plans route must release an earlier owner's native services.
    return _BilStorePlansSession(
      key: ValueKey((visit, store, catalog, connectToDeviceStore)),
      configuration: this,
    );
  }
}

class _BilStorePlansSession extends ConsumerStatefulWidget {
  const _BilStorePlansSession({required this.configuration, super.key});

  final BilStorePlansPage configuration;

  @override
  ConsumerState<_BilStorePlansSession> createState() =>
      _BilStorePlansPageState();
}

class _BilStorePlansPageState extends ConsumerState<_BilStorePlansSession>
    with WidgetsBindingObserver {
  BilStorePlansPage get _configuration => widget.configuration;
  VerifiedStorePurchaseService? _ownedStore;
  AiBoostPurchaseService? _sharedBoost;
  late final BilStoreCatalogGateway? _catalog;
  List<BilStoreOfferMetadata> _offers = const [];
  bool _loading = true;
  bool _loadInFlight = false;
  bool _restoring = false;
  bool _purchaseRequestInFlight = false;
  String? _purchaseFeedbackKey;
  bool _purchaseFeedbackIsError = false;
  VerifiedStoreState? _lastStoreState;
  String? _lastStoreMessage;
  int? _retriedPendingVisit;
  int? _requestedCheckoutVisit;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_configuration.catalog != null) {
      _catalog = _configuration.catalog;
    } else if (_configuration.store != null) {
      _catalog = VerifiedStoreCatalogAdapter(_configuration.store!);
    } else if (_configuration.connectToDeviceStore) {
      _ownedStore = ref.read(appSubscriptionPurchaseProvider);
      final boost = ref.read(appBoostPurchaseProvider);
      boost.addListener(_onBoostChanged);
      _sharedBoost = boost;
      _catalog = VerifiedStoreCatalogAdapter(
        _ownedStore!,
        loadBoostCatalog: boost.initialize,
        boostProduct: () => boost.product,
        boostCheckout: (offer) async {
          await _sharedBoost!.initialize();
          await _sharedBoost!.purchaseBoost(
            expectedPrice: offer.localizedPrice,
            expectedCurrency: offer.currencyCode,
            expectedOfferToken: offer.purchaseOfferToken,
          );
        },
      );
    } else {
      _catalog = null;
    }
    (_configuration.store ?? _ownedStore)?.addListener(_onStoreChanged);
    _seedPendingPurchaseFeedback();
    _load();
  }

  void _seedPendingPurchaseFeedback() {
    final store = _configuration.store ?? _ownedStore;
    if (store != null &&
        (store.state == VerifiedStoreState.purchasePending ||
            const {
              'restore_timeout',
              'purchase_status_unknown',
              'verification_failed',
              'restore_verification_failed',
              'market_plan_mismatch',
              'store_finish_pending',
              'purchase_owned_by_another_account',
            }.contains(store.messageCode))) {
      final feedback = _purchaseFeedbackFor(store);
      _purchaseFeedbackKey = feedback.$1;
      _purchaseFeedbackIsError = feedback.$2;
    }
    final boost = _sharedBoost;
    if (boost != null &&
        (boost.state == AiBoostPurchaseState.pending ||
            const {
              'purchase_status_unknown',
              'verification_failed',
              'store_finish_pending',
              'license_unlicensed',
              'play_license_recovered_pending',
            }.contains(boost.errorCode)) &&
        store?.messageCode != 'purchase_owned_by_another_account') {
      _onBoostChanged();
    }
    // Catalog initialization may intentionally emit no event for an existing
    // unresolved operation. Seed only actionable pending verification here;
    // historical reconciliation errors must not accuse a fresh Free visitor
    // of making a failed purchase merely by reopening Plans.
  }

  void _onBoostChanged() {
    if (!mounted || _sharedBoost == null) return;
    final boost = _sharedBoost!;
    if (!boost.hasUserInitiatedFeedback &&
        boost.errorCode != 'purchase_inactive' &&
        boost.errorCode != 'license_unlicensed' &&
        boost.errorCode != 'play_license_recovered_pending' &&
        !(boost.errorCode == 'store_finish_pending' &&
            boost.lastDelivery?.active == false)) {
      return;
    }
    setState(() {
      _purchaseFeedbackKey = switch (boost.presentationErrorCode) {
        'purchase_cancelled' => null,
        'purchase_status_unknown' => 'purchase_confirmation_pending',
        'license_unlicensed' => 'license_unlicensed',
        'play_license_recovered' => 'play_license_recovered',
        'play_license_recovered_pending' => 'play_license_recovered_pending',
        'play_readiness_unavailable' => 'play_readiness_unavailable',
        'verification_failed' => 'purchase_verification_unavailable',
        'store_catalog_changed' => 'purchase_catalog_changed',
        'purchase_inactive' => 'purchase_inactive',
        'store_finish_pending' =>
          boost.lastDelivery?.active == false
              ? 'purchase_inactive'
              : 'purchase_verified',
        _ => switch (boost.state) {
          AiBoostPurchaseState.pending => 'purchase_in_progress',
          AiBoostPurchaseState.verified => 'purchase_verified',
          AiBoostPurchaseState.failed => 'purchase_error',
          _ => null,
        },
      };
      _purchaseFeedbackIsError =
          _purchaseFeedbackKey == 'purchase_error' ||
          boost.errorCode == 'verification_failed';
    });
    if (boost.errorCode == 'store_catalog_changed' && !_loadInFlight) {
      unawaited(_load());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_offers.isEmpty) {
      unawaited(_load());
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !_purchaseInProgress &&
        !_restoring) {
      // Returning from Apple account settings can change availability and
      // introductory eligibility even when the old prices are still visible.
      unawaited(_load(refreshDeviceStore: true));
    }
  }

  void _onStoreChanged() {
    final store = _configuration.store ?? _ownedStore;
    if (store == null || !mounted) return;
    final verifiedTransition =
        store.state == VerifiedStoreState.verified &&
        _lastStoreState != VerifiedStoreState.verified;
    final settledRestore =
        const {
          'no_restorable_purchases',
          'restore_expired',
          'restore_inactive',
        }.contains(store.messageCode) &&
        _lastStoreMessage != store.messageCode;
    // An authentic inactive receipt is settled without a paid grant. Refresh
    // mounted surfaces immediately, not only after an active purchase. Empty
    // store history also uses this message: it triggers a read, never a local
    // revocation of an independently verified account entitlement.
    if (_configuration.store != null &&
        (verifiedTransition || settledRestore)) {
      ref.invalidate(verifiedSubscriptionStateProvider);
      ref.invalidate(aiCoachCreditAccessProvider);
      ref
          .read(aiCoachUsageRefreshProvider.notifier)
          .requestAuthoritativeReload();
    }
    _lastStoreState = store.state;
    _lastStoreMessage = store.messageCode;
    _syncOwnershipConflict(store);
    if (store.messageCode == 'reconciliation_pending' ||
        store.messageCode == 'reconciliation_verification_failed') {
      // Do not replace an explicit operation's existing feedback, and do not
      // manufacture new feedback from a passive transaction replay.
      setState(() {});
      return;
    }
    final feedback = _purchaseFeedbackFor(store);
    setState(() {
      _purchaseFeedbackKey = feedback.$1;
      _purchaseFeedbackIsError = feedback.$2;
    });
  }

  void _syncOwnershipConflict(VerifiedStorePurchaseService store) {
    PurchaseOwnershipConflictStore conflict;
    try {
      conflict = ref.read(purchaseOwnershipConflictStoreProvider);
    } on StateError {
      // Isolated previews may intentionally render without ProviderScope.
      return;
    }
    if (store.messageCode == 'purchase_owned_by_another_account') {
      conflict.recordConflict(store.ownershipConflictProductId);
    } else if (const {
      'subscription_verified',
      'ai_boost_verified',
      'no_restorable_purchases',
      'restore_expired',
      'restore_inactive',
    }.contains(store.messageCode)) {
      conflict.clearAfterVerifiedOwnership(store.lastVerifiedProductId);
    }
  }

  void _onOfferSelected(BilStoreOfferMetadata _) {
    if (!mounted ||
        !_mayClearOfferFeedback(
          restoring:
              _restoring ||
              (_configuration.store ?? _ownedStore)?.isRestoring == true,
          feedback: _purchaseFeedbackKey,
        )) {
      return;
    }
    setState(() {
      _purchaseFeedbackKey = null;
      _purchaseFeedbackIsError = false;
    });
  }

  bool get _purchaseInProgress =>
      _purchaseRequestInFlight ||
      ((_configuration.store ?? _ownedStore)?.userOperationInProgress == true &&
          (_configuration.store ?? _ownedStore)?.isRecoveringSubscription !=
              true) ||
      _sharedBoost?.userOperationInProgress == true;

  Future<void> _load({bool refreshDeviceStore = false}) async {
    if (_loadInFlight) return;
    _loadInFlight = true;
    if (mounted) setState(() => _loading = true);
    try {
      final catalog = _catalog;
      final productIds =
          _configuration.productIds ??
          StoreCatalogConfiguration.storefrontProductIds;
      if (catalog == null || productIds.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      if (refreshDeviceStore && _configuration.catalog == null) {
        final store = _configuration.store ?? _ownedStore;
        try {
          await store?.initialize().timeout(BilStoreCatalogGateway.loadTimeout);
        } on Object {
          // Query the current gateway below. Its unavailable result is still
          // retryable and the purchase service keeps its independent guards.
        }
      }
      if (!mounted) return;
      final offers = await _loadVisibleStoreOffers(catalog, productIds);
      if (mounted) {
        setState(() {
          _offers = offers;
          _loading = false;
        });
      }
    } finally {
      _loadInFlight = false;
    }
  }

  Future<void> _restorePurchases() async {
    final catalog = _catalog;
    final store = _configuration.store ?? _ownedStore;
    if (catalog == null || _restoring) return;
    if (store?.busy == true) {
      const messageKey = 'restore_blocked_busy';
      setState(() {
        _purchaseFeedbackKey = messageKey;
        _purchaseFeedbackIsError = false;
      });
      return;
    }
    setState(() {
      _restoring = true;
      _purchaseFeedbackKey = 'restore_checking';
      _purchaseFeedbackIsError = false;
    });
    String messageKey;
    try {
      final operation = catalog.restorePurchases();
      try {
        await operation.timeout(const Duration(seconds: 20));
      } on TimeoutException {
        if (store?.isRestoring != true) rethrow;
        // The page's observation deadline cannot declare a still-running
        // native restore failed. Await this same operation; the service owns
        // its existing bounded deadline, owner fences and late callbacks.
        // Never invoke restore again or start a purchase here.
        await operation;
      }
      if (store != null) _syncOwnershipConflict(store);
      messageKey = switch (store?.messageCode) {
        'subscription_verified' => 'restore_verified',
        'no_restorable_purchases' => 'restore_none',
        'restore_expired' => 'restore_expired',
        'restore_inactive' => 'restore_inactive',
        'restore_cancelled' => 'restore_cancelled',
        'restore_unconfirmed' => 'restore_unconfirmed',
        'restore_timeout' => 'restore_timeout',
        'authentication_required' => 'restore_sign_in',
        'restore_failed' => 'restore_failed',
        'purchase_status_unknown' => 'purchase_confirmation_pending',
        'market_plan_mismatch' => 'market_plan_mismatch',
        'store_finish_pending' => 'purchase_verification_unavailable',
        'purchase_owned_by_another_account' => 'restore_ownership_conflict',
        'restore_verification_failed' ||
        'verification_failed' ||
        'reconciliation_verification_failed' => 'restore_verification_failed',
        _ when store?.state == VerifiedStoreState.failed => 'restore_failed',
        _ => 'restore_unconfirmed',
      };
    } on TimeoutException {
      messageKey = 'restore_timeout';
    } catch (_) {
      messageKey = 'restore_failed';
    }
    if (!mounted) return;
    setState(() {
      _restoring = false;
      _purchaseFeedbackKey = messageKey;
      _purchaseFeedbackIsError = const {
        'restore_failed',
        'restore_timeout',
        'restore_verification_failed',
        'market_plan_mismatch',
        'restore_ownership_conflict',
      }.contains(messageKey);
    });
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
  }

  Future<void> _requestPurchase(BilStoreOfferMetadata offer) async {
    final catalog = _catalog;
    final store = _configuration.store ?? _ownedStore;
    var ownershipBlocked = false;
    var subscriptionBlocked = false;
    try {
      ownershipBlocked = ref
          .read(purchaseOwnershipConflictStoreProvider)
          .blockedFor(offer.kind);
      if (offer.kind != BilStoreProductKind.aiBoostConsumable) {
        final plan = _verifiedPlan(
          ref.read(verifiedSubscriptionAccessProvider),
        );
        subscriptionBlocked =
            plan == null ||
            plan ==
                (offer.kind == BilStoreProductKind.premiumSubscription
                    ? CommercePlan.premium
                    : CommercePlan.premiumAiCoach);
      }
    } on StateError {
      // Production is always mounted below ProviderScope. Preview-only pages
      // have no authenticated owner state to retain.
    }
    if (catalog == null ||
        ownershipBlocked ||
        subscriptionBlocked ||
        _purchaseRequestInFlight ||
        store?.busy == true) {
      return;
    }
    setState(() {
      _purchaseRequestInFlight = true;
      _purchaseFeedbackKey = 'purchase_in_progress';
      _purchaseFeedbackIsError = false;
    });
    try {
      await catalog.requestPurchase(offer);
    } on Object {
      if (mounted) {
        setState(() {
          _purchaseFeedbackKey = 'purchase_error';
          _purchaseFeedbackIsError = true;
        });
      }
    } finally {
      if (mounted && store?.messageCode == 'store_catalog_changed') {
        await _load();
      }
      if (mounted) {
        setState(() {
          _purchaseRequestInFlight = false;
          // Injected preview/test catalogs have no native purchase stream.
          // Their completed callback must not leave a fictional pending sale.
          if (store == null && _purchaseFeedbackKey == 'purchase_in_progress') {
            _purchaseFeedbackKey = null;
          }
        });
      }
    }
  }

  void _explainBlockedPurchase(BilStoreOfferMetadata offer) {
    final store = _configuration.store ?? _ownedStore;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final copy = AppLocalizations(Localizations.localeOf(context));
    AsyncValue<SubscriptionState>? account;
    if (offer.kind != BilStoreProductKind.aiBoostConsumable) {
      try {
        account = ref.read(verifiedSubscriptionAccessProvider);
      } on StateError {
        // Isolated previews may intentionally render without ProviderScope.
      }
    }
    final unresolved = _hasUnresolvedStorePurchase(_sharedBoost, store);
    final ownershipBlocked =
        store?.ownershipConflictProductId == offer.productId;
    if (!ownershipBlocked && !unresolved && account?.isLoading == true) {
      final visit = ref.read(verifiedEntitlementOwnerVisitProvider);
      setState(() => _requestedCheckoutVisit = visit);
    }
    final marketMismatch = store?.messageCode == 'market_plan_mismatch';
    final message = ownershipBlocked
        ? BilStoreCopy.text(locale, 'purchase_owned_by_another_account')
        : marketMismatch
        ? BilStoreCopy.text(locale, 'market_plan_mismatch')
        : store?.messageCode == 'restore_timeout'
        ? BilStoreCopy.text(locale, 'restore_timeout')
        : unresolved
        ? BilStoreCopy.text(locale, 'purchase_reconciliation_failed')
        : copy.text(
            account?.isLoading == true
                ? 'Checking subscription'
                : 'Subscription check unavailable',
          );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: store?.canRecoverSubscriptionBlocker == true
              ? SnackBarAction(
                  label: BilStoreCopy.text(locale, 'continue_verification'),
                  onPressed: () =>
                      unawaited(store!.recoverSubscriptionBlocker()),
                )
              : !ownershipBlocked &&
                    !unresolved &&
                    account != null &&
                    !account.isLoading &&
                    _verifiedPlan(account) == null
              ? SnackBarAction(
                  label: copy.text('Try again'),
                  onPressed: () {
                    if (mounted) {
                      ref.invalidate(verifiedSubscriptionStateProvider);
                    }
                  },
                )
              : null,
        ),
      );
  }

  void _retrySlowRead(int generation, int visit) {
    if (_retriedPendingVisit == visit ||
        ref.read(verifiedEntitlementOwnerVisitProvider) != visit ||
        ref.read(verifiedSubscriptionReadWitnessProvider).generation !=
            generation ||
        !ref.read(verifiedSubscriptionAccessProvider).isLoading) {
      return;
    }
    // A manual recheck never enters the catalog or purchase service.
    setState(() {
      _requestedCheckoutVisit = visit;
      _retriedPendingVisit = visit;
    });
    ref.invalidate(verifiedSubscriptionStateProvider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    (_configuration.store ?? _ownedStore)?.removeListener(_onStoreChanged);
    _sharedBoost?.removeListener(_onBoostChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _buildPlansPage(context);
}
