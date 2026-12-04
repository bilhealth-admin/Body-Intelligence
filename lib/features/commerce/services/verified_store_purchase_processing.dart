part of 'verified_store_purchase_service.dart';

// Uses the service's existing owner-scoped state and serialized purchase queue.
// Keep receipt processing separate from catalog, checkout and lifecycle setup.
extension _VerifiedStorePurchaseProcessing on VerifiedStorePurchaseService {
  Future<void> _queryCompletedAndroidPurchases() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final addition = _purchase
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final response = await addition.queryPastPurchases().timeout(
        const Duration(seconds: 8),
      );
      if (response.error == null) {
        await _enqueuePurchaseUpdates(response.pastPurchases);
      }
    } on Object {
      // Server refresh remains authoritative while Play is offline.
    }
  }

  Future<void> _handlePurchases(
    List<_QueuedStorePurchaseUpdate> updates,
  ) async {
    for (final update in updates) {
      final purchase = update.purchase;
      if (_disposed || !_storeVisit.isCurrent(update.visit)) {
        final attempt = update.transactionAttempt;
        if (attempt != null) {
          _finishTransactionAttempt(attempt, settled: false);
        }
        continue;
      }
      // This callback may have queued while its terminal event was verifying.
      if (_isVerifiedPendingReplay(purchase, update.visit.ownerId)) continue;
      checkoutTrace?.mark(StorePurchaseStage.nativeCallback);
      final origin = _purchaseEventOriginFor(purchase);
      switch (purchase.status) {
        case PurchaseStatus.pending:
          state = VerifiedStoreState.purchasePending;
          messageCode = switch (origin) {
            _StorePurchaseEventOrigin.purchase => 'purchase_pending',
            _StorePurchaseEventOrigin.restore => 'restore_pending',
            _StorePurchaseEventOrigin.reconciliation =>
              'reconciliation_pending',
          };
          notifyListeners();
        case PurchaseStatus.error:
          if (origin == _StorePurchaseEventOrigin.restore) {
            _recordRestoreCallbackFailure();
          }
          if (origin == _StorePurchaseEventOrigin.reconciliation) {
            // A StoreKit error replayed while merely opening the Plans screen
            // is not a new checkout and does not represent a charge.  It is
            // safe to keep the loaded catalog actionable.
            if (products.isEmpty && state == VerifiedStoreState.loading) {
              // StoreKit can publish a historical error before the product
              // query settles.  Treat it like a startup transport fault: a
              // subsequent valid catalog must remain purchasable.
              _storeStartupFaultBeforeCatalog = true;
            }
            state = products.isEmpty
                ? VerifiedStoreState.unavailable
                : VerifiedStoreState.ready;
            messageCode = null;
          } else {
            state = VerifiedStoreState.failed;
            messageCode = origin == _StorePurchaseEventOrigin.restore
                ? 'restore_failed'
                : 'purchase_failed';
          }
          if (origin == _StorePurchaseEventOrigin.purchase) {
            _clearPurchaseInitiation();
          }
          notifyListeners();
        case PurchaseStatus.canceled:
          // A StoreKit/Play cancellation is neither a failed receipt nor an
          // entitlement. Return to the already loaded catalog immediately so
          // the member can choose another term (for example annual -> monthly)
          // without reopening the Plans route or being told that access failed.
          state = products.isEmpty
              ? VerifiedStoreState.unavailable
              : VerifiedStoreState.ready;
          messageCode = origin == _StorePurchaseEventOrigin.restore
              ? 'restore_cancelled'
              : null;
          if (origin == _StorePurchaseEventOrigin.purchase) {
            _clearPurchaseInitiation();
          }
          notifyListeners();
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (origin == _StorePurchaseEventOrigin.restore) {
            _observeRestoreReceipt();
          }
          await _handleVerifiedPurchase(
            purchase,
            origin: origin,
            transactionAttempt: update.transactionAttempt,
            expectedVisit: update.visit,
          );
      }
    }
  }

  Future<void> _handleOwnedVerifiedPurchase(
    PurchaseDetails purchase, {
    required _StorePurchaseEventOrigin origin,
    required _StoreTransactionAttempt? transactionAttempt,
    bool waitForNativeFinish = false,
  }) async {
    var transactionSettled = false;
    var acknowledgementScheduled = false;
    try {
      final boost = purchase.productID == StoreCatalogConfiguration.aiBoost;
      final ownerId = _currentStoreOwnerId();
      if (ownerId == null) return;
      checkoutTrace?.mark(StorePurchaseStage.verificationStarted);
      final verification = boost
          ? await _verifyBoostOnServer(purchase, ownerId: ownerId)
          : await _verifyOnServer(purchase, ownerId: ownerId);
      if (_disposed || !_isCurrentStoreOwner(ownerId)) return;
      final verifiedActive =
          verification == _StoreReceiptVerificationResult.verifiedActive;
      final verifiedReceipt =
          verification == _StoreReceiptVerificationResult.verifiedActive ||
          verification == _StoreReceiptVerificationResult.verifiedInactive ||
          verification ==
              _StoreReceiptVerificationResult.verifiedInactiveExpired;
      if (verifiedReceipt) {
        final key = _pendingReplayKey(purchase, ownerId);
        if (key != null) {
          _verifiedPendingReplayKeys.add(key);
          if (_verifiedPendingReplayKeys.length > 128) {
            _verifiedPendingReplayKeys.remove(_verifiedPendingReplayKeys.first);
          }
        }
      }
      // A durable, owner-checked benefit is ready before native finish. Finish
      // is an acknowledgement lane, not an entitlement or credit authority.
      if (verifiedActive) {
        lastDeliveryIsUserPurchase =
            origin == _StorePurchaseEventOrigin.purchase &&
            purchase.status == PurchaseStatus.purchased;
        checkoutTrace?.mark(StorePurchaseStage.benefitPublished);
        _recordBenefit(purchase, ownerId, active: true);
        lastVerifiedProductId = purchase.productID;
        _observeActiveRestoreReceipt(purchase);
        state = VerifiedStoreState.verified;
        messageCode = boost ? 'ai_boost_verified' : 'subscription_verified';
        notifyListeners();
      } else if (verification ==
              _StoreReceiptVerificationResult.verifiedInactive ||
          verification ==
              _StoreReceiptVerificationResult.verifiedInactiveExpired) {
        _recordBenefit(purchase, ownerId, active: false);
        notifyListeners();
      }
      transactionSettled = verifiedReceipt;
      if (verifiedReceipt) {
        if (ownershipConflictProductId == purchase.productID) {
          ownershipConflictProductId = null;
        }
        final key = _transactionFingerprint(purchase);
        if (key != null) _unresolvedVerificationReceipts.remove(key);
        // Keep only the owner-scoped SKU witness of the previous failure.
        // If a later stale phase survives after this receipt settles, its UI
        // still needs the complete native+canonical empty proof to retire.
      } else {
        _retainUnresolvedReceipt(purchase);
      }
      // Receipt verification remains serialized. Native acknowledgement owns
      // no benefit authority and must not hold the next distinct receipt.
      if (_disposed || !_isCurrentStoreOwner(ownerId)) return;
      switch (verification) {
        case _StoreReceiptVerificationResult.ownershipConflict:
          _rememberOwnershipRejection(purchase);
          if (_hasOwnedActiveRestoreProof()) {
            ownershipConflictProductId ??= purchase.productID;
            break;
          }
          final preserveExplicitConflict =
              origin == _StorePurchaseEventOrigin.reconciliation &&
              messageCode == 'purchase_owned_by_another_account';
          if (!preserveExplicitConflict) {
            ownershipConflictProductId = purchase.productID;
            // A replay has no user checkout/Restore intent. Keep its exact
            // receipt unresolved and checkout blocked without accusing the
            // member in Plans. A prior explicit rejection keeps its own SKU.
            messageCode = origin == _StorePurchaseEventOrigin.reconciliation
                ? 'reconciliation_verification_failed'
                : 'purchase_owned_by_another_account';
          }
          if (_restoring) _restoreOwnershipConflict = true;
          state = VerifiedStoreState.failed;
        case _StoreReceiptVerificationResult.verifiedActive:
          if (_hasOwnedActiveRestoreProof()) _restoreOwnershipConflict = false;
          lastVerifiedProductId = purchase.productID;
          state = VerifiedStoreState.verified;
          messageCode = boost ? 'ai_boost_verified' : 'subscription_verified';
        case _StoreReceiptVerificationResult.verifiedInactive:
          _recordBenefit(purchase, ownerId, active: false);
          lastVerifiedProductId = purchase.productID;
          // An authentic but expired/refunded/revoked transaction must stop
          // replaying without granting paid access.
          state = products.isEmpty
              ? VerifiedStoreState.unavailable
              : VerifiedStoreState.ready;
          messageCode = origin == _StorePurchaseEventOrigin.restore
              ? 'restore_inactive'
              : 'no_restorable_purchases';
        case _StoreReceiptVerificationResult.verifiedInactiveExpired:
          _recordBenefit(purchase, ownerId, active: false);
          lastVerifiedProductId = purchase.productID;
          state = products.isEmpty
              ? VerifiedStoreState.unavailable
              : VerifiedStoreState.ready;
          messageCode = origin == _StorePurchaseEventOrigin.restore
              ? 'restore_expired'
              : 'no_restorable_purchases';
        case _StoreReceiptVerificationResult.marketPlanMismatch:
          final restore = _restoreAttempt;
          if (origin == _StorePurchaseEventOrigin.restore &&
              restore != null &&
              _isCurrentRestoreAttempt(restore)) {
            restore.marketPlanMismatch = true;
          }
          if (_restoring &&
              (_hasOwnedActiveRestoreProof() || _restoreOwnershipConflict)) {
            break;
          }
          state = VerifiedStoreState.failed;
          final passiveReplay =
              origin == _StorePurchaseEventOrigin.reconciliation &&
              !_checkoutPreflightInFlight &&
              !waitForNativeFinish;
          messageCode = passiveReplay
              ? 'reconciliation_verification_failed'
              : 'market_plan_mismatch';
          if (!passiveReplay) {
            final authorityKey =
                transactionAttempt?.receiptAuthorityKey ??
                _receiptAuthorityKey(purchase);
            _reportedMarketMismatch = authorityKey == null
                ? null
                : (visit: _storeVisit.capture(), authorityKey: authorityKey);
          }
        case _StoreReceiptVerificationResult.awaitingCanonicalProof:
          // A trusted active verification with three successful empty reads
          // is unresolved canonical proof, not a backend rejection or benefit.
          // Keep this exact receipt and checkout block; never finish it here.
          state = VerifiedStoreState.failed;
          messageCode = origin == _StorePurchaseEventOrigin.reconciliation
              ? 'reconciliation_pending'
              : 'purchase_status_unknown';
        case _StoreReceiptVerificationResult.failed:
          state = VerifiedStoreState.failed;
          messageCode = switch (origin) {
            _StorePurchaseEventOrigin.purchase => 'verification_failed',
            _StorePurchaseEventOrigin.restore => 'restore_verification_failed',
            _StorePurchaseEventOrigin.reconciliation =>
              'reconciliation_verification_failed',
          };
      }
      if (origin == _StorePurchaseEventOrigin.purchase) {
        _clearPurchaseInitiation();
      }
      notifyListeners();
      if (verifiedReceipt) {
        acknowledgementScheduled = true;
        final finishing = _finishVerifiedNativeReceipt(
          purchase,
          visit: _storeVisit.capture(),
          generation: _purchaseEventGeneration,
          benefitRevision: verifiedBenefitRevision,
          active: verifiedActive,
          trace: checkoutTrace,
          transactionAttempt: transactionAttempt,
        );
        // Checkout preflight must observe the completion of this exact,
        // already verified transaction before re-reading unfinished history.
        // Ordinary callbacks still publish benefits without blocking the queue.
        if (waitForNativeFinish) {
          await finishing;
        } else {
          unawaited(finishing);
        }
      }
    } finally {
      if (transactionAttempt != null && !acknowledgementScheduled) {
        _finishTransactionAttempt(
          transactionAttempt,
          settled: transactionSettled,
        );
      }
    }
  }

  Future<void> _consumePurchaseUpdates(
    List<_QueuedStorePurchaseUpdate> updates,
  ) async {
    if (_disposed) {
      for (final update in updates) {
        final attempt = update.transactionAttempt;
        if (attempt != null) {
          _finishTransactionAttempt(attempt, settled: false);
        }
      }
      return;
    }
    try {
      await _handlePurchases(updates);
    } on Object {
      for (final update in updates) {
        final attempt = update.transactionAttempt;
        if (attempt != null) {
          _finishTransactionAttempt(attempt, settled: false);
        }
      }
      if (_disposed) return;
      state = VerifiedStoreState.failed;
      // Receipt delivery/acknowledgement may already follow a charge. This is
      // not a safe pre-launch retry and must never enable a second purchase.
      messageCode = _restoring
          ? 'restore_verification_failed'
          : _purchaseInitiatedByThisService
          ? 'verification_failed'
          : 'reconciliation_verification_failed';
      notifyListeners();
    }
  }

  Future<void> _enqueuePurchaseUpdates(List<PurchaseDetails> purchases) {
    if (_disposed || purchases.isEmpty) return Future<void>.value();
    final ownerId = _currentStoreOwnerId();
    final currentPurchases = purchases.where(
      (purchase) => !_isVerifiedPendingReplay(purchase, ownerId),
    );
    if (currentPurchases.any(isAndroidReceiptObservation)) {
      _androidReceiptObservationEpoch++;
    }
    final updates = <_QueuedStorePurchaseUpdate>[];
    var cooledDownReplaySuppressed = false;
    var onlyReportedMarketMismatchReplayed = true;
    var verifiedFinishReplay = false;
    for (final purchase in currentPurchases) {
      if (_observeUnscopedAndroidCheckout(purchase)) continue;
      if ((!handlesBoost &&
              purchase.productID == StoreCatalogConfiguration.aiBoost) ||
          (StoreCatalogConfiguration.bindingForProduct(purchase.productID) ==
                  null &&
              purchase.productID != StoreCatalogConfiguration.aiBoost)) {
        continue;
      }
      final visit = _storeVisit.capture();
      if (visit.ownerId == null) continue;
      final pendingFinish =
          _pendingVerifiedFinishes[_transactionFingerprint(purchase)];
      if (pendingFinish != null &&
          _settledReplayKey(pendingFinish) == _settledReplayKey(purchase)) {
        // This exact signed event already has server proof. Retry only its
        // native acknowledgement, never spend another verification quota slot.
        verifiedFinishReplay = true;
        continue;
      }
      final transactionAttempt = _transactionAttemptFor(purchase);
      if (transactionAttempt != null) {
        switch (_reserveTransactionAttempt(transactionAttempt)) {
          case _StoreTransactionReservation.accepted:
            break;
          case _StoreTransactionReservation.alreadyQueued:
          case _StoreTransactionReservation.alreadySettled:
            continue;
          case _StoreTransactionReservation.cooledDown:
            _retainUnresolvedReceipt(purchase);
            cooledDownReplaySuppressed = true;
            final mismatch = _reportedMarketMismatch;
            onlyReportedMarketMismatchReplayed &=
                mismatch != null &&
                mismatch.authorityKey ==
                    transactionAttempt.receiptAuthorityKey &&
                _storeVisit.isCurrent(mismatch.visit);
            continue;
        }
      }
      updates.add(
        _QueuedStorePurchaseUpdate(
          purchase: purchase,
          transactionAttempt: transactionAttempt,
          visit: visit,
        ),
      );
    }
    if (updates.isEmpty) {
      if (verifiedFinishReplay) unawaited(continueVerification());
      if (cooledDownReplaySuppressed) {
        _reportCooledDownReplay(
          preserveMarketMismatch: onlyReportedMarketMismatchReplayed,
        );
      }
      return Future<void>.value();
    }
    if (updates.any(
      (update) =>
          update.purchase.status == PurchaseStatus.purchased ||
          update.purchase.status == PurchaseStatus.restored,
    )) {
      // A genuine native transaction now owns the outcome. Do not allow an
      // earlier startup stream fault to turn a subsequent verification failure
      // back into a catalog-ready state when the price query eventually ends.
      _storeStartupFaultBeforeCatalog = false;
    }
    final restoreEventObserved = _restoreEventObserved;
    if (restoreEventObserved != null && !restoreEventObserved.isCompleted) {
      restoreEventObserved.complete();
    }
    // Store callbacks own transaction outcomes. An older price/launch Future
    // must not publish a stale failure after any newer native transaction event.
    _purchaseEventGeneration++;
    _queuedPurchaseUpdates++;
    notifyListeners();
    // Native callbacks may overlap server verification. Preserve arrival order
    // and never acknowledge a pending or unverified transaction.
    return _purchaseUpdates = _purchaseUpdates.then((_) async {
      try {
        await _consumePurchaseUpdates(updates);
      } finally {
        _queuedPurchaseUpdates--;
        notifyListeners();
      }
    });
  }

  void _retainUnresolvedReceipt(PurchaseDetails purchase) {
    if (StoreCatalogConfiguration.bindingForProduct(purchase.productID) !=
        null) {
      _failedSubscriptionProductId = purchase.productID;
    }
    final key = _transactionFingerprint(purchase);
    if (key == null ||
        (_unresolvedVerificationReceipts.length >= 32 &&
            !_unresolvedVerificationReceipts.containsKey(key))) {
      // Keep checkout fail-closed if the bounded in-memory retry lane cannot
      // retain another exact receipt. Native StoreKit still owns its payload.
      _unresolvedReceiptOverflow = true;
      return;
    }
    _unresolvedVerificationReceipts[key] = purchase;
  }

  bool _isVerifiedPendingReplay(PurchaseDetails purchase, String? ownerId) {
    if (purchase.status != PurchaseStatus.pending) return false;
    final key = _pendingReplayKey(purchase, ownerId);
    return key != null && _verifiedPendingReplayKeys.contains(key);
  }

  String? _pendingReplayKey(PurchaseDetails purchase, String? ownerId) {
    final id = purchase.purchaseID;
    final proof = purchase.verificationData.serverVerificationData;
    // A product ID or a shared receipt alone cannot identify a pending charge.
    if (ownerId == null || id == null || id.trim().isEmpty || proof.isEmpty) {
      return null;
    }
    return storeReceiptReplayKey(
      ownerId: ownerId,
      source: purchase.verificationData.source,
      productId: purchase.productID,
      purchaseId: id,
      status: PurchaseStatus.pending.name,
      verificationData: proof,
    );
  }

  String? _settledReplayKey(PurchaseDetails purchase) {
    final owner = _currentStoreOwnerId();
    if (owner == null) return null;
    return storeReceiptReplayKey(
      ownerId: owner,
      source: purchase.verificationData.source,
      productId: purchase.productID,
      purchaseId: purchase.purchaseID,
      status: purchase.status.name,
      verificationData: purchase.verificationData.serverVerificationData,
    );
  }

  void _reportCooledDownReplay({bool preserveMarketMismatch = false}) {
    if (_disposed) return;
    // An old StoreKit replay must never replace the pending state for a new
    // explicit checkout. Its eventual native update still owns that checkout.
    if (_purchaseInitiatedByThisService &&
        state == VerifiedStoreState.purchasePending) {
      return;
    }
    if (_preserveKnownOwnershipPresentation()) return;
    // A suppressed duplicate has no new proof. Preserve only the currently
    // displayed explicit reason for the same signed receipt and owner visit.
    if (preserveMarketMismatch &&
        !_restoring &&
        !_purchaseInitiatedByThisService &&
        messageCode == 'market_plan_mismatch') {
      return;
    }
    _storeStartupFaultBeforeCatalog = false;
    _purchaseEventGeneration++;
    final origin = _restoring
        ? _StorePurchaseEventOrigin.restore
        : _purchaseInitiatedByThisService
        ? _StorePurchaseEventOrigin.purchase
        : _StorePurchaseEventOrigin.reconciliation;
    state = VerifiedStoreState.failed;
    messageCode = switch (origin) {
      _StorePurchaseEventOrigin.purchase => 'verification_failed',
      _StorePurchaseEventOrigin.restore => 'restore_verification_failed',
      _StorePurchaseEventOrigin.reconciliation =>
        'reconciliation_verification_failed',
    };
    if (origin == _StorePurchaseEventOrigin.purchase) {
      _clearPurchaseInitiation();
    }
    notifyListeners();
  }

  String? _transactionFingerprint(PurchaseDetails purchase) {
    final purchaseId = purchase.purchaseID?.trim();
    final verificationData = purchase.verificationData.serverVerificationData
        .trim();
    if ((purchaseId == null || purchaseId.isEmpty) &&
        verificationData.isEmpty) {
      return null;
    }
    // Prefer the platform transaction id. The server-verification payload is
    // only a fallback, and is hashed before it is retained in any key.
    final transactionIdentity = purchaseId != null && purchaseId.isNotEmpty
        ? 'purchase:$purchaseId'
        : 'receipt:${sha256.convert(utf8.encode(verificationData))}';
    final source = purchase.verificationData.source.trim();
    return sha256
        .convert(
          utf8.encode('$source|${purchase.productID}|$transactionIdentity'),
        )
        .toString();
  }

  String? _currentStoreOwnerId() => AppEnvironment.supabaseRuntimeReady
      ? Supabase.instance.client.auth.currentUser?.id
      : null;

  bool _isCurrentStoreOwner(String ownerId) {
    if (_currentStoreOwnerId() != ownerId) return false;
    try {
      CommunityOwnerOperation.checkCurrent();
      return true;
    } on Object {
      return false;
    }
  }

  void _markServerVerifiedInactive(
    String ownerId, {
    required DateTime? verifiedAt,
  }) {
    final receivedAt = DateTime.now().toUtc();
    _serverVerifiedInactiveOwnerId = ownerId;
    _serverVerifiedInactiveAt = verifiedAt ?? receivedAt;
    // Older deployed functions did not include the canonical verification
    // timestamp. Preserve fail-closed behavior for this receipt, but do not
    // keep blocking a later genuine subscription forever.
    _serverVerifiedInactiveFallbackExpiresAt = verifiedAt == null
        ? receivedAt.add(const Duration(minutes: 1))
        : null;
    _clearEntitlement();
  }

  bool _hasServerVerifiedInactiveMarker(String ownerId) {
    if (_serverVerifiedInactiveOwnerId != ownerId) return false;
    final fallbackExpiresAt = _serverVerifiedInactiveFallbackExpiresAt;
    if (fallbackExpiresAt != null &&
        !fallbackExpiresAt.isAfter(DateTime.now().toUtc())) {
      _clearServerVerifiedInactiveOwner(ownerId);
      return false;
    }
    return true;
  }

  void _clearServerVerifiedInactiveOwner(String ownerId) {
    if (_serverVerifiedInactiveOwnerId == ownerId) {
      _serverVerifiedInactiveOwnerId = null;
      _serverVerifiedInactiveAt = null;
      _serverVerifiedInactiveFallbackExpiresAt = null;
    }
  }

  String? _transactionCooldownKey(String fingerprint) {
    final ownerId = _currentStoreOwnerId();
    if (ownerId == null || ownerId.isEmpty) return null;
    // Scope the process-local cooldown to the member, provider/product and
    // transaction fingerprint without retaining any raw account or receipt.
    return sha256
        .convert(utf8.encode('bil-store-replay:$ownerId:$fingerprint'))
        .toString();
  }

  static void _pruneExpiredTransactionCooldowns(DateTime now) {
    VerifiedStorePurchaseService._failedTransactionCooldowns.removeWhere(
      (_, expiresAt) => !expiresAt.isAfter(now),
    );
    final excess =
        VerifiedStorePurchaseService._failedTransactionCooldowns.length -
        VerifiedStorePurchaseService._maximumFailedTransactionCooldowns;
    if (excess <= 0) return;
    final oldest =
        VerifiedStorePurchaseService._failedTransactionCooldowns.entries
            .toList()
          ..sort((left, right) => left.value.compareTo(right.value));
    for (final entry in oldest.take(excess)) {
      VerifiedStorePurchaseService._failedTransactionCooldowns.remove(
        entry.key,
      );
    }
  }

  _StorePurchaseEventOrigin _purchaseEventOriginFor(PurchaseDetails purchase) {
    if (_restoring) return _StorePurchaseEventOrigin.restore;
    if (_purchaseInitiatedByThisService &&
        _purchaseInitiatedProductId == purchase.productID) {
      return _StorePurchaseEventOrigin.purchase;
    }
    return _StorePurchaseEventOrigin.reconciliation;
  }

  void _clearPurchaseInitiation() {
    _androidCheckoutAttempt = null;
    _purchaseWatchdog?.cancel();
    _purchaseWatchdog = null;
    _purchaseInitiatedByThisService = false;
    _purchaseInitiatedProductId = null;
  }

  CommercePlan _planFromId(String value) {
    return CommercePlan.values.firstWhere(
      (plan) => plan.id == value,
      orElse: () => CommercePlan.free,
    );
  }

  CommercePlan? _planFromIdOrNull(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty || normalized == 'free') {
      return normalized == 'free' ? CommercePlan.free : null;
    }
    final plan = _planFromId(normalized);
    return plan == CommercePlan.free ? null : plan;
  }
}

enum _StorePurchaseEventOrigin { purchase, restore, reconciliation }

enum _StoreReceiptVerificationResult {
  failed,
  awaitingCanonicalProof,
  ownershipConflict,
  marketPlanMismatch,
  verifiedInactive,
  verifiedInactiveExpired,
  verifiedActive,
}
