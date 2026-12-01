part of 'verified_store_purchase_service.dart';

extension VerifiedStorePurchasePending on VerifiedStorePurchaseService {
  bool get canContinueVerification =>
      !_disposed &&
      !busy &&
      (hasPendingVerifiedFinish ||
          (messageCode == 'purchase_status_unknown' &&
              (defaultTargetPlatform != TargetPlatform.iOS ||
                  InAppPurchaseStoreKitPlatform.isStoreKit2Enabled)) ||
          (messageCode == 'store_finish_pending' &&
              defaultTargetPlatform != TargetPlatform.iOS));

  Future<void> continueVerification() {
    if (_disposed) return Future<void>.value();
    final running = _verifiedFinishRetry;
    if (running != null) return running;
    if (busy) return Future<void>.value();
    late final Future<void> operation;
    operation = _continueVerification().whenComplete(() {
      if (identical(_verifiedFinishRetry, operation)) {
        _verifiedFinishRetry = null;
      }
    });
    _verifiedFinishRetry = operation;
    return operation;
  }

  Future<void> _continueVerification() async {
    if (hasAndroidCheckoutFailure) {
      await _recoverUnscopedAndroidCheckout();
      return;
    }
    if (_pendingVerifiedFinishes.isEmpty) {
      final uncertain = messageCode == 'purchase_status_unknown';
      final visit = _storeVisit.capture();
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // With StoreKit 2, enumeration reads Transaction.currentEntitlements.
        // AppStore.sync and the StoreKit 1 restore path belong to explicit Restore.
        if (!uncertain || !InAppPurchaseStoreKitPlatform.isStoreKit2Enabled) {
          return;
        }
        await _restore(requestAppleSync: false);
      } else {
        await restore();
      }
      if (uncertain &&
          _storeVisit.isCurrent(visit) &&
          messageCode == 'no_restorable_purchases') {
        state = VerifiedStoreState.failed;
        messageCode = 'purchase_status_unknown';
        notifyListeners();
      }
      return;
    }
    final visit = _storeVisit.capture();
    for (final entry in _pendingVerifiedFinishes.entries.toList()) {
      if (_disposed || !_storeVisit.isCurrent(visit)) return;
      try {
        await completeVerifiedNativePurchase(
          _purchase,
          entry.value,
        ).timeout(const Duration(seconds: 12));
        if (_disposed || !_storeVisit.isCurrent(visit)) return;
        _pendingVerifiedFinishes.remove(entry.key);
        final replayKey = _settledReplayKey(entry.value);
        if (replayKey != null) {
          StoreVerificationRequestPolicy.shared.rememberSettled(replayKey);
        }
      } on Object {
        if (_disposed || !_storeVisit.isCurrent(visit)) return;
        /* Keep this native acknowledgement available for retry. */
      }
    }
    if (!_disposed &&
        _storeVisit.isCurrent(visit) &&
        _pendingVerifiedFinishes.isEmpty) {
      if (state == VerifiedStoreState.verified) {
        messageCode = lastVerifiedProductId == StoreCatalogConfiguration.aiBoost
            ? 'ai_boost_verified'
            : 'subscription_verified';
        notifyListeners();
      } else if (state == VerifiedStoreState.ready &&
          messageCode == 'store_finish_pending') {
        // An inactive verified receipt has no paid benefit to restore, but its
        // successful acknowledgement must release the old checkout blocker.
        // Only replace this finish marker: newer rejection/pending states keep
        // their own feedback and no entitlement or credit is granted here.
        messageCode = entitlement?.grantsPaidAccess == true
            ? 'subscription_verified'
            : 'no_restorable_purchases';
        notifyListeners();
      }
    }
  }

  void _armPurchaseWatchdog(int generation) {
    _purchaseWatchdog?.cancel();
    _purchaseWatchdog = Timer(pendingTimeout, () {
      if (_disposed ||
          generation != _purchaseEventGeneration ||
          !_purchaseInitiatedByThisService ||
          state != VerifiedStoreState.purchasePending) {
        return;
      }
      // No callback is not proof of cancellation. Reconcile this transaction
      // without enabling another charge or granting access.
      state = VerifiedStoreState.failed;
      messageCode = 'purchase_status_unknown';
      _purchaseWatchdog = null;
      notifyListeners();
    });
  }
}
