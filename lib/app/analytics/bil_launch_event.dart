enum BilLaunchEventName {
  signupCompleted,
  onboardingCompleted,
  trialStarted,
  subscriptionPurchaseStarted,
  subscriptionPurchaseVerified,
  subscriptionStatusRefreshed,
  purchasesRestored,
  aiBoostPurchaseVerified,
  paywallImpression,
  paywallConversion,
  deepLinkOpened,
  campaignAttributionCaptured,
  retainedDay1,
  retainedDay7,
  retainedDay30,
  firstDayOpened,
  firstMealCommitted,

  /// A successful meal commit during a distinct, consented return visit.
  /// Use the actual transaction commit time, not the meal's diary date.
  returnVisitMealCommitted,

  /// Optional category explicitly selected by a person after cancellation.
  subscriptionCancellationReasonShared,
}

enum BilVoluntaryCancellationReason {
  noLongerNeeded,
  notUsingEnough,
  missingFeatures,
  cost,
  technicalIssues,
  other,
}

class BilLaunchEvent {
  const BilLaunchEvent({
    required this.name,
    required this.occurredAt,
    this.properties = const {},
  });

  final BilLaunchEventName name;
  final DateTime occurredAt;
  final Map<String, Object?> properties;

  /// Skipping the optional feedback produces no event.
  static BilLaunchEvent? cancellationFeedback({
    required DateTime occurredAt,
    required BilVoluntaryCancellationReason? reason,
  }) {
    if (reason == null) return null;
    return BilLaunchEvent(
      name: BilLaunchEventName.subscriptionCancellationReasonShared,
      occurredAt: occurredAt,
      properties: Map.unmodifiable({'reason': reason.name}),
    );
  }

  BilVoluntaryCancellationReason? get cancellationReason {
    if (name != BilLaunchEventName.subscriptionCancellationReasonShared ||
        !occurredAt.isUtc ||
        properties.length != 1) {
      return null;
    }
    final reason = properties['reason'];
    return BilVoluntaryCancellationReason.values
        .where((category) => category.name == reason)
        .firstOrNull;
  }

  bool get privacySafe {
    if (name == BilLaunchEventName.subscriptionCancellationReasonShared) {
      return cancellationReason != null;
    }
    return occurredAt.isUtc &&
        (!_requiresEmptyProperties || properties.isEmpty) &&
        !properties.keys.any(_forbiddenProperty) &&
        properties.values.every(
          (value) =>
              value == null || value is String || value is num || value is bool,
        );
  }

  bool get _requiresEmptyProperties =>
      name == BilLaunchEventName.firstDayOpened ||
      name == BilLaunchEventName.firstMealCommitted ||
      name == BilLaunchEventName.returnVisitMealCommitted;

  static bool _forbiddenProperty(String key) {
    final normalized = key.toLowerCase();
    return const {
      'email',
      'phone',
      'name',
      'weight',
      'waist',
      'meal',
      'diagnosis',
      'image',
      'voice',
    }.any(normalized.contains);
  }
}

abstract interface class BilLaunchAnalyticsSink {
  Future<void> record(BilLaunchEvent event);
}

final class DisabledBilLaunchAnalyticsSink implements BilLaunchAnalyticsSink {
  const DisabledBilLaunchAnalyticsSink();

  @override
  Future<void> record(BilLaunchEvent event) async {
    if (!event.privacySafe) throw StateError('unsafe_analytics_event');
  }
}
