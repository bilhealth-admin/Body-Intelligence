import 'dart:convert';

import 'package:body_intelligence_log/app/analytics/bil_launch_event.dart';
import 'package:body_intelligence_log/app/analytics/bil_launch_qa_report.dart';
import 'package:flutter_test/flutter_test.dart';

const _a = 'qa_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _b = 'qa_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _c = 'qa_cccccccccccccccccccccccccccccccc';
const _d = 'qa_dddddddddddddddddddddddddddddddd';

void main() {
  final cutoff = DateTime.utc(2026, 12, 1, 12);
  final first = DateTime.utc(2026, 10, 15, 8);
  const synthetic = BilLaunchQaSource.syntheticQa;
  const device = BilLaunchQaSource.deviceQa;

  BilLaunchEvent event(BilLaunchEventName name, DateTime at) =>
      BilLaunchEvent(name: name, occurredAt: at);

  BilLaunchQaRecord snapshot(
    String code,
    List<BilLaunchEvent> events, {
    DateTime? captured,
    BilLaunchQaSource source = synthetic,
  }) => BilLaunchQaRecord.snapshot(
    source: source,
    participantCode: code,
    capturedAtUtc: captured ?? cutoff,
    events: events,
  );

  final activated = [
    event(BilLaunchEventName.firstDayOpened, first),
    event(
      BilLaunchEventName.firstMealCommitted,
      first.add(const Duration(hours: 1)),
    ),
  ];

  test('QA snapshots deduplicate, separate sources and honor withdrawals', () {
    final older = snapshot(
      _a,
      activated,
      captured: first.add(const Duration(days: 2)),
    );
    final latest = snapshot(_a, [
      ...activated,
      event(
        BilLaunchEventName.returnVisitMealCommitted,
        first.add(const Duration(days: 7)),
      ),
      event(
        BilLaunchEventName.returnVisitMealCommitted,
        first.add(const Duration(days: 30)),
      ),
    ]);
    final withdrawn = BilLaunchQaRecord.fromJson({
      ...snapshot(_b, activated).toJson(),
      'captured_at_utc': cutoff.add(const Duration(days: 2)).toIso8601String(),
      'consent': 'withdrawn',
      'trace': null,
    });
    final recent = cutoff.subtract(const Duration(hours: 6));
    final partial = cutoff.subtract(const Duration(days: 12));
    final records = [
      latest,
      BilLaunchQaRecord.fromJson(latest.toJson()),
      older,
      snapshot(_b, activated),
      withdrawn,
      snapshot(_c, [
        event(BilLaunchEventName.firstDayOpened, partial),
        event(BilLaunchEventName.firstMealCommitted, partial),
      ]),
      snapshot(_d, [event(BilLaunchEventName.firstDayOpened, recent)]),
      snapshot(_a, activated, source: device),
    ];
    final report = BilLaunchQaReport.aggregate(
      records,
      source: synthetic,
      asOfUtc: cutoff,
    );
    expect(report.consentingParticipants, 3);
    expect(report.metrics.firstDayOpened, 3);
    expect(report.metrics.firstMealWithin24Hours, 2);
    expect(report.metrics.completed24HourWindows, 2);
    expect(report.metrics.returnedAndLoggedDay7, 1);
    expect(report.metrics.completedDay7Windows, 2);
    expect(report.metrics.returnedAndLoggedDay30, 1);
    expect(report.metrics.completedDay30Windows, 1);
    final aggregate = jsonEncode(report.toJson());
    expect(aggregate, isNot(contains('qa_aaaaaaaa')));
    expect(aggregate, contains('Extended Partner Share'));
    expect(aggregate, contains('charge refunds'));
    expect(aggregate, contains('charged failures'));
    expect(
      BilLaunchQaReport.aggregate(
        records,
        source: device,
        asOfUtc: cutoff,
      ).consentingParticipants,
      1,
    );
  });

  test('reports no rate before the denominator matures', () {
    final time = cutoff.subtract(const Duration(hours: 1));
    final report = BilLaunchQaReport.aggregate(
      [
        snapshot(_a, [event(BilLaunchEventName.firstDayOpened, time)]),
      ],
      source: synthetic,
      asOfUtc: cutoff,
    );
    expect(report.toJson()['first_meal_within_24h'], {
      'numerator': 0,
      'denominator': 0,
      'rate': null,
    });
    expect(report.toJson()['return_and_save_day_30'], {
      'numerator': 0,
      'denominator': 0,
      'rate': null,
    });
  });

  test(
    'unknown consent, health payload, and tied conflicting snapshots fail closed',
    () {
      final record = snapshot(_a, activated);
      final json = record.toJson();
      expect(
        () => BilLaunchQaRecord.fromJson({...json, 'consent': 'unknown'}),
        throwsFormatException,
      );
      expect(
        () => BilLaunchQaRecord.fromJson({
          ...json,
          'participant_code': 'email@example.test',
        }),
        throwsFormatException,
      );
      expect(
        () => BilLaunchQaRecord.fromJson({
          ...json,
          'trace': {
            'schema': 'BIL_QA_FOOD_LOG_TRACE_V1',
            'events': [
              {
                'name': 'firstDayOpened',
                'at': first.toIso8601String(),
                'food': 'x',
              },
            ],
          },
        }),
        throwsFormatException,
      );
      expect(
        () => BilLaunchQaReport.aggregate(
          [
            record,
            snapshot(_a, [activated.first]),
          ],
          source: synthetic,
          asOfUtc: cutoff,
        ),
        throwsFormatException,
      );
    },
  );
}
