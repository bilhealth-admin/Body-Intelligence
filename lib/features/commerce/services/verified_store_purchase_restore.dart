part of 'verified_store_purchase_service.dart';

// Explicit restore is isolated from checkout and receipt verification so the
// release-critical service remains reviewable by responsibility.
extension VerifiedStorePurchaseRestore on VerifiedStorePurchaseService {
  Future<void> restore() => _restore(requestAppleSync: true);

  Future<void> _restore({required bool requestAppleSync}) async {
    if (_disposed || !configured || busy) return;
    _clearRestoreDiagnostic();
    _ownedActiveRestoreProof = null;
    if (Supabase.instance.client.auth.currentUser == null) {
      state = VerifiedStoreState.unavailable;
      messageCode = 'authentication_required';
      notifyListeners();
      return;
    }
    final restoreOwnerId = _currentStoreOwnerId()!;
    if (StoreVerificationRequestPolicy.shared.isBackedOff(restoreOwnerId)) {
      state = VerifiedStoreState.failed;
      messageCode = 'restore_verification_failed';
      notifyListeners();
      return;
    }
    final visit = _storeVisit.capture();
    final attempt = _StoreRestoreAttempt(visit, verifiedBenefitRevision);
    _restoreAttempt = attempt;
    final previousState = state;
    final previousMessageCode = messageCode;
    final preserveAndroidCheckoutFailure =
        defaultTargetPlatform == TargetPlatform.android &&
        hasAndroidCheckoutFailure;
    _restoring = true;
    _restoreOwnershipConflict = false;
    _explicitRestoreTransactionKeys.clear();
    final restoreEventObserved = Completer<void>();
    _restoreEventObserved = restoreEventObserved;
    state = VerifiedStoreState.purchasePending;
    messageCode = 'restore_pending';
    notifyListeners();
    try {
      // Explicit Restore may request Apple authentication. Verification of an
      // existing pending transaction only enumerates StoreKit 2 entitlements.
      await _coalescedNativeRestore(
        attempt,
        requestAppleSync: requestAppleSync,
      ).timeout(pendingTimeout);
      // StoreKit may complete AppStore.sync just before it publishes its
      // restored transaction to the stream. Wait briefly for that callback
      // instead of falsely reporting an empty history; a later callback still
      // remains safely queued and is never treated as a new purchase.
      await Future.any<void>([
        restoreEventObserved.future,
        Future<void>.delayed(const Duration(seconds: 1)),
      ]);
      // A restored callback may be verifying while the native restore Future
      // completes. Do not announce "nothing to restore" before it settles.
      while (_queuedPurchaseUpdates > 0) {
        await _purchaseUpdates;
      }
      if (_disposed ||
          !_isCurrentStoreOwner(restoreOwnerId) ||
          !_storeVisit.isCurrent(visit)) {
        return;
      }
      await refreshEntitlement();
      if (_disposed ||
          !_isCurrentStoreOwner(restoreOwnerId) ||
          !_storeVisit.isCurrent(visit)) {
        return;
      }
      if (_restoreOwnershipConflict) {
        state = VerifiedStoreState.failed;
        messageCode = 'purchase_owned_by_another_account';
        notifyListeners();
        return;
      }
      if (messageCode == 'restore_cancelled') {
        _settleRestoreWithoutReceipt(
          previousState: previousState,
          previousMessageCode: previousMessageCode,
          resultCode: 'restore_cancelled',
        );
        return;
      }
      if (state == VerifiedStoreState.purchasePending) {
        if (restoreEventObserved.isCompleted) {
          // A pending native transaction is not an empty history. Keep its
          // verification unresolved instead of enabling another checkout.
          state = VerifiedStoreState.failed;
          messageCode = 'purchase_status_unknown';
          notifyListeners();
          return;
        }
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          // AppStore.sync exposes only a void completion. After a cancelled
          // authentication sheet it can still finish without any transaction
          // callback. Absence of a receipt cannot prove an empty history.
          _settleRestoreWithoutReceipt(
            previousState: previousState,
            previousMessageCode: previousMessageCode,
            resultCode: 'restore_unconfirmed',
          );
          return;
        }
        if (preserveAndroidCheckoutFailure) {
          // One empty restore cannot settle an unscoped checkout. Preserve
          // its public recovery path until the existing two-inventory proof.
          _settleRestoreWithoutReceipt(
            previousState: previousState,
            previousMessageCode: previousMessageCode,
            resultCode: 'no_restorable_purchases',
          );
          return;
        }
        state = entitlement?.grantsPaidAccess == true
            ? VerifiedStoreState.verified
            : products.isEmpty
            ? VerifiedStoreState.unavailable
            : VerifiedStoreState.ready;
        messageCode = entitlement?.grantsPaidAccess == true
            ? 'subscription_verified'
            : 'no_restorable_purchases';
        notifyListeners();
      }
    } on TimeoutException {
      if (!_disposed &&
          _isCurrentStoreOwner(restoreOwnerId) &&
          _storeVisit.isCurrent(visit) &&
          state == VerifiedStoreState.purchasePending) {
        if (defaultTargetPlatform == TargetPlatform.iOS &&
            !restoreEventObserved.isCompleted) {
          // A timed-out restore with no transaction has no purchase to confirm.
          // Preserve a prior checkout blocker and let late events settle normally.
          _settleRestoreWithoutReceipt(
            previousState: previousState,
            previousMessageCode: previousMessageCode,
            resultCode: 'restore_timeout',
          );
          return;
        }
        // A native authentication/sync timeout is an unknown result, never
        // proof that nothing was purchased. Stop the indefinite spinner while
        // keeping checkout blocked and preserving late receipt callbacks.
        state = VerifiedStoreState.failed;
        messageCode = 'purchase_status_unknown';
        notifyListeners();
      }
    } on PlatformException catch (error) {
      if (_disposed ||
          !_isCurrentStoreOwner(restoreOwnerId) ||
          !_storeVisit.isCurrent(visit)) {
        return;
      }
      if (_restoreResultHasPriority(attempt)) return;
      if (_isStoreRestoreCancellation(error)) {
        _settleRestoreWithoutReceipt(
          previousState: previousState,
          previousMessageCode: previousMessageCode,
          resultCode: 'restore_cancelled',
        );
      } else {
        _recordRestoreFailure(
          attempt,
          StoreRestoreDiagnostic.fromNativeCode(attempt.phase, error.code),
        );
        state = VerifiedStoreState.failed;
        messageCode = 'restore_failed';
        notifyListeners();
      }
    } on Object {
      if (_disposed ||
          !_isCurrentStoreOwner(restoreOwnerId) ||
          !_storeVisit.isCurrent(visit)) {
        return;
      }
      if (_restoreResultHasPriority(attempt)) return;
      _recordRestoreFailure(
        attempt,
        StoreRestoreDiagnostic(attempt.phase, StoreRestoreFailure.unexpected),
      );
      state = VerifiedStoreState.failed;
      messageCode = 'restore_failed';
      notifyListeners();
    } finally {
      if (_isCurrentRestoreAttempt(attempt) &&
          attempt.marketPlanMismatch &&
          !_restoreOwnershipConflict &&
          !_hasOwnedActiveRestoreProof()) {
        state = VerifiedStoreState.failed;
        messageCode = 'market_plan_mismatch';
      }
      if (identical(_restoreEventObserved, restoreEventObserved)) {
        _restoreEventObserved = null;
      }
      _explicitRestoreTransactionKeys.clear();
      _restoring = false;
      notifyListeners();
    }
  }

  void _settleRestoreWithoutReceipt({
    required VerifiedStoreState previousState,
    required String? previousMessageCode,
    required String resultCode,
  }) {
    // A genuine receipt callback or ownership rejection takes precedence over
    // a native cancellation. Never erase its result with a weaker UI outcome.
    if (state != VerifiedStoreState.purchasePending &&
        messageCode != 'restore_cancelled') {
      return;
    }
    final previouslyBlocked =
        previousMessageCode == 'store_finish_pending' ||
        (previousState == VerifiedStoreState.failed &&
            previousMessageCode != 'restore_timeout' &&
            !canStartStorePurchase(
              state: previousState,
              productAvailable: products.isNotEmpty,
              messageCode: previousMessageCode,
            ));
    state = previouslyBlocked
        ? previousState
        : resultCode == 'restore_timeout'
        ? VerifiedStoreState.failed
        : entitlement?.grantsPaidAccess == true
        ? VerifiedStoreState.verified
        : products.isEmpty
        ? VerifiedStoreState.unavailable
        : VerifiedStoreState.ready;
    messageCode = previouslyBlocked ? previousMessageCode : resultCode;
    notifyListeners();
  }

  Future<void> _coalescedNativeRestore(
    _StoreRestoreAttempt attempt, {
    required bool requestAppleSync,
  }) {
    final running = _nativeRestoreOperation;
    if (running != null) {
      attempt.phase = StoreRestorePhase.coalescedWait;
      return running;
    }
    final visit = _storeVisit.capture();
    late final Future<void> operation;
    operation =
        Future<void>(() async {
          if (requestAppleSync) {
            if (_isCurrentRestoreAttempt(attempt)) {
              attempt.phase = StoreRestorePhase.sync;
            }
            await _syncAppleStoreForExplicitRestore();
          }
          if (_disposed || !_storeVisit.isCurrent(visit)) return;
          if (_isCurrentRestoreAttempt(attempt)) {
            attempt.phase = StoreRestorePhase.enumeration;
          }
          await _purchase.restorePurchases();
        }).whenComplete(() {
          if (identical(_nativeRestoreOperation, operation)) {
            _nativeRestoreOperation = null;
          }
        });
    _nativeRestoreOperation = operation;
    return operation;
  }

  Future<void> _syncAppleStoreForExplicitRestore() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    final injectedSync = _appleStoreSync;
    if (injectedSync != null) {
      await injectedSync();
      return;
    }
    final addition = _purchase
        .getPlatformAddition<InAppPurchaseStoreKitPlatformAddition>();
    await addition.sync();
  }
}

bool _isStoreRestoreCancellation(PlatformException error) {
  final code = error.code.toLowerCase();
  if (const {
    'payment_cancelled',
    'payment_canceled',
    'user_cancelled',
    'user_canceled',
    'storekit2_purchase_cancelled',
    'storekit2_purchase_canceled',
  }.contains(code)) {
    return true;
  }
  // StoreKit2 0.4.11 wraps every AppStore.sync error in this one Pigeon code.
  // Match only the explicit native enum value, not arbitrary error prose.
  return code == 'storekit2_failed_to_sync_to_app_store' &&
      const {
        'usercancelled',
        'usercanceled',
        'storekiterror.usercancelled',
        'storekiterror.usercanceled',
      }.contains(error.details?.toString().trim().toLowerCase());
}
