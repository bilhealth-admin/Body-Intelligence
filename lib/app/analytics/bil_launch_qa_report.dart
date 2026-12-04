import 'dart:convert';

import 'bil_launch_event.dart';
import 'bil_launch_first_use_metrics.dart';
import 'bil_launch_qa_trace_codec.dart';

enum BilLaunchQaSource { deviceQa, syntheticQa }

/// A manually shared QA snapshot, or an operator-recorded withdrawal.
/// An operator issues one random code per participant, separate from sign-in.
final class BilLaunchQaRecord {
  BilLaunchQaRecord._(
    this.source,
    this.participantCode,
    this.capturedAtUtc,
    this.events,
  );

  static const schema = 'BIL_QA_LAUNCH_SNAPSHOT_V1';
  static final _participantPattern = RegExp(r'^qa_[a-f0-9]{32}$');

  final BilLaunchQaSource source;
  final String participantCode;
  final DateTime capturedAtUtc;
  final List<BilLaunchEvent>? events;

  bool get withdrawn => events == null;

  static bool validCode(String value) =>
      value.length == 35 && _participantPattern.hasMatch(value);

  factory BilLaunchQaRecord.snapshot({
    required BilLaunchQaSource source,
    required String participantCode,
    required DateTime capturedAtUtc,
    required List<BilLaunchEvent> events,
  }) {
    _validateIdentity(participantCode, capturedAtUtc);
    BilLaunchQaTraceCodec.encode(events);
    if (events.any((event) => event.occurredAt.isAfter(capturedAtUtc))) {
      throw const FormatException('QA snapshot contains a future event');
    }
    return BilLaunchQaRecord._(
      source,
      participantCode,
      capturedAtUtc,
      List.unmodifiable(events),
    );
  }

  factory BilLaunchQaRecord.fromJson(Object? data) {
    if (data is! Map ||
        data.length != 6 ||
        data['schema'] != schema ||
        data['participant_code'] is! String ||
        data['captured_at_utc'] is! String ||
        !data.containsKey('trace')) {
      throw const FormatException('Invalid QA snapshot envelope');
    }
    final source = BilLaunchQaSource.values
        .where((item) => item.name == data['source'])
        .firstOrNull;
    final code = data['participant_code'] as String;
    final capturedAt = DateTime.tryParse(data['captured_at_utc'] as String);
    if (source == null || capturedAt == null) {
      throw const FormatException('Invalid QA snapshot metadata');
    }
    _validateIdentity(code, capturedAt);
    if (data['consent'] == 'withdrawn' && data['trace'] == null) {
      return BilLaunchQaRecord._(source, code, capturedAt, null);
    }
    if (data['consent'] != 'opted_in') {
      throw const FormatException('QA snapshot requires explicit opt-in');
    }
    return BilLaunchQaRecord.snapshot(
      source: source,
      participantCode: code,
      capturedAtUtc: capturedAt,
      events: BilLaunchQaTraceCodec.decode(data['trace']),
    );
  }

  Map<String, Object?> toJson() {
    final trace = events;
    return {
      'schema': schema,
      'source': source.name,
      'participant_code': participantCode,
      'captured_at_utc': capturedAtUtc.toIso8601String(),
      'consent': trace == null ? 'withdrawn' : 'opted_in',
      'trace': trace == null ? null : BilLaunchQaTraceCodec.encode(trace),
    };
  }

  static void _validateIdentity(String code, DateTime capturedAt) {
    if (!validCode(code) || !capturedAt.isUtc) {
      throw const FormatException('Invalid QA code or UTC timestamp');
    }
  }
}

final class BilLaunchQaReport {
  const BilLaunchQaReport._({
    required this.source,
    required this.asOfUtc,
    required this.consentingParticipants,
    required this.metrics,
  });

  final BilLaunchQaSource source;
  final DateTime asOfUtc;
  final int consentingParticipants;
  final BilFirstUseMetrics metrics;

  factory BilLaunchQaReport.aggregate(
    Iterable<BilLaunchQaRecord> records, {
    required BilLaunchQaSource source,
    required DateTime asOfUtc,
  }) {
    if (!asOfUtc.isUtc) throw ArgumentError('The QA cutoff must be UTC');
    final withdrawn = <String>{};
    final latest = <String, BilLaunchQaRecord>{};
    final snapshots = <(String, DateTime), String>{};
    for (final record in records) {
      if (record.source != source) continue;
      final code = record.participantCode;
      if (record.withdrawn) {
        // A known withdrawal applies even when regenerating an older report.
        withdrawn.add(code);
        continue;
      }
      if (record.capturedAtUtc.isAfter(asOfUtc)) continue;
      final key = (code, record.capturedAtUtc);
      final encoded = jsonEncode(record.toJson());
      if (snapshots.putIfAbsent(key, () => encoded) != encoded) {
        throw const FormatException(
          'Conflicting QA snapshots at the same time',
        );
      }
      final prior = latest[code];
      if (prior == null || record.capturedAtUtc.isAfter(prior.capturedAtUtc)) {
        latest[code] = record;
      }
    }
    latest.removeWhere((code, _) => withdrawn.contains(code));
    return BilLaunchQaReport._(
      source: source,
      asOfUtc: asOfUtc,
      consentingParticipants: latest.length,
      metrics: BilFirstUseMetrics.fromConsentedTraces(
        latest.values.map((record) => record.events!),
        asOfUtc: asOfUtc,
      ),
    );
  }

  /// Contains aggregate counts only. A zero denominator has no reported rate.
  Map<String, Object?> toJson() => {
    'schema': 'BIL_QA_LAUNCH_AGGREGATE_V1',
    'source': source.name,
    'as_of_utc': asOfUtc.toIso8601String(),
    'consenting_participants': consentingParticipants,
    'first_qualified_open': metrics.firstDayOpened,
    'first_meal_within_24h': _ratio(
      metrics.firstMealWithin24Hours,
      metrics.completed24HourWindows,
    ),
    'return_and_save_day_7': _ratio(
      metrics.returnedAndLoggedDay7,
      metrics.completedDay7Windows,
    ),
    'return_and_save_day_30': _ratio(
      metrics.returnedAndLoggedDay30,
      metrics.completedDay30Windows,
    ),
    'unavailable': {
      'store_net_proceeds': {
        'apple':
            'Missing settled App Store Connect Extended Partner Share, '
            'currency and Sale or Return rows for BIL products.',
        'google_play':
            'Missing Google Play Earnings Report charges, charge refunds, '
            'Google fees and fee refunds in the merchant currency.',
      },
      'billed_provider_cost': {
        for (final channel in ['voice', 'image', 'coach'])
          channel:
              'Missing reconciled provider billing for consented QA usage '
              'in this capability, including charged failures and credits.',
      },
      'trial_to_paid':
          'Missing distinct, consented trials with authoritative settled outcomes.',
      'voluntary_cancellation':
          'Missing separately collected, consented voluntary responses.',
      'failure_rate_and_p95':
          'Missing authorized operation outcomes and durations under a defined load.',
    },
  };

  static Map<String, num?> _ratio(int numerator, int denominator) => {
    'numerator': numerator,
    'denominator': denominator,
    'rate': denominator == 0 ? null : numerator / denominator,
  };
}
