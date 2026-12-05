part of 'bil_store_plans_page.dart';

extension _BilStorePlansRender on _BilStorePlansPageState {
  Widget _buildPlansPage(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final scheme = Theme.of(context).colorScheme;
    final pageBackground = scheme.brightness == Brightness.dark
        ? scheme.surface
        : Colors.white;
    final pageForeground = scheme.brightness == Brightness.dark
        ? scheme.onSurface
        : const Color(0xFF171717);
    // Only a completed server decision may name a current plan. Catalog
    // readiness says nothing about the signed-in account's existing access.
    AsyncValue<SubscriptionState>? accountAccess;
    CommercePlan? currentPlan;
    CommercePlan? authoritativePlan;
    var refreshingKnownFree = false;
    (int, int)? slowRead;
    try {
      final access = ref.watch(verifiedSubscriptionPresentationProvider);
      accountAccess = access;
      currentPlan = _verifiedPlan(access);
      final authority = ref.watch(verifiedSubscriptionAccessProvider);
      authoritativePlan = _verifiedPlan(authority);
      refreshingKnownFree =
          currentPlan == CommercePlan.free && authority.isLoading;
      if (!authority.isLoading) {
        _retriedPendingVisit = null;
        _requestedCheckoutVisit = null;
      } else if ((currentPlan == null || currentPlan == CommercePlan.free) &&
          ref.watch(verifiedEntitlementOwnerIdProvider) != null) {
        final generation = ref
            .read(verifiedSubscriptionReadWitnessProvider)
            .generation;
        final visit = ref.watch(verifiedEntitlementOwnerVisitProvider);
        final overdue = ref.watch(_plansReadDeadline(generation)).asData?.value;
        if (overdue == true && _requestedCheckoutVisit == visit) {
          slowRead = (generation, visit);
        }
      }
    } on StateError {
      // Standalone previews have no account authority or native checkout.
      currentPlan = CommercePlan.free;
      authoritativePlan = CommercePlan.free;
    }
    final membership = currentPlan != null && currentPlan != CommercePlan.free
        ? accountAccess?.asData?.value
        : null;
    final manageSubscription = _catalog?.openManageSubscriptions;
    final managesCurrentMembership =
        manageSubscription != null &&
        switch (membership?.provider) {
          SubscriptionProvider.apple =>
            defaultTargetPlatform == TargetPlatform.iOS,
          SubscriptionProvider.google =>
            defaultTargetPlatform == TargetPlatform.android,
          _ => false,
        };
    final store = _configuration.store ?? _ownedStore;
    PurchaseOwnershipConflictStore? ownershipConflict;
    try {
      ownershipConflict = ref.watch(purchaseOwnershipConflictStoreProvider);
    } on StateError {
      ownershipConflict = null;
    }
    final blockedPurchaseKinds =
        ownershipConflict?.blockedKinds ?? const <BilStoreProductKind>{};
    final recoverablePreviousTransaction =
        store?.canRecoverSubscriptionBlocker == true;
    final purchaseFeedbackKey =
        _purchaseFeedbackKey == 'purchase_owned_by_another_account'
        ? null
        : _purchaseFeedbackKey ??
              (recoverablePreviousTransaction
                  ? 'purchase_reconciliation_failed'
                  : null);
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(
        backgroundColor: pageBackground,
        foregroundColor: pageForeground,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: _leavePlans,
          icon: const Icon(Icons.close_rounded),
        ),
        centerTitle: true,
        title: Text(
          BilStoreCopy.text(locale, 'plans'),
          style: bilPageHeadingStyle(context, color: pageForeground),
        ),
      ),
      body: Column(
        children: [
          if (slowRead != null)
            _slowAccessStatus(slowRead.$1, slowRead.$2)
          else if (accountAccess?.isLoading == true &&
              currentPlan == null &&
              ref.watch(verifiedEntitlementOwnerIdProvider) != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const Key('store-request-account-refresh'),
                onPressed:
                    _retriedPendingVisit ==
                        ref.watch(verifiedEntitlementOwnerVisitProvider)
                    ? null
                    : () => _retrySlowRead(
                        ref
                            .read(verifiedSubscriptionReadWitnessProvider)
                            .generation,
                        ref.read(verifiedEntitlementOwnerVisitProvider),
                      ),
                child: Text(
                  AppLocalizations(
                    Localizations.localeOf(context),
                  ).text('Refresh access'),
                ),
              ),
            )
          else if (accountAccess != null &&
              currentPlan == null &&
              !accountAccess.isLoading)
            _accountAccessStatus(),
          Expanded(
            child: BilDynamicStoreOffers(
              locale: locale,
              offers: _offers,
              loading: _loading,
              purchaseInProgress: _purchaseInProgress,
              restoreInProgress:
                  _restoring ||
                  store?.isRestoring == true ||
                  store?.isRecoveringSubscription == true,
              restoreUnavailableMessage:
                  store?.busy == true &&
                      !_restoring &&
                      store?.isRestoring != true &&
                      store?.isRecoveringSubscription != true
                  ? BilStoreCopy.text(locale, 'restore_blocked_busy')
                  : null,
              refreshingKnownFree:
                  refreshingKnownFree && (store?.canStartPurchase ?? true),
              purchaseEnabled:
                  authoritativePlan != null &&
                  (store?.canStartPurchase ?? true),
              purchaseAllowedForKind: (kind) =>
                  kind == BilStoreProductKind.aiBoostConsumable &&
                      _sharedBoost != null
                  ? _sharedBoost!.canPurchase
                  : (kind == BilStoreProductKind.aiBoostConsumable ||
                            authoritativePlan != null) &&
                        (store?.canStartPurchase ?? true),
              onContinueVerification:
                  (_sharedBoost?.canRecoverPlayLicense == true ||
                      _sharedBoost?.canRetry == true ||
                      recoverablePreviousTransaction ||
                      store?.canContinueVerification == true)
                  ? () async {
                      if (_sharedBoost?.canRecoverPlayLicense == true) {
                        await _sharedBoost!.recoverPlayLicense();
                      } else if (_sharedBoost?.canRetry == true) {
                        await _sharedBoost!.retryPendingTransaction();
                      } else if (store?.canRecoverSubscriptionBlocker == true) {
                        await store!.recoverSubscriptionBlocker();
                      } else {
                        await store!.continueVerification();
                      }
                    }
                  : null,
              continueVerificationLabel: BilStoreCopy.text(
                locale,
                _sharedBoost?.canRecoverPlayLicense == true
                    ? 'fix_play_license'
                    : 'continue_verification',
              ),
              blockedPurchaseKinds: blockedPurchaseKinds,
              blockedPurchaseMessage: BilStoreCopy.text(
                locale,
                'purchase_owned_by_another_account',
              ),
              purchaseStatusMessage: purchaseFeedbackKey == null
                  ? null
                  : _purchaseFeedbackText(locale, purchaseFeedbackKey),
              purchaseStatusIsError:
                  blockedPurchaseKinds.isNotEmpty || _purchaseFeedbackIsError,
              currentPlan: currentPlan,
              membershipSummary: membership == null
                  ? null
                  : _membershipSummary(
                      locale,
                      membership,
                      onManage: managesCurrentMembership
                          ? manageSubscription
                          : null,
                    ),
              initialFocus: _configuration.initialFocus,
              initialSelectedProductId: _ownedActiveProductHint(
                store,
                currentPlan,
              ),
              onPurchaseRequested: _requestPurchase,
              onBlockedPurchaseRequested: _explainBlockedPurchase,
              onOfferSelected: _onOfferSelected,
              onRestore: _catalog == null ? null : _restorePurchases,
              onManage: managesCurrentMembership ? null : manageSubscription,
              onRetry: _catalog == null || _loading ? null : _load,
              onTerms: StoreCatalogConfiguration.legalLinksConfigured
                  ? () => unawaited(
                      _openLegalLink(StoreCatalogConfiguration.termsUrl),
                    )
                  : null,
              onPrivacy: StoreCatalogConfiguration.legalLinksConfigured
                  ? () => unawaited(
                      _openLegalLink(StoreCatalogConfiguration.privacyUrl),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
