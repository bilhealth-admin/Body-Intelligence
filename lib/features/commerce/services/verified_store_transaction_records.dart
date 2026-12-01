part of 'verified_store_purchase_service.dart';

extension _VerifiedStoreTransactionRecords on VerifiedStorePurchaseService {
  _StoreTransactionAttempt? _transactionAttemptFor(PurchaseDetails purchase) {
    if (purchase.status != PurchaseStatus.purchased &&
        purchase.status != PurchaseStatus.restored) {
      return null;
    }
    final fingerprint = _transactionFingerprint(purchase);
    if (fingerprint == null) return null;
    final cooldownKey = _transactionCooldownKey(fingerprint);
    return _StoreTransactionAttempt(
      queueKey: cooldownKey ?? fingerprint,
      cooldownKey: cooldownKey,
      replayKey: _settledReplayKey(purchase),
      receiptAuthorityKey: _receiptAuthorityKey(purchase),
    );
  }

  _StoreTransactionReservation _reserveTransactionAttempt(
    _StoreTransactionAttempt attempt,
  ) {
    if (!_queuedTransactionKeys.add(attempt.queueKey)) {
      return _StoreTransactionReservation.alreadyQueued;
    }
    if (_wasOwnershipRejected(attempt.receiptAuthorityKey) ||
        StoreVerificationRequestPolicy.shared.isBackedOff(
          _currentStoreOwnerId(),
        )) {
      _queuedTransactionKeys.remove(attempt.queueKey);
      return _StoreTransactionReservation.cooledDown;
    }
    if (_restoring) {
      // A Restore tap may deliberately retry a prior failure, but a second
      // StoreKit callback for that same transaction during this one tap must
      // not consume another verification/rate-limit slot.
      if (!_explicitRestoreTransactionKeys.add(attempt.queueKey)) {
        _queuedTransactionKeys.remove(attempt.queueKey);
        return _StoreTransactionReservation.alreadyQueued;
      }
      return _StoreTransactionReservation.accepted;
    }
    final replayKey = attempt.replayKey;
    if (replayKey != null &&
        StoreVerificationRequestPolicy.shared.isSettledReplay(replayKey)) {
      _queuedTransactionKeys.remove(attempt.queueKey);
      return _StoreTransactionReservation.alreadySettled;
    }
    final cooldownKey = attempt.cooldownKey;
    if (cooldownKey == null) {
      return _StoreTransactionReservation.accepted;
    }
    final now = DateTime.now().toUtc();
    _VerifiedStorePurchaseProcessing._pruneExpiredTransactionCooldowns(now);
    final expiresAt =
        VerifiedStorePurchaseService._failedTransactionCooldowns[cooldownKey];
    if (expiresAt != null && expiresAt.isAfter(now)) {
      _queuedTransactionKeys.remove(attempt.queueKey);
      return _StoreTransactionReservation.cooledDown;
    }
    return _StoreTransactionReservation.accepted;
  }

  void _finishTransactionAttempt(
    _StoreTransactionAttempt attempt, {
    required bool settled,
    bool acknowledged = false,
  }) {
    if (!_queuedTransactionKeys.remove(attempt.queueKey)) return;
    final cooldownKey = attempt.cooldownKey;
    if (cooldownKey == null) return;
    final now = DateTime.now().toUtc();
    _VerifiedStorePurchaseProcessing._pruneExpiredTransactionCooldowns(now);
    if (settled) {
      // Only failed attempts are remembered. A verified transaction is not a
      // local entitlement and must never be cached as one.
      VerifiedStorePurchaseService._failedTransactionCooldowns.remove(
        cooldownKey,
      );
      if (acknowledged && attempt.replayKey != null) {
        StoreVerificationRequestPolicy.shared.rememberSettled(
          attempt.replayKey!,
        );
      }
    } else {
      VerifiedStorePurchaseService._failedTransactionCooldowns[cooldownKey] =
          now.add(
            VerifiedStorePurchaseService._failedTransactionReplayCooldown,
          );
      _VerifiedStorePurchaseProcessing._pruneExpiredTransactionCooldowns(now);
    }
  }
}

enum _StoreTransactionReservation {
  accepted,
  alreadyQueued,
  alreadySettled,
  cooledDown,
}

final class _QueuedStorePurchaseUpdate {
  const _QueuedStorePurchaseUpdate({
    required this.purchase,
    required this.transactionAttempt,
    required this.visit,
  });

  final PurchaseDetails purchase;
  final _StoreTransactionAttempt? transactionAttempt;
  final StoreAccountSnapshot visit;
}

final class _StoreTransactionAttempt {
  const _StoreTransactionAttempt({
    required this.queueKey,
    required this.cooldownKey,
    required this.replayKey,
    required this.receiptAuthorityKey,
  });

  final String queueKey;
  final String? cooldownKey;
  final String? replayKey;
  final String? receiptAuthorityKey;
}
