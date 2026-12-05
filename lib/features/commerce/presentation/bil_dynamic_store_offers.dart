import '../../../shared/widgets/bil_glass_press_feedback.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import '../../../shared/widgets/bil_compact_activity_indicator.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../domain/commerce_plan.dart';
import '../domain/market_offer_policy.dart';
import '../domain/store_catalog_configuration.dart';
import '../domain/store_offer_metadata.dart';
import '../domain/store_price_comparison.dart';
import 'ai_boost_coach_artwork.dart';
import 'bil_store_copy.dart';
import 'premium_crown_emblem.dart';
import 'store_hero_backdrop.dart';

part 'bil_dynamic_store_components.dart';
part 'bil_dynamic_store_plan_components.dart';

bool _isVerifiedTrialOffer(BilStoreOfferMetadata offer) =>
    (switch (offer.kind) {
      BilStoreProductKind.premiumSubscription =>
        offer.appleIntroductoryTrialVerified &&
            switch (offer.productId) {
              StoreCatalogConfiguration.premiumMonthly =>
                offer.billingPeriodIso8601 == 'P1M',
              StoreCatalogConfiguration.premiumAnnual =>
                offer.billingPeriodIso8601 == 'P1Y',
              _ => false,
            },
      BilStoreProductKind.premiumAiCoachSubscription =>
        StoreCatalogConfiguration.isAiTrialProduct(offer.productId),
      BilStoreProductKind.aiBoostConsumable => false,
    }) &&
    offer.trialEligible == true &&
    offer.priceMicros > 0 &&
    offer.localizedPrice.trim().isNotEmpty &&
    const {'P1W', 'P7D'}.contains(offer.trialPeriodIso8601) &&
    const {'P1M', 'P1Y'}.contains(offer.billingPeriodIso8601);

String _trialRenewal(String locale, BilStoreOfferMetadata offer) =>
    BilStoreCopy.text(
      locale,
      offer.billingPeriodIso8601 == 'P1M'
          ? 'trial_renews_monthly'
          : 'trial_renews_annually',
    ).replaceAll('{price}', offer.localizedPrice);

/// Store-driven offers. Prices and promotions always come from the device
/// store; this surface never grants entitlement locally.
class BilDynamicStoreOffers extends StatefulWidget {
  const BilDynamicStoreOffers({
    required this.locale,
    required this.offers,
    required this.onPurchaseRequested,
    required this.onRestore,
    required this.onManage,
    this.onOfferSelected,
    this.onBlockedPurchaseRequested,
    this.refreshingKnownFree = false,
    this.onRetry,
    this.onTerms,
    this.onPrivacy,
    this.loading = false,
    this.purchaseInProgress = false,
    this.restoreInProgress = false,
    this.restoreUnavailableMessage,
    this.purchaseEnabled = true,
    this.purchaseAllowedForKind,
    this.onContinueVerification,
    this.continueVerificationLabel,
    this.blockedPurchaseKinds = const <BilStoreProductKind>{},
    this.blockedPurchaseMessage,
    this.purchaseStatusMessage,
    this.purchaseStatusIsError = false,
    this.currentPlan = CommercePlan.free,
    this.membershipSummary,
    this.initialFocus,
    this.initialSelectedProductId,
    super.key,
  });

  final String locale;
  final List<BilStoreOfferMetadata> offers;
  final ValueChanged<BilStoreOfferMetadata> onPurchaseRequested;
  final VoidCallback? onRestore;
  final VoidCallback? onManage;

  /// Called after a member chooses a different store offer. The owning page
  /// can clear transient feedback from the previous attempt without changing
  /// the verified store outcome or re-enabling an unverified transaction.
  final ValueChanged<BilStoreOfferMetadata>? onOfferSelected;

  /// Explains an unavailable checkout on an explicit tap; never bills.
  final ValueChanged<BilStoreOfferMetadata>? onBlockedPurchaseRequested;
  final bool refreshingKnownFree;
  final VoidCallback? onRetry;
  final VoidCallback? onTerms;
  final VoidCallback? onPrivacy;
  final bool loading;
  final bool purchaseInProgress;
  final bool restoreInProgress;
  final String? restoreUnavailableMessage;

  /// The verified store service owns this gate. The display surface never
  /// guesses that a stale product can be purchased.
  final bool purchaseEnabled;
  final bool Function(BilStoreProductKind)? purchaseAllowedForKind;
  final VoidCallback? onContinueVerification;
  final String? continueVerificationLabel;
  final Set<BilStoreProductKind> blockedPurchaseKinds;
  final String? blockedPurchaseMessage;

  /// Plain-language feedback from the verified purchase boundary. This is
  /// deliberately separate from entitlement state: a local callback grants
  /// no access until the server verifies the receipt.
  final String? purchaseStatusMessage;
  final bool purchaseStatusIsError;

  /// Null means that account access is still unverified, never verified Free.
  final CommercePlan? currentPlan;

  /// Summary of the account's verified paid access, independent of pricing.
  final Widget? membershipSummary;
  final String? initialFocus;

  /// Presentation hint from the current owner's active verified store proof.
  /// This never authorizes checkout or changes the store offer metadata.
  final String? initialSelectedProductId;

  @override
  State<BilDynamicStoreOffers> createState() => _BilDynamicStoreOffersState();
}

class _BilDynamicStoreOffersState extends State<BilDynamicStoreOffers> {
  BilStoreOfferMetadata? _selectedOffer;
  bool _hasUserSelection = false;

  String _copy(String key) => BilStoreCopy.text(widget.locale, key);

  @override
  void initState() {
    super.initState();
    _selectedOffer = _preferredOffer(widget.offers);
  }

  @override
  void didUpdateWidget(covariant BilDynamicStoreOffers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFocus != widget.initialFocus) {
      _hasUserSelection = false;
      _selectedOffer = _preferredOffer(widget.offers);
      return;
    }
    final available = MarketOfferPolicy.visibleOffers(widget.offers);
    if (!_hasUserSelection &&
        widget.initialSelectedProductId != null &&
        oldWidget.initialSelectedProductId != widget.initialSelectedProductId) {
      _selectedOffer = _preferredOffer(available);
      return;
    }
    final selectedIndex = available.indexWhere(
      (offer) => _offerIdentity(offer) == _offerIdentity(_selectedOffer),
    );
    // Preserve the selected product, but replace its stale price/terms/token
    // snapshot with the actual refreshed offer shown by the card and CTA.
    _selectedOffer = selectedIndex < 0
        ? _preferredOffer(available)
        : available[selectedIndex];
  }

  BilStoreOfferMetadata? _preferredOffer(List<BilStoreOfferMetadata> source) {
    final visible = MarketOfferPolicy.visibleOffers(source);
    if (widget.initialFocus == 'boost') {
      for (final offer in visible) {
        if (offer.kind == BilStoreProductKind.aiBoostConsumable) return offer;
      }
      // A Boost deep link must never fall through to a subscription purchase.
      return null;
    }
    if (widget.initialFocus == 'ai-coach') {
      final coachOffers = visible
          .where(
            (offer) =>
                offer.kind == BilStoreProductKind.premiumAiCoachSubscription,
          )
          .toList(growable: false);
      for (final offer in coachOffers) {
        if (offer.productId == widget.initialSelectedProductId) return offer;
      }
      if (coachOffers.isNotEmpty) return coachOffers.first;
      // The AI Coach subscription CTA is exact. If that product is unavailable
      // in the current storefront, do not silently select ordinary Premium.
      return null;
    }
    final subscriptions = visible
        .where((offer) => offer.kind != BilStoreProductKind.aiBoostConsumable)
        .toList(growable: false);
    for (final offer in subscriptions) {
      if (offer.productId == widget.initialSelectedProductId) return offer;
    }
    for (final offer in subscriptions) {
      if (offer.billingPeriodIso8601 == 'P1Y') return offer;
    }
    if (subscriptions.isNotEmpty) return subscriptions.first;
    return visible.isEmpty ? null : visible.first;
  }

  String _offerIdentity(BilStoreOfferMetadata? offer) =>
      '${offer?.productId ?? ''}|${offer?.offerId ?? ''}|${offer?.basePlanId ?? ''}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final grouped = <BilStoreProductKind, List<BilStoreOfferMetadata>>{};
    final visibleOffers = MarketOfferPolicy.visibleOffers(widget.offers);
    for (final offer in visibleOffers) {
      grouped.putIfAbsent(offer.kind, () => []).add(offer);
    }
    final target = MarketOfferPolicy.targetPlanForKinds(
      visibleOffers.map((offer) => offer.kind),
    );
    // Unknown or unconfigured storefronts fail closed to the token model.
    // Premium AI Coach appears only when the store explicitly returns it for
    // an eligible profitable market.
    final kinds = target == null
        ? const <BilStoreProductKind>[
            BilStoreProductKind.premiumSubscription,
            BilStoreProductKind.aiBoostConsumable,
          ]
        : <BilStoreProductKind>[
            if (target == CommercePlan.premium)
              BilStoreProductKind.premiumSubscription
            else
              BilStoreProductKind.premiumAiCoachSubscription,
            BilStoreProductKind.aiBoostConsumable,
          ];

    final selectedOffer = _selectedOffer;
    final showTrialForSelection =
        selectedOffer != null &&
        _canShowTrial(selectedOffer.kind) &&
        _isVerifiedTrialOffer(selectedOffer);
    final hiddenApplePremiumTrial =
        selectedOffer?.kind == BilStoreProductKind.premiumSubscription &&
        selectedOffer?.appleIntroductoryTrialVerified == true &&
        !showTrialForSelection;
    final selectedOwnershipBlocked =
        selectedOffer != null &&
        widget.blockedPurchaseKinds.contains(selectedOffer.kind);
    final controlsLocked =
        widget.loading || widget.purchaseInProgress || widget.restoreInProgress;
    final selectedIsSubscription =
        selectedOffer != null &&
        selectedOffer.kind != BilStoreProductKind.aiBoostConsumable;
    final selectedIsCurrent =
        selectedOffer != null && _isCurrent(selectedOffer.kind);
    final subscriptionPurchaseAllowed =
        !selectedIsSubscription ||
        (widget.currentPlan != null && !selectedIsCurrent);
    final knownMember =
        widget.currentPlan != null && widget.currentPlan != CommercePlan.free;
    final operationStatus = switch ((
      widget.restoreInProgress,
      widget.purchaseInProgress,
      widget.loading && !knownMember,
    )) {
      (true, _, _) => 'restore_checking',
      (_, true, _) => 'purchase_in_progress',
      (_, _, true) => 'store_loading',
      _ => null,
    };
    final feedbackMessage =
        widget.purchaseStatusMessage ??
        (selectedOwnershipBlocked
            ? widget.blockedPurchaseMessage
            : operationStatus == null
            ? null
            : _copy(operationStatus));
    final statusMessage = feedbackMessage == widget.restoreUnavailableMessage
        ? null
        : feedbackMessage;
    final statusIsError =
        selectedOwnershipBlocked || widget.purchaseStatusIsError;
    // An existing account grant is access without another store purchase.
    // Pending store operations keep their feedback, but cannot start checkout.
    final showPurchaseBar =
        !selectedIsCurrent &&
        (subscriptionPurchaseAllowed ||
            controlsLocked ||
            selectedOwnershipBlocked ||
            widget.purchaseStatusMessage != null);
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            key: const ValueKey('store-offers-background'),
            decoration: BoxDecoration(
              color: dark ? scheme.surface : Colors.white,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const StoreHeroBackdrop(),
                ColoredBox(
                  color: (dark ? scheme.surface : Colors.white).withValues(
                    alpha: .34,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              38,
              20,
              selectedOffer == null || !showPurchaseBar
                  ? 36
                  : 126 +
                        (MediaQuery.textScalerOf(context).scale(32) - 32).clamp(
                          0.0,
                          double.infinity,
                        ) +
                        (showTrialForSelection
                            ? MediaQuery.textScalerOf(context).scale(56)
                            : 0),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.membershipSummary case final summary?) ...[
                      summary,
                      const SizedBox(height: 16),
                    ],
                    _StoreHero(title: _copy('premium_store_title')),
                    const SizedBox(height: 16),
                    for (final kind in kinds) ...[
                      _StoreTierCard(
                        kind: kind,
                        title: _copy(switch (kind) {
                          BilStoreProductKind.premiumSubscription => 'premium',
                          BilStoreProductKind.premiumAiCoachSubscription =>
                            'premium_ai_coach',
                          BilStoreProductKind.aiBoostConsumable => 'ai_boost',
                        }),
                        detail: _copy(switch (kind) {
                          BilStoreProductKind.premiumSubscription =>
                            'premium_detail',
                          BilStoreProductKind.premiumAiCoachSubscription =>
                            'premium_ai_detail',
                          BilStoreProductKind.aiBoostConsumable =>
                            'boost_detail',
                        }),
                        eyebrow: kind == BilStoreProductKind.aiBoostConsumable
                            ? _copy('boost_eyebrow')
                            : null,
                        benefits: _benefitKeys(
                          kind,
                          grouped[kind] ?? const [],
                        ).map(_copy).toList(growable: false),
                        currentLabel: _isCurrent(kind)
                            ? _copy('current_plan')
                            : null,
                        offers: grouped[kind] ?? const [],
                        loadingLabel: _copy('store_loading'),
                        unavailableLabel: _copy('store_unavailable'),
                        monthlyLabel: _copy('monthly'),
                        annualLabel: _copy('annual'),
                        locale: widget.locale,
                        billedMonthlyLabel: _copy('billed_monthly'),
                        billedAnnuallyLabel: _copy('billed_annually'),
                        twelveMonthlyPaymentsLabel: _copy(
                          'twelve_monthly_payments',
                        ),
                        monthlyEquivalentLabel: _copy('monthly_equivalent'),
                        perMonthLabel: _copy('per_month'),
                        saveLabel: _copy('save'),
                        showTrial: _canShowTrial(kind),
                        sevenDayTrialLabel: _copy('trial_7_days'),
                        viewAllFeaturesLabel: _copy('view_all_features'),
                        showFewerFeaturesLabel: _copy('show_fewer_features'),
                        loading: widget.loading,
                        interactionLocked: controlsLocked,
                        selectedOfferIdentity: _offerIdentity(selectedOffer),
                        onOfferSelected: (offer) {
                          setState(() {
                            _selectedOffer = offer;
                            _hasUserSelection = true;
                          });
                          widget.onOfferSelected?.call(offer);
                        },
                        onRetry: widget.onRetry,
                      ),
                      if (kind == BilStoreProductKind.aiBoostConsumable) ...[
                        const SizedBox(height: 8),
                        Material(
                          color: dark
                              ? scheme.surfaceContainerLow
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              _copy('ai_benefit_vision'),
                              key: const Key('store-boost-vision-disclosure'),
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                    ],
                    _FreeTierCard(
                      label: _copy('free'),
                      benefits: [
                        for (var index = 1; index <= 5; index++)
                          _copy('free_benefit_$index'),
                        _copy('premium_benefit_community'),
                        _copy('premium_benefit_messages'),
                      ],
                      currentLabel: widget.currentPlan == CommercePlan.free
                          ? _copy('current_plan')
                          : null,
                    ),
                    const SizedBox(height: 18),
                    Material(
                      color: dark ? scheme.surfaceContainerLow : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if ((!showPurchaseBar || selectedOffer == null) &&
                                statusMessage != null) ...[
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  statusMessage,
                                  key: const ValueKey('store-purchase-status'),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: statusIsError
                                            ? scheme.error
                                            : scheme.onSurface,
                                      ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            OutlinedButton.icon(
                              onPressed:
                                  widget.restoreInProgress ||
                                      widget.restoreUnavailableMessage != null
                                  ? null
                                  : widget.onRestore,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                                foregroundColor: dark
                                    ? scheme.onSurface
                                    : const Color(0xFF343434),
                                side: BorderSide(
                                  color: dark
                                      ? scheme.outlineVariant
                                      : const Color(0xFFE0E0E5),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              icon: const Icon(Icons.restore_rounded, size: 19),
                              label: Text(
                                _copy(
                                  widget.restoreInProgress
                                      ? 'restore_checking'
                                      : 'restore',
                                ),
                              ),
                            ),
                            if (widget.restoreUnavailableMessage != null)
                              Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  16,
                                  8,
                                  16,
                                  0,
                                ),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    widget.restoreUnavailableMessage!,
                                    key: const Key('store-restore-unavailable'),
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              ),
                            if (widget.onContinueVerification != null)
                              TextButton.icon(
                                key: const Key('store-continue-verification'),
                                onPressed: widget.onContinueVerification,
                                icon: const BilNavigationFeedback(
                                  child: Icon(Icons.refresh_rounded),
                                ),
                                label: Text(
                                  widget.continueVerificationLabel ??
                                      _copy('continue_verification'),
                                ),
                              ),
                            if (widget.onManage != null)
                              TextButton(
                                onPressed: widget.onManage,
                                style: TextButton.styleFrom(
                                  foregroundColor: dark
                                      ? scheme.onSurfaceVariant
                                      : const Color(0xFF66666F),
                                ),
                                child: Text(_copy('manage')),
                              ),
                            if (widget.onTerms != null ||
                                widget.onPrivacy != null)
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  if (widget.onTerms != null)
                                    TextButton(
                                      key: const Key('store-terms-link'),
                                      onPressed: widget.onTerms,
                                      child: Text(_copy('legal_terms')),
                                    ),
                                  if (widget.onPrivacy != null)
                                    TextButton(
                                      key: const Key('store-privacy-link'),
                                      onPressed: widget.onPrivacy,
                                      child: Text(_copy('legal_privacy')),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (selectedOffer != null && showPurchaseBar)
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: _StickyPurchaseBar(
              label: _copy(
                showTrialForSelection ? 'start_7_day_trial' : 'continue',
              ),
              trialRenewal: showTrialForSelection
                  ? _trialRenewal(widget.locale, selectedOffer)
                  : null,
              price: selectedOffer.localizedPrice,
              loading: controlsLocked,
              refreshingKnownFree:
                  widget.refreshingKnownFree &&
                  selectedIsSubscription &&
                  !selectedOwnershipBlocked,
              enabled:
                  (widget.purchaseAllowedForKind?.call(selectedOffer.kind) ??
                      widget.purchaseEnabled) &&
                  !selectedOwnershipBlocked &&
                  subscriptionPurchaseAllowed &&
                  !hiddenApplePremiumTrial,
              statusMessage: statusMessage,
              statusIsError: statusIsError,
              onPressed: () => widget.onPurchaseRequested(selectedOffer),
              onBlockedTap:
                  selectedOwnershipBlocked ||
                      !subscriptionPurchaseAllowed ||
                      widget.onBlockedPurchaseRequested == null
                  ? null
                  : () => widget.onBlockedPurchaseRequested!(selectedOffer),
              blockedActionLabel: _copy('continue_verification'),
            ),
          ),
      ],
    );
  }

  bool _isCurrent(BilStoreProductKind kind) => switch (kind) {
    BilStoreProductKind.premiumSubscription =>
      widget.currentPlan == CommercePlan.premium,
    BilStoreProductKind.premiumAiCoachSubscription =>
      widget.currentPlan == CommercePlan.premiumAiCoach,
    BilStoreProductKind.aiBoostConsumable => false,
  };

  static const _premiumPaidBenefitKeys = <String>[
    'premium_benefit_2',
    'premium_benefit_barcode',
    'premium_benefit_dashboard',
    'premium_benefit_recipes',
    'premium_benefit_workouts',
    'premium_benefit_strength_plans',
    'premium_benefit_3',
    'premium_benefit_meal_plan',
    'premium_benefit_personal_plan',
    'premium_benefit_programs',
    'premium_benefit_reports',
    'premium_benefit_fasting',
    'premium_benefit_sleep',
    'premium_benefit_body',
    'premium_benefit_4',
    'premium_benefit_fitness_devices',
    'premium_benefit_5',
  ];

  static const _premiumCoreBenefitKeys = <String>[
    'premium_benefit_1',
    ..._premiumPaidBenefitKeys,
  ];

  List<String> _benefitKeys(
    BilStoreProductKind kind,
    List<BilStoreOfferMetadata> offers,
  ) => switch (kind) {
    BilStoreProductKind.premiumSubscription => [..._premiumCoreBenefitKeys],
    // The two paid tiers are sold in different storefront markets, so the AI
    // route must stand on its own: one inheritance line names the complete
    // Premium relationship, then the concrete paid and AI benefits prove it.
    BilStoreProductKind.premiumAiCoachSubscription => [
      'ai_benefit_1',
      'ai_benefit_2',
      'ai_benefit_3',
      'ai_benefit_4',
      'ai_benefit_vision',
      ..._premiumPaidBenefitKeys,
      if (_canShowTrial(kind) && offers.any(_isVerifiedTrialOffer))
        'ai_benefit_trial',
    ],
    BilStoreProductKind.aiBoostConsumable => const [
      'boost_benefit_1',
      'boost_benefit_2',
      'boost_benefit_3',
      'boost_benefit_4',
      'boost_benefit_5',
    ],
  };

  bool _canShowTrial(BilStoreProductKind kind) {
    final currentPlan = widget.currentPlan;
    // Apple decides introductory eligibility for its account. A BIL grant for
    // another tier or a Boost recovery does not change that Apple offer.
    final accountCanUseOffer = switch (kind) {
      BilStoreProductKind.premiumSubscription =>
        currentPlan != null && !_isCurrent(kind),
      BilStoreProductKind.premiumAiCoachSubscription =>
        currentPlan == CommercePlan.free &&
            widget.onContinueVerification == null,
      BilStoreProductKind.aiBoostConsumable => false,
    };
    return accountCanUseOffer &&
        !widget.refreshingKnownFree &&
        !widget.loading &&
        !widget.purchaseInProgress &&
        !widget.restoreInProgress &&
        !widget.blockedPurchaseKinds.contains(kind) &&
        (widget.purchaseAllowedForKind?.call(kind) ?? widget.purchaseEnabled);
  }
}
