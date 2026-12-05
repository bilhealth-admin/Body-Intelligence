part of 'bil_store_plans_page.dart';

// A presentation deadline only. The original authority read can still settle.
final _plansReadDeadline = FutureProvider.autoDispose.family<bool, int>((
  ref,
  _,
) {
  final elapsed = Completer<bool>();
  final timer = Timer(
    const Duration(seconds: 30),
    () => elapsed.complete(true),
  );
  ref.onDispose(timer.cancel);
  return elapsed.future;
});

extension _BilStorePlansPresentation on _BilStorePlansPageState {
  String? _ownedActiveProductHint(
    VerifiedStorePurchaseService? store,
    CommercePlan? currentPlan,
  ) {
    if (store == null ||
        currentPlan == null ||
        currentPlan == CommercePlan.free ||
        store.state != VerifiedStoreState.verified ||
        store.busy ||
        store.userOperationInProgress ||
        store.verifiedInactiveAt != null) {
      return null;
    }
    final productId = store.lastVerifiedProductId;
    final binding = productId == null
        ? null
        : StoreCatalogConfiguration.bindingForProduct(productId);
    final proof = store.entitlement;
    if (binding?.plan != currentPlan ||
        proof?.plan != currentPlan ||
        proof?.grantsPaidAccess != true ||
        !const {
          'app_store',
          'google_play',
        }.contains(store.benefitStoreSource)) {
      return null;
    }
    final visit = store.captureCatalogVisit();
    try {
      final owner = ref.read(verifiedEntitlementOwnerIdProvider);
      return owner != null &&
              owner == visit.ownerId &&
              owner == store.benefitOwnerId &&
              store.isCurrentCatalogVisit(visit)
          ? productId
          : null;
    } on StateError {
      return null;
    }
  }

  (String?, bool) _purchaseFeedbackFor(VerifiedStorePurchaseService store) {
    final code = store.presentationMessageCode;
    // A background StoreKit replay is not a purchase made on this screen.
    // Keep its failure in the service (including the checkout safety block),
    // and explain it only after an explicit Restore/verification action.
    if (code == 'reconciliation_pending' ||
        code == 'reconciliation_verification_failed') {
      return (null, false);
    }
    // A verified receipt can arrive while AppStore.sync is still pending.
    // Preserve the valid benefit, but never call the Restore operation done
    // until its own lifecycle settles.
    if (store.isRecoveringSubscription ||
        (store.isRestoring && store.state != VerifiedStoreState.failed)) {
      return ('restore_checking', false);
    }
    if (!store.lastDeliveryIsUserPurchase &&
        !store.isRestoring &&
        (code == 'subscription_verified' ||
            code == 'ai_boost_verified' ||
            (code == 'store_finish_pending' &&
                store.verifiedInactiveAt == null))) {
      return (null, false);
    }
    final key = switch (code) {
      'purchase_pending' => 'purchase_awaiting_approval',
      'restore_pending' => 'restore_checking',
      'restore_cancelled' => 'restore_cancelled',
      'restore_unconfirmed' => 'restore_unconfirmed',
      'restore_timeout' => 'restore_timeout',
      'restore_expired' => 'restore_expired',
      'restore_inactive' => 'restore_inactive',
      'restore_blocked_busy' => 'restore_blocked_busy',
      'reconciliation_pending' => 'purchase_reconciliation_pending',
      // Cancelling the native sheet is an intentional choice, not an error.
      // Keep the catalog actionable so another term can be selected at once.
      'purchase_cancelled' => null,
      'purchase_not_started' => 'purchase_error',
      'store_catalog_changed' => 'purchase_catalog_changed',
      'store_catalog_refresh_failed' => 'purchase_error',
      'purchase_unavailable' || 'authentication_required' => 'purchase_error',
      'purchase_status_unknown' => 'purchase_confirmation_pending',
      'license_unlicensed' => 'license_unlicensed',
      'play_license_recovered' => 'play_license_recovered',
      'play_readiness_unavailable' => 'play_readiness_unavailable',
      'verification_failed' => 'purchase_verification_unavailable',
      'store_finish_pending' =>
        store.verifiedInactiveAt != null
            ? 'purchase_inactive'
            : 'purchase_verified',
      'restore_verification_failed' => 'restore_verification_failed',
      'market_plan_mismatch' => 'market_plan_mismatch',
      'purchase_owned_by_another_account' =>
        'purchase_owned_by_another_account',
      'reconciliation_verification_failed' => 'purchase_reconciliation_failed',
      'purchase_failed' || 'store_stream_failed' => 'purchase_error',
      'subscription_verified' || 'ai_boost_verified' => 'purchase_verified',
      _ => switch (store.state) {
        VerifiedStoreState.purchasePending => 'purchase_in_progress',
        VerifiedStoreState.cancelled => null,
        VerifiedStoreState.failed => 'purchase_error',
        _ => null,
      },
    };
    final isError =
        const {
          'purchase_error',
          'purchase_owned_by_another_account',
          'restore_timeout',
          'restore_verification_failed',
          'market_plan_mismatch',
          'purchase_reconciliation_failed',
        }.contains(key) ||
        code == 'verification_failed';
    return (key, isError);
  }

  String _purchaseFeedbackText(String locale, String key) {
    final text = BilStoreCopy.text(
      locale,
      key == 'restore_ownership_conflict'
          ? 'purchase_owned_by_another_account'
          : key,
    );
    final code = key == 'restore_failed'
        ? (_configuration.store ?? _ownedStore)?.restoreSupportCode
        : null;
    return code == null ? text : '$text ($code)';
  }

  void _leavePlans() =>
      context.canPop() ? context.pop() : context.go('/dashboard');

  Widget _slowAccessStatus(int generation, int visit) {
    final copy = AppLocalizations(Localizations.localeOf(context));
    return ListTile(
      title: Text(copy.text('Subscription check unavailable')),
      trailing: _retriedPendingVisit == visit
          ? null
          : TextButton(
              key: const Key('store-slow-access-retry'),
              onPressed: () => _retrySlowRead(generation, visit),
              child: Text(copy.text('Try again')),
            ),
    );
  }

  Widget _accountAccessStatus() {
    final copy = AppLocalizations(Localizations.localeOf(context));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            copy.text('Subscription check unavailable'),
            key: const Key('store-account-access-status'),
          ),
          TextButton.icon(
            key: const Key('store-account-access-retry'),
            onPressed: () => ref.invalidate(verifiedSubscriptionStateProvider),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(copy.text('Try again')),
          ),
        ],
      ),
    );
  }

  Widget _membershipSummary(
    String locale,
    SubscriptionState state, {
    VoidCallback? onManage,
  }) {
    final copy = AppLocalizations(Localizations.localeOf(context));
    final planLabel = BilStoreCopy.text(
      locale,
      state.plan == CommercePlan.premiumAiCoach
          ? 'premium_ai_coach'
          : 'premium',
    );
    final status = switch (state.lifecycle) {
      SubscriptionLifecycle.trial => BilStoreCopy.text(locale, 'trial'),
      SubscriptionLifecycle.cancelled => BilStoreCopy.membershipStatus(
        locale,
        inGrace: false,
      ),
      SubscriptionLifecycle.gracePeriod => BilStoreCopy.membershipStatus(
        locale,
        inGrace: true,
      ),
      _ => copy.text('Active'),
    };
    final periodStart =
        (state.lifecycle == SubscriptionLifecycle.gracePeriod
                ? state.currentPeriodEndsAt
                : state.startedAt)
            ?.toLocal();
    final periodEnd = verifiedSubscriptionBoundary(state)?.toLocal();
    final dates = MaterialLocalizations.of(context);
    const benefitKeys = {
      CommerceEntitlement.adFree: 'premium_benefit_2',
      CommerceEntitlement.advancedAnalytics: 'premium_benefit_dashboard',
      CommerceEntitlement.mealPlanning: 'premium_benefit_3',
      CommerceEntitlement.connectedHealth: 'premium_benefit_4',
      CommerceEntitlement.advancedIntelligence: 'premium_benefit_reports',
    };

    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      key: const Key('store-membership-summary'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0x65B9E8FF)),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: dark
              ? const [Color(0xFF104C79), Color(0xFF081C3B)]
              : const [Color(0xFF0D5F95), Color(0xFF10274A)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33031D3C),
            blurRadius: 18,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              '${BilStoreCopy.text(locale, 'current_plan')}: $planLabel',
              key: const Key('store-current-plan-status'),
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            status,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: const Color(0xFFE3F4FF),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('store-current-plan-continue'),
            onPressed: _leavePlans,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF103D65),
              minimumSize: const Size.fromHeight(48),
            ),
            icon: const Icon(Icons.check_circle_outline_rounded),
            label: Text(BilStoreCopy.text(locale, 'continue')),
          ),
          if (periodStart != null &&
              periodEnd != null &&
              periodEnd.isAfter(periodStart)) ...[
            const SizedBox(height: 8),
            Text(
              copy.text('Current period'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: const Color(0xFFE3F4FF),
              ),
            ),
            Text(
              '\u2068${dates.formatMediumDate(periodStart)}\u2069 – '
              '\u2068${dates.formatMediumDate(periodEnd)}\u2069',
              key: const Key('store-current-plan-period'),
              style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white),
            ),
          ],
          if (onManage != null)
            TextButton.icon(
              key: const Key('store-current-plan-manage'),
              onPressed: onManage,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.settings_outlined),
              label: Text(
                BilStoreCopy.text(locale, 'manage'),
                textAlign: TextAlign.center,
              ),
            ),
          for (final entry in benefitKeys.entries)
            if (state.grants(entry.key))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_rounded,
                      color: Color(0xFF9FDBFF),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        BilStoreCopy.text(locale, entry.value),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _openLegalLink(String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
    try {
      final opened =
          await (_configuration.openLegalUrl?.call(uri) ??
              launchUrl(uri, mode: LaunchMode.externalApplication));
      if (opened || !mounted) return;
    } on Object {
      if (!mounted) return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          BilStoreCopy.text(
            Localizations.localeOf(context).toLanguageTag(),
            'purchase_error',
          ),
        ),
      ),
    );
  }
}
