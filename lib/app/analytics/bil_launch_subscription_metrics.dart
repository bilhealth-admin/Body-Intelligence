import 'bil_launch_event.dart';

enum _TrialResolution { awaitingOutcome, paid, endedUnpaid }

/// An outcome projected by the subscription verifier. It carries no store or
/// account identifier, payment amount, offer identifier, or device metadata.
final class BilVerifiedTrialOutcome {
  const BilVerifiedTrialOutcome._(
    this.trialEndsAtUtc,
    this.verifiedAtUtc,
    this._resolution,
  );

  /// An authoritative trial with unresolved payment or end-of-trial status.
  factory BilVerifiedTrialOutcome.awaitingOutcome({
    required DateTime trialEndsAtUtc,
    required DateTime verifiedAtUtc,
  }) {
    _requireUtc(trialEndsAtUtc, 'trialEndsAtUtc');
    _requireUtc(verifiedAtUtc, 'verifiedAtUtc');
    return BilVerifiedTrialOutcome._(
      trialEndsAtUtc,
      verifiedAtUtc,
      _TrialResolution.awaitingOutcome,
    );
  }

  /// The verifier must link the first settled paid renewal to this same trial.
  /// Restore, entitlement recovery, a free renewal, and an unrelated purchase
  /// after expiry do not constitute proof of this transition.
  factory BilVerifiedTrialOutcome.paidRenewal({
    required DateTime trialEndsAtUtc,
    required DateTime paidAtUtc,
    required DateTime verifiedAtUtc,
  }) {
    _requireUtc(trialEndsAtUtc, 'trialEndsAtUtc');
    _requireUtc(paidAtUtc, 'paidAtUtc');
    _requireUtc(verifiedAtUtc, 'verifiedAtUtc');
    if (paidAtUtc.isBefore(trialEndsAtUtc) ||
        verifiedAtUtc.isBefore(paidAtUtc)) {
      throw ArgumentError('Paid renewal timestamps are out of order');
    }
    return BilVerifiedTrialOutcome._(
      trialEndsAtUtc,
      verifiedAtUtc,
      _TrialResolution.paid,
    );
  }

  /// A definitive unpaid end, after the verifier resolves pending settlement
  /// or retry. Elapsed time alone cannot supply this outcome.
  factory BilVerifiedTrialOutcome.endedUnpaid({
    required DateTime trialEndsAtUtc,
    required DateTime verifiedAtUtc,
  }) {
    _requireUtc(trialEndsAtUtc, 'trialEndsAtUtc');
    _requireUtc(verifiedAtUtc, 'verifiedAtUtc');
    if (verifiedAtUtc.isBefore(trialEndsAtUtc)) {
      throw ArgumentError('Unpaid outcome predates the trial end');
    }
    return BilVerifiedTrialOutcome._(
      trialEndsAtUtc,
      verifiedAtUtc,
      _TrialResolution.endedUnpaid,
    );
  }

  final DateTime trialEndsAtUtc;
  final DateTime verifiedAtUtc;
  final _TrialResolution _resolution;
}

final class BilTrialConversionMetrics {
  const BilTrialConversionMetrics._({
    required this.completedTrialWindows,
    required this.finalizedTrialOutcomes,
    required this.convertedToPaid,
  });

  final int completedTrialWindows;
  final int finalizedTrialOutcomes;
  final int convertedToPaid;

  int get completedTrialsAwaitingOutcome =>
      completedTrialWindows - finalizedTrialOutcomes;

  /// Supplies one consent-filtered outcome per distinct verified trial as of
  /// the cut-off. The caller resolves repeat deliveries before projection, and
  /// retains only trials whose entire observation window can be used.
  ///
  /// The conversion denominator counts finalized mature trials. Completed
  /// windows awaiting resolution are reported separately instead of assuming
  /// either payment or non-payment from missing information.
  factory BilTrialConversionMetrics.fromConsentedOutcomes(
    Iterable<BilVerifiedTrialOutcome> outcomes, {
    required DateTime asOfUtc,
  }) {
    _requireUtc(asOfUtc, 'asOfUtc');

    var completedWindows = 0;
    var finalizedOutcomes = 0;
    var convertedToPaid = 0;
    for (final outcome in outcomes) {
      if (outcome.trialEndsAtUtc.isAfter(asOfUtc) ||
          outcome.verifiedAtUtc.isAfter(asOfUtc)) {
        continue;
      }
      completedWindows++;
      if (outcome._resolution == _TrialResolution.awaitingOutcome) continue;
      finalizedOutcomes++;
      if (outcome._resolution == _TrialResolution.paid) convertedToPaid++;
    }
    return BilTrialConversionMetrics._(
      completedTrialWindows: completedWindows,
      finalizedTrialOutcomes: finalizedOutcomes,
      convertedToPaid: convertedToPaid,
    );
  }
}

final class BilCancellationFeedbackMetrics {
  BilCancellationFeedbackMetrics._(
    Map<BilVoluntaryCancellationReason, int> counts,
  ) : reasonCounts = Map.unmodifiable(counts);

  final Map<BilVoluntaryCancellationReason, int> reasonCounts;

  int get responseCount =>
      reasonCounts.values.fold(0, (sum, count) => sum + count);

  /// Counts only distinct, consented responses. No response says nothing
  /// about the number of cancellations or the reason for any cancellation.
  factory BilCancellationFeedbackMetrics.fromConsentedUniqueResponses(
    Iterable<BilLaunchEvent> responses, {
    required DateTime asOfUtc,
  }) {
    _requireUtc(asOfUtc, 'asOfUtc');

    final counts = <BilVoluntaryCancellationReason, int>{};
    for (final event in responses) {
      if (event.occurredAt.isAfter(asOfUtc)) continue;
      final reason = event.cancellationReason;
      if (reason == null) continue;
      counts.update(reason, (n) => n + 1, ifAbsent: () => 1);
    }
    return BilCancellationFeedbackMetrics._(counts);
  }
}

void _requireUtc(DateTime value, String parameter) {
  if (!value.isUtc) throw ArgumentError.value(value, parameter, 'Must be UTC');
}
