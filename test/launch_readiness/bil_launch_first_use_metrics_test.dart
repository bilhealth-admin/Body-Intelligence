import 'package:body_intelligence_log/app/analytics/bil_launch_event.dart';
import 'package:body_intelligence_log/app/analytics/bil_launch_first_use_metrics.dart';
import 'package:body_intelligence_log/app/analytics/consented_launch_analytics_sink.dart';
import 'package:test/test.dart';

void main() {
  final opened = DateTime.utc(2026, 11, 26);
  final mature = opened.add(const Duration(hours: 24));

  test('24-hour conversion uses only completed windows', () {
    final recent = mature.subtract(const Duration(hours: 2));
    final metrics = BilFirstUseMetrics.fromConsentedTraces([
      [_open(opened), _meal(mature.subtract(const Duration(seconds: 1)))],
      [_open(opened), _meal(mature)],
      [_open(opened)],
      [_open(recent), _meal(recent)],
      [_meal(opened)],
      [_open(mature.add(const Duration(seconds: 1)))],
    ], asOfUtc: mature);

    expect(metrics.firstDayOpened, 4);
    expect(metrics.completed24HourWindows, 3);
    expect(metrics.firstMealWithin24Hours, 1);
  });

  test('deduplicates only within the trace and accepts same-tick saves', () {
    final metrics = BilFirstUseMetrics.fromConsentedTraces([
      [
        _meal(opened.add(const Duration(minutes: 50))),
        _open(opened.add(const Duration(minutes: 20))),
        _meal(opened),
        _open(opened),
        _meal(opened),
      ],
    ], asOfUtc: mature);

    expect(metrics.firstDayOpened, 1);
    expect(metrics.completed24HourWindows, 1);
    expect(metrics.firstMealWithin24Hours, 1);
  });

  test('an earlier meal is not counted as a post-open first commit', () {
    final metrics = BilFirstUseMetrics.fromConsentedTraces([
      [
        _open(opened),
        _meal(opened.subtract(const Duration(minutes: 1))),
        _meal(opened.add(const Duration(minutes: 1))),
      ],
      [_open(opened), _meal(mature.add(const Duration(minutes: 1)))],
    ], asOfUtc: mature);

    expect(metrics.completed24HourWindows, 2);
    expect(metrics.firstMealWithin24Hours, 0);
  });

  test(
    'implementation accepts only UTC and property-free first-use events',
    () {
      final traced = [
        [
          _open(opened),
          BilLaunchEvent(
            name: BilLaunchEventName.firstMealCommitted,
            occurredAt: opened,
            properties: const {'unrelatedField': 'private'},
          ),
        ],
        [_open(opened.toLocal()), _meal(opened)],
      ];
      final metrics = BilFirstUseMetrics.fromConsentedTraces(
        traced,
        asOfUtc: mature,
      );
      expect(metrics.firstDayOpened, 1);
      expect(metrics.completed24HourWindows, 1);
      expect(metrics.firstMealWithin24Hours, 0);
      expect(
        () => BilFirstUseMetrics.fromConsentedTraces(
          traced,
          asOfUtc: mature.toLocal(),
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'the existing gate blocks receipt before consent and after revoke',
    () async {
      var granted = false;
      final collector = _FixtureSink();
      final gate = ConsentedLaunchAnalyticsSink(
        consentGranted: () => granted,
        delegate: collector,
      );

      await gate.record(_open(opened));
      await gate.record(_meal(opened));
      expect(collector.events, isEmpty);

      granted = true;
      await gate.record(_open(opened));
      await expectLater(
        gate.record(
          BilLaunchEvent(
            name: BilLaunchEventName.firstMealCommitted,
            occurredAt: opened,
            properties: const {'scope': 'opaque-identifier'},
          ),
        ),
        throwsStateError,
      );
      expect(collector.events, hasLength(1));

      granted = false;
      await gate.record(_meal(opened));
      final metrics = BilFirstUseMetrics.fromConsentedTraces([
        collector.events,
      ], asOfUtc: mature);
      expect(metrics.completed24HourWindows, 1);
      expect(metrics.firstMealWithin24Hours, 0);
      expect(collector.events, hasLength(1));
      expect(collector.events.single.properties, isEmpty);
    },
  );

  group('return-and-save retention', () {
    final firstOpen = DateTime.utc(2026, 11, 26, 23, 45);
    final firstCommit = firstOpen.add(const Duration(minutes: 5));
    final day7 = DateTime.utc(2026, 12, 3);
    final day8 = DateTime.utc(2026, 12, 4);
    final day30 = DateTime.utc(2026, 12, 26);
    final day31 = DateTime.utc(2026, 12, 27);

    test('uses separate mature activated cohorts for D7 and D30', () {
      final newerOpen = firstOpen.add(const Duration(days: 19));
      final metrics = BilFirstUseMetrics.fromConsentedTraces([
        [
          _returnMeal(day30),
          _open(firstOpen),
          _returnMeal(day7),
          _meal(firstCommit),
          _returnMeal(day7),
          _open(firstOpen),
        ],
        [_open(firstOpen), _meal(firstCommit), _returnMeal(day30)],
        [_open(firstOpen), _meal(firstCommit)],
        [
          _open(newerOpen),
          _meal(newerOpen),
          _returnMeal(day7.add(const Duration(days: 19))),
        ],
        [_open(firstOpen), _returnMeal(day7), _returnMeal(day30)],
        [
          _open(firstOpen),
          _meal(firstOpen.add(const Duration(hours: 24))),
          _returnMeal(day7),
          _returnMeal(day30),
        ],
        [_returnMeal(day7)],
      ], asOfUtc: day31);

      expect(metrics.firstDayOpened, 6);
      expect(metrics.completed24HourWindows, 6);
      expect(metrics.firstMealWithin24Hours, 4);
      expect(metrics.completedDay7Windows, 4);
      expect(metrics.returnedAndLoggedDay7, 2);
      expect(metrics.completedDay30Windows, 3);
      expect(metrics.returnedAndLoggedDay30, 2);
    });

    test('uses exact UTC calendar days and waits for closing midnight', () {
      final lastOfDay7 = day8.subtract(const Duration(microseconds: 1));
      final lastOfDay30 = day31.subtract(const Duration(microseconds: 1));
      final traces = [
        [
          _open(firstOpen),
          _meal(firstCommit),
          _returnMeal(day7),
          _returnMeal(day30),
        ],
        [
          _open(firstOpen),
          _meal(firstCommit),
          _returnMeal(lastOfDay7),
          _returnMeal(lastOfDay30),
        ],
        [
          _open(firstOpen),
          _meal(firstCommit),
          _returnMeal(day7.subtract(const Duration(microseconds: 1))),
          _returnMeal(day8),
          _returnMeal(day30.subtract(const Duration(microseconds: 1))),
          _returnMeal(day31),
        ],
      ];

      BilFirstUseMetrics at(DateTime time) =>
          BilFirstUseMetrics.fromConsentedTraces(traces, asOfUtc: time);

      expect(at(lastOfDay7).completedDay7Windows, 0);
      expect(at(lastOfDay7).returnedAndLoggedDay7, 0);
      expect(at(day8).completedDay7Windows, 3);
      expect(at(day8).returnedAndLoggedDay7, 2);
      expect(at(lastOfDay30).completedDay30Windows, 0);
      expect(at(lastOfDay30).returnedAndLoggedDay30, 0);
      expect(at(day31).completedDay30Windows, 3);
      expect(at(day31).returnedAndLoggedDay30, 2);
    });

    test('does not substitute visits, milestones, or unqualified saves', () {
      final metrics = BilFirstUseMetrics.fromConsentedTraces([
        [
          _open(firstOpen),
          _meal(firstCommit),
          _open(day7),
          _meal(day7),
          _open(day30),
          _meal(day30),
          BilLaunchEvent(
            name: BilLaunchEventName.retainedDay7,
            occurredAt: day7,
          ),
          BilLaunchEvent(
            name: BilLaunchEventName.retainedDay30,
            occurredAt: day30,
          ),
        ],
      ], asOfUtc: day31);

      expect(metrics.completedDay7Windows, 1);
      expect(metrics.returnedAndLoggedDay7, 0);
      expect(metrics.completedDay30Windows, 1);
      expect(metrics.returnedAndLoggedDay30, 0);
    });

    test('ignores non-UTC and non-empty return-save events', () {
      final unsafe = BilLaunchEvent(
        name: BilLaunchEventName.returnVisitMealCommitted,
        occurredAt: day7,
        properties: const {'scope': 'opaque-identifier'},
      );
      final local = _returnMeal(day30.toLocal());
      final metrics = BilFirstUseMetrics.fromConsentedTraces([
        [_open(firstOpen), _meal(firstCommit), unsafe, local],
      ], asOfUtc: day31);

      expect(unsafe.privacySafe, isFalse);
      expect(local.privacySafe, isFalse);
      expect(metrics.completedDay7Windows, 1);
      expect(metrics.returnedAndLoggedDay7, 0);
      expect(metrics.completedDay30Windows, 1);
      expect(metrics.returnedAndLoggedDay30, 0);
    });

    test(
      'only approved return saves are delivered by the consent gate',
      () async {
        var granted = false;
        final collector = _FixtureSink();
        final gate = ConsentedLaunchAnalyticsSink(
          consentGranted: () => granted,
          delegate: collector,
        );

        await gate.record(_returnMeal(day7));
        expect(collector.events, isEmpty);
        granted = true;
        await gate.record(_open(firstOpen));
        await gate.record(_meal(firstCommit));
        await gate.record(_returnMeal(day7));
        granted = false;
        await gate.record(_returnMeal(day30));

        final metrics = BilFirstUseMetrics.fromConsentedTraces([
          collector.events,
        ], asOfUtc: day31);
        expect(collector.events, hasLength(3));
        expect(
          collector.events.every((event) => event.properties.isEmpty),
          isTrue,
        );
        expect(metrics.returnedAndLoggedDay7, 1);
        expect(metrics.returnedAndLoggedDay30, 0);
      },
    );
  });
}

BilLaunchEvent _open(DateTime time) =>
    BilLaunchEvent(name: BilLaunchEventName.firstDayOpened, occurredAt: time);

BilLaunchEvent _meal(DateTime time) => BilLaunchEvent(
  name: BilLaunchEventName.firstMealCommitted,
  occurredAt: time,
);

BilLaunchEvent _returnMeal(DateTime time) => BilLaunchEvent(
  name: BilLaunchEventName.returnVisitMealCommitted,
  occurredAt: time,
);

class _FixtureSink implements BilLaunchAnalyticsSink {
  final events = <BilLaunchEvent>[];

  @override
  Future<void> record(BilLaunchEvent event) async {
    events.add(event);
  }
}
