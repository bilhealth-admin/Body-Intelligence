import 'package:body_intelligence_log/features/connected_health/connected_health_model.dart';
import 'package:body_intelligence_log/features/connected_health/widgets/connected_health_access_status.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_health_access_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ConnectedHealthSnapshot _snapshot({
  required ConnectedHealthStatus status,
  required bool? bilRequest,
  bool? androidGrant,
  List<ConnectedHealthSignalView> signals = const [],
}) => ConnectedHealthSnapshot(
  status: status,
  platformSource: null,
  availableSources: const [],
  signals: signals,
  importedCount: signals.length,
  lastSyncAt: null,
  failureCode: null,
  bilReadRequestRecorded: bilRequest,
  androidReadPermissionGranted: androidGrant,
);

Widget _host({
  required ConnectedHealthSnapshot snapshot,
  required bool isIos,
  required Future<void> Function() onReview,
  required Future<void> Function() onRefresh,
}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: ConnectedHealthAccessStatus(
        snapshot: snapshot,
        isIos: isIos,
        isAndroid: !isIos,
        onReviewAccess: onReview,
        onRefresh: onRefresh,
      ),
    ),
  ),
);

void main() {
  test('access status copy covers every supported release locale', () {
    expect(HealthAccessStatusCopy.balanced, isTrue);
    expect(
      HealthAccessStatusCopy.resolve('Apple Watch via Apple Health', 'ar'),
      'Apple Watch عبر Apple Health',
    );
    expect(
      HealthAccessStatusCopy.resolve('Android via Health Connect', 'ar'),
      'Android عبر Health Connect',
    );
  });

  testWidgets('iOS no-data state remains indeterminate and review is manual', (
    tester,
  ) async {
    var reviews = 0;
    var refreshes = 0;
    await tester.pumpWidget(
      _host(
        snapshot: _snapshot(
          status: ConnectedHealthStatus.authorizationRequested,
          bilRequest: true,
        ),
        isIos: true,
        onReview: () async {
          reviews += 1;
        },
        onRefresh: () async {
          refreshes += 1;
        },
      ),
    );

    expect(
      find.textContaining('Apple Health does not tell BIL'),
      findsOneWidget,
    );
    expect(find.textContaining('No recent readings'), findsOneWidget);
    expect(find.textContaining('BIL recorded a read request'), findsOneWidget);
    expect(find.text('Apple Watch via Apple Health'), findsOneWidget);
    expect(find.textContaining('denied'), findsNothing);
    expect(find.textContaining('granted'), findsNothing);

    await tester.tap(find.byKey(const Key('connected-health-review-access')));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('connected-health-refresh-access-status')),
    );
    await tester.pump();
    expect(reviews, 1);
    expect(refreshes, 1);
  });

  testWidgets('iOS readings do not disclose per-type read grants', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        snapshot: _snapshot(
          status: ConnectedHealthStatus.synchronized,
          bilRequest: true,
          signals: [
            ConnectedHealthSignalView(
              key: 'steps',
              value: 42,
              unit: 'count',
              source: 'Apple Watch',
              observedAt: DateTime(2026),
              confidence: 1,
            ),
          ],
        ),
        isIos: true,
        onReview: () async {},
        onRefresh: () async {},
      ),
    );

    expect(
      find.textContaining('Apple Health does not tell BIL'),
      findsOneWidget,
    );
    expect(
      find.textContaining('BIL has received health readings'),
      findsOneWidget,
    );
    expect(find.text('Apple Watch via Apple Health'), findsOneWidget);
  });

  testWidgets('Android no grant and received readings are separate states', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        snapshot: _snapshot(
          status: ConnectedHealthStatus.permissionDenied,
          bilRequest: true,
          androidGrant: false,
        ),
        isIos: false,
        onReview: () async {},
        onRefresh: () async {},
      ),
    );

    expect(find.textContaining('BIL recorded a read request'), findsOneWidget);
    expect(
      find.textContaining('Health Connect reports no current read permissions'),
      findsOneWidget,
    );
    expect(find.text('Android via Health Connect'), findsOneWidget);
  });

  testWidgets('Android confirmed permission can coexist with no readings', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        snapshot: _snapshot(
          status: ConnectedHealthStatus.ready,
          bilRequest: true,
          androidGrant: true,
        ),
        isIos: false,
        onReview: () async {},
        onRefresh: () async {},
      ),
    );

    expect(
      find.textContaining(
        'Health Connect confirmed at least one read permission',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('No recent readings'), findsOneWidget);
    expect(find.textContaining('BIL has not recorded'), findsNothing);
  });

  testWidgets(
    'Android without a BIL request leaves platform access unconfirmed',
    (tester) async {
      await tester.pumpWidget(
        _host(
          snapshot: _snapshot(
            status: ConnectedHealthStatus.permissionRequired,
            bilRequest: false,
            androidGrant: false,
          ),
          isIos: false,
          onReview: () async {},
          onRefresh: () async {},
        ),
      );

      expect(
        find.textContaining('BIL needs explicit permission'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Health Connect reports no current read permissions',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Android system grant stays separate from BIL request state', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        snapshot: _snapshot(
          status: ConnectedHealthStatus.permissionRequired,
          bilRequest: false,
          androidGrant: true,
        ),
        isIos: false,
        onReview: () async {},
        onRefresh: () async {},
      ),
    );

    expect(
      find.textContaining('BIL needs explicit permission'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Health Connect confirmed at least one read permission',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Android syncing state does not claim permission is confirmed', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        snapshot: _snapshot(
          status: ConnectedHealthStatus.syncing,
          bilRequest: true,
          androidGrant: true,
        ),
        isIos: false,
        onReview: () async {},
        onRefresh: () async {},
      ),
    );

    expect(
      find.textContaining('Health Connect access is being checked'),
      findsOneWidget,
    );
    expect(
      find.textContaining('confirmed at least one read permission'),
      findsNothing,
    );
  });
}
