import 'package:body_intelligence_log/app/analytics/bil_launch_event.dart';
import 'package:body_intelligence_log/app/analytics/bil_launch_subscription_metrics.dart';
import 'package:body_intelligence_log/app/analytics/consented_launch_analytics_sink.dart';
import 'package:test/test.dart';

final _end = DateTime.utc(2026, 11, 28, 12);

void main() {
  group('consented, verified trial conversion cohort', () {
    test('reports matured, finalized, paid, and unresolved separately', () {
      final outcomes = [
        BilVerifiedTrialOutcome.paidRenewal(
          trialEndsAtUtc: _end,
          paidAtUtc: _end,
          verifiedAtUtc: _end,
        ),
        BilVerifiedTrialOutcome.endedUnpaid(
          trialEndsAtUtc: _end,
          verifiedAtUtc: _end,
        ),
        BilVerifiedTrialOutcome.awaitingOutcome(
          trialEndsAtUtc: _end,
          verifiedAtUtc: _end.subtract(const Duration(days: 2)),
        ),
        BilVerifiedTrialOutcome.awaitingOutcome(
          trialEndsAtUtc: _end.add(const Duration(seconds: 1)),
          verifiedAtUtc: _end,
        ),
        BilVerifiedTrialOutcome.paidRenewal(
          trialEndsAtUtc: _end,
          paidAtUtc: _end.add(const Duration(seconds: 1)),
          verifiedAtUtc: _end.add(const Duration(minutes: 1)),
        ),
      ];
      final metrics = BilTrialConversionMetrics.fromConsentedOutcomes(
        outcomes,
        asOfUtc: _end,
      );
      expect(metrics.completedTrialWindows, 3);
      expect(metrics.finalizedTrialOutcomes, 2);
      expect(metrics.convertedToPaid, 1);
      expect(metrics.completedTrialsAwaitingOutcome, 1);
    });

    test('a delayed linked payment enters only after verification', () {
      final paid = _end.add(const Duration(days: 1));
      final verified = paid.add(const Duration(minutes: 10));
      final outcome = BilVerifiedTrialOutcome.paidRenewal(
        trialEndsAtUtc: _end,
        paidAtUtc: paid,
        verifiedAtUtc: verified,
      );
      final before = BilTrialConversionMetrics.fromConsentedOutcomes([
        outcome,
      ], asOfUtc: paid);
      final at = BilTrialConversionMetrics.fromConsentedOutcomes([
        outcome,
      ], asOfUtc: verified);
      expect(before.finalizedTrialOutcomes, 0);
      expect(before.convertedToPaid, 0);
      expect(at.finalizedTrialOutcomes, 1);
      expect(at.convertedToPaid, 1);
    });

    test('unfinished or merely observed trials produce no paid outcome', () {
      final observed = BilVerifiedTrialOutcome.awaitingOutcome(
        trialEndsAtUtc: _end,
        verifiedAtUtc: _end.subtract(const Duration(days: 1)),
      );
      final before = BilTrialConversionMetrics.fromConsentedOutcomes([
        observed,
      ], asOfUtc: _end.subtract(const Duration(milliseconds: 1)));
      final at = BilTrialConversionMetrics.fromConsentedOutcomes([
        observed,
      ], asOfUtc: _end);
      expect(before.completedTrialWindows, 0);
      expect(at.completedTrialWindows, 1);
      expect(at.finalizedTrialOutcomes, 0);
      expect(at.convertedToPaid, 0);
    });

    test('rejects a pre-end charge, early resolution, and non-UTC clocks', () {
      final before = _end.subtract(const Duration(seconds: 1));
      expect(
        () => BilVerifiedTrialOutcome.paidRenewal(
          trialEndsAtUtc: _end,
          paidAtUtc: before,
          verifiedAtUtc: _end,
        ),
        throwsArgumentError,
      );
      expect(
        () => BilVerifiedTrialOutcome.paidRenewal(
          trialEndsAtUtc: _end,
          paidAtUtc: _end,
          verifiedAtUtc: before,
        ),
        throwsArgumentError,
      );
      expect(
        () => BilVerifiedTrialOutcome.endedUnpaid(
          trialEndsAtUtc: _end,
          verifiedAtUtc: before,
        ),
        throwsArgumentError,
      );
      expect(
        () => BilVerifiedTrialOutcome.awaitingOutcome(
          trialEndsAtUtc: _end,
          verifiedAtUtc: _end.toLocal(),
        ),
        throwsArgumentError,
      );
      expect(
        () => BilTrialConversionMetrics.fromConsentedOutcomes(
          const [],
          asOfUtc: _end.toLocal(),
        ),
        throwsArgumentError,
      );
    });
  });

  group('optional cancellation feedback', () {
    test('one optional allowlisted category and no other data', () {
      expect(
        BilLaunchEvent.cancellationFeedback(occurredAt: _end, reason: null),
        isNull,
      );
      for (final reason in BilVoluntaryCancellationReason.values) {
        final event = _feedback(reason);
        expect(event.cancellationReason, reason);
        expect(event.privacySafe, isTrue);
        expect(event.properties, {'reason': reason.name});
      }
      for (final properties in <Map<String, Object?>>[
        {},
        {'reason': 'free-form response'},
        {'reason': 'Cost'},
        {'reason': 1},
        {'reason': 'cost', 'price': 88},
        {'reason': 'cost', 'receipt': 'receipt fixture'},
        {'reason': 'cost', 'identity': 'member fixture'},
        {'reason': 'cost', 'device': 'device fixture'},
        {'reason': 'cost', 'adId': 'fixture'},
        {'reason': 'cost', 'note': 'text'},
      ]) {
        final event = BilLaunchEvent(
          name: BilLaunchEventName.subscriptionCancellationReasonShared,
          occurredAt: _end,
          properties: properties,
        );
        expect(event.cancellationReason, isNull, reason: '$properties');
        expect(event.privacySafe, isFalse);
      }
      expect(
        BilLaunchEvent.cancellationFeedback(
          occurredAt: _end.toLocal(),
          reason: BilVoluntaryCancellationReason.other,
        )!.privacySafe,
        isFalse,
      );
    });

    test('only real voluntary response events contribute categories', () {
      final response = _feedback(BilVoluntaryCancellationReason.notUsingEnough);
      final metrics =
          BilCancellationFeedbackMetrics.fromConsentedUniqueResponses([
            response,
            _feedback(BilVoluntaryCancellationReason.cost),
            BilLaunchEvent.cancellationFeedback(
              occurredAt: _end.add(const Duration(seconds: 1)),
              reason: BilVoluntaryCancellationReason.other,
            )!,
            for (final source in [
              BilLaunchEventName.trialStarted,
              BilLaunchEventName.purchasesRestored,
              BilLaunchEventName.subscriptionPurchaseVerified,
              BilLaunchEventName.subscriptionStatusRefreshed,
            ])
              BilLaunchEvent(
                name: source,
                occurredAt: _end,
                properties: const {'reason': 'cost'},
              ),
            BilLaunchEvent(
              name: BilLaunchEventName.subscriptionCancellationReasonShared,
              occurredAt: _end,
              properties: const {'reason': 'cost', 'detail': 'ignore'},
            ),
          ], asOfUtc: _end);
      expect(metrics.responseCount, 2);
      expect(metrics.reasonCounts, {
        BilVoluntaryCancellationReason.notUsingEnough: 1,
        BilVoluntaryCancellationReason.cost: 1,
      });
      expect(
        () => metrics.reasonCounts[BilVoluntaryCancellationReason.cost] = 0,
        throwsUnsupportedError,
      );
    });

    test(
      'the consent boundary blocks forwarding before grant and after revoke',
      () async {
        final collector = _RecordingSink();
        var granted = false;
        final sink = ConsentedLaunchAnalyticsSink(
          consentGranted: () => granted,
          delegate: collector,
        );
        final event = _feedback(BilVoluntaryCancellationReason.technicalIssues);
        await sink.record(event);
        granted = true;
        await sink.record(event);
        granted = false;
        await sink.record(event);
        expect(collector.events, [event]);

        final unsafe = BilLaunchEvent(
          name: BilLaunchEventName.subscriptionCancellationReasonShared,
          occurredAt: _end,
          properties: const {'reason': 'tech', 'ticket': 123},
        );
        await expectLater(sink.record(unsafe), throwsStateError);
      },
    );
  });
}

BilLaunchEvent _feedback(BilVoluntaryCancellationReason reason) =>
    BilLaunchEvent.cancellationFeedback(occurredAt: _end, reason: reason)!;

final class _RecordingSink implements BilLaunchAnalyticsSink {
  final events = <BilLaunchEvent>[];

  @override
  Future<void> record(BilLaunchEvent event) async => events.add(event);
}
