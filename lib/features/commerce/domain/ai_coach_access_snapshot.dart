/// Validated, reserved-aware amounts from the authenticated usage RPC.
final class AiCoachUsageCredits {
  const AiCoachUsageCredits._({
    required this.legacyTotalRemaining,
    required this.coachTotalRemaining,
    required this.canReserve,
    this.earnedGoldRemaining,
    this.paidTokenRemaining,
  });

  static const _fundingKeys = {
    'coach_funding_version',
    'earned_gold_remaining',
    'coach_total_remaining',
    'coach_reserve_minimum',
    'coach_can_reserve',
  };

  final num legacyTotalRemaining;
  final num coachTotalRemaining;
  final int? earnedGoldRemaining;
  final int? paidTokenRemaining;
  final bool canReserve;

  static bool hasFundingFields(Object? value) {
    final credits = value is Map ? value['credits'] : null;
    return credits is Map && _fundingKeys.any(credits.containsKey);
  }

  static int? _count(Object? value) {
    if (value is! num || !value.isFinite || value < 0 || value % 1 != 0) {
      return null;
    }
    final count = value.toInt();
    return count == value ? count : null;
  }

  static AiCoachUsageCredits? fromStatus(Object? value) {
    if (value is! Map || value.keys.any((key) => key is! String)) return null;
    final credits = value['credits'];
    if (credits is! Map || credits.keys.any((key) => key is! String)) {
      return null;
    }
    final total = credits['total_remaining'];
    if (total is! num || !total.isFinite || total < 0) return null;
    if (!_fundingKeys.any(credits.containsKey)) {
      return AiCoachUsageCredits._(
        legacyTotalRemaining: total,
        coachTotalRemaining: total,
        canReserve: total > 0,
      );
    }

    final version = credits['coach_funding_version'];
    final earned = _count(credits['earned_gold_remaining']);
    final combined = _count(credits['coach_total_remaining']);
    final minimum = _count(credits['coach_reserve_minimum']);
    final canReserve = credits['coach_can_reserve'];
    if (version != 1 ||
        earned == null ||
        combined == null ||
        minimum == null ||
        minimum == 0 ||
        canReserve is! bool ||
        combined != total + earned ||
        canReserve != (combined >= minimum)) {
      return null;
    }
    return AiCoachUsageCredits._(
      legacyTotalRemaining: total,
      coachTotalRemaining: combined,
      earnedGoldRemaining: earned,
      paidTokenRemaining: _count(credits['paid_remaining']),
      canReserve: canReserve,
    );
  }
}

/// An inconsistent additive funding response cannot reuse cached access.
final class InvalidAiCoachFunding extends StateError {
  InvalidAiCoachFunding() : super('ai_coach_funding_unavailable');
}

/// A current quota response can prove independent prepaid or earned credits
/// can fund a reservation. This never grants Premium rights.
final class VerifiedPrepaidAiCredit {
  const VerifiedPrepaidAiCredit._({
    required this.ownerId,
    required this.ownerVisit,
    required this.generation,
    required this.requestedAt,
  });

  static const maximumAge = Duration(seconds: 30);
  final String ownerId;
  final int ownerVisit;
  final int generation;
  final DateTime requestedAt;
  DateTime get expiresAt => requestedAt.add(maximumAge);

  static VerifiedPrepaidAiCredit? fromUsageStatus(
    Object? value, {
    required String ownerId,
    required int ownerVisit,
    required int generation,
    required DateTime requestedAt,
  }) {
    if (ownerId.trim().isEmpty || ownerVisit < 0 || generation < 1) return null;
    if (value is! Map) return null;
    final credits = value['credits'];
    if (credits is! Map) return null;
    final amounts = AiCoachUsageCredits.fromStatus(value);
    final paid = credits['paid_remaining'];
    final included = credits['included_remaining'];
    if (amounts == null ||
        !amounts.canReserve ||
        paid is! num ||
        !paid.isFinite ||
        paid < 0 ||
        included is! num ||
        !included.isFinite ||
        included != 0 ||
        amounts.legacyTotalRemaining != paid) {
      return null;
    }
    return VerifiedPrepaidAiCredit._(
      ownerId: ownerId,
      ownerVisit: ownerVisit,
      generation: generation,
      requestedAt: requestedAt.toUtc(),
    );
  }

  bool current({
    required String? ownerId,
    required int ownerVisit,
    required int generation,
    required DateTime now,
  }) =>
      ownerId == this.ownerId &&
      ownerVisit == this.ownerVisit &&
      generation == this.generation &&
      !now.toUtc().isBefore(requestedAt) &&
      now.toUtc().isBefore(expiresAt);
}

final class AiCoachAccessSnapshotStore {
  bool? verifiedAccess;
  int? verifiedEarnedGoldRemaining;
  String? verifiedUsagePlan;
  DateTime? usageRequestedAt;
  DateTime? usageObservedAt;
  bool usageResponseFresh = false;
  int generation = 0;
  VerifiedPrepaidAiCredit? prepaidProof;

  bool hasFreshPrepaid({
    required String? ownerId,
    required int ownerVisit,
    required DateTime now,
  }) {
    final proof = prepaidProof;
    final request = usageRequestedAt;
    return verifiedAccess == true &&
        usageResponseFresh &&
        proof != null &&
        request != null &&
        request.isAtSameMomentAs(proof.requestedAt) &&
        proof.current(
          ownerId: ownerId,
          ownerVisit: ownerVisit,
          generation: generation,
          now: now,
        );
  }
}
