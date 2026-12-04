import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/app/router/bil_community_notification_startup_gate.dart';
import 'package:body_intelligence_log/app/router/bil_external_route_navigator.dart';
import 'package:body_intelligence_log/app/router/bil_safe_return_button.dart';
import 'package:body_intelligence_log/features/community/presentation/community_return_button.dart';
import 'package:body_intelligence_log/features/notifications/domain/community_deep_link.dart';
import 'package:body_intelligence_log/features/notifications/services/bil_notification_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _peer = '8c2d80b2-266c-4a7c-820e-a36b4ef9ac28';

Future<GoRouter> _mount(WidgetTester tester, String initial) async {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/startup',
        builder: (_, _) =>
            const Scaffold(body: Text('Startup', key: Key('startup'))),
      ),
      GoRoute(
        path: '/dashboard',
        builder: (_, _) => const Scaffold(body: Text('Home', key: Key('home'))),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) =>
            const Scaffold(body: Text('Settings', key: Key('settings'))),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) =>
            const Scaffold(body: Text('Sign in', key: Key('login'))),
      ),
      for (final path in <String>[
        '/account-gateway',
        '/account-data-conflict',
        '/onboarding',
        '/profile-settings',
      ])
        GoRoute(
          path: path,
          builder: (_, _) => Scaffold(body: Text(path, key: Key(path))),
        ),
      GoRoute(
        path: '/connected-health',
        builder: (_, _) => const Scaffold(
          body: Text('Health Connect', key: Key('connected-health')),
        ),
      ),
      GoRoute(
        path: '/community',
        builder: (_, _) =>
            const Scaffold(body: Text('Community', key: Key('community'))),
      ),
      for (final path in <String>[
        '/community/messages',
        '/community/connections',
        '/community/notifications',
      ])
        GoRoute(
          path: path,
          builder: (_, state) => Scaffold(
            appBar: AppBar(leading: const CommunityReturnButton()),
            body: Text(state.uri.path, key: const Key('destination')),
          ),
        ),
      GoRoute(
        path: '/community/chat/:userId',
        builder: (_, state) => Scaffold(
          appBar: AppBar(
            leading: const CommunityReturnButton(
              fallbackLocation: '/community/messages',
            ),
          ),
          body: Text(state.uri.path, key: const Key('destination')),
        ),
      ),
      GoRoute(
        path: '/legal/privacy',
        builder: (_, _) => Scaffold(
          appBar: AppBar(
            leading: const BilSafeReturnButton(fallbackLocation: '/settings'),
          ),
          body: const Text('Privacy'),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return router;
}

class _NotificationVisit {
  _NotificationVisit(GoRouter router, {String? initialOwner})
    : owner = initialOwner {
    gate = BilCommunityNotificationStartupGate(
      router: router,
      readOwner: () => owner,
      ownerEvents: () => events.stream,
      navigate: (route, owner, {required coldHome}) {
        opened.add((route, owner));
        BilExternalRouteNavigator(
          router,
        ).open(route, coldCommunityTap: coldHome);
      },
    );
    addTearDown(() async {
      gate.cancel();
      await events.close();
    });
  }

  late final BilCommunityNotificationStartupGate gate;
  final events = StreamController<BilNotificationOwnerEvent>.broadcast();
  final opened = <(String, String)>[];
  String? owner;

  void changeOwner(String? next, {bool initial = false}) {
    owner = next;
    events.add((owner: next, initial: initial));
  }
}

void main() {
  testWidgets(
    'cold Community tap waits for the original startup and restores Inbox Back',
    (tester) async {
      final router = await _mount(tester, '/startup');
      final visit = _NotificationVisit(router);
      const route = '/community/chat/$_peer';
      visit.gate.open(route);
      await tester.pump();
      expect(find.byKey(const Key('startup')), findsOneWidget);
      expect(visit.opened, isEmpty);

      visit.changeOwner('account-a', initial: true);
      await tester.pump();
      expect(find.byKey(const Key('startup')), findsOneWidget);
      expect(visit.opened, isEmpty);
      visit.gate.approveStartupDestination('/dashboard', 'account-a');
      router.go('/dashboard');
      await tester.pumpAndSettle();
      expect(visit.opened, [(route, 'account-a')]);
      expect(find.text(route), findsOneWidget);
      await tester.tap(find.byKey(const Key('community-safe-return')));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/community/messages',
      );
    },
  );

  for (final startupDestination in <String>[
    '/onboarding',
    '/account-gateway',
    '/account-data-conflict',
    '/profile-settings',
  ]) {
    testWidgets('cold Community tap yields to $startupDestination', (
      tester,
    ) async {
      final router = await _mount(tester, '/startup');
      final visit = _NotificationVisit(router, initialOwner: 'account-a');
      visit.gate.open('/community/connections');
      visit.gate.approveStartupDestination(startupDestination, 'account-a');
      router.go(startupDestination);
      await tester.pumpAndSettle();
      expect(visit.opened, isEmpty);
      expect(find.byKey(Key(startupDestination)), findsOneWidget);
      router.go('/dashboard');
      await tester.pumpAndSettle();
      expect(visit.opened, isEmpty);
    });
  }

  testWidgets('account changes A to B to A retire a pending cold tap', (
    tester,
  ) async {
    final router = await _mount(tester, '/startup');
    final visit = _NotificationVisit(router, initialOwner: 'account-a');
    visit.gate.open('/community/chat/$_peer');
    visit.changeOwner('account-b');
    visit.changeOwner('account-a');
    await tester.pump();
    visit.gate.approveStartupDestination('/dashboard', 'account-a');
    router.go('/dashboard');
    await tester.pumpAndSettle();
    expect(visit.opened, isEmpty);
    expect(find.byKey(const Key('home')), findsOneWidget);
  });

  testWidgets(
    'a different notification opening Home cannot release a startup tap',
    (tester) async {
      final router = await _mount(tester, '/startup');
      final visit = _NotificationVisit(router, initialOwner: 'account-a');
      visit.gate.open('/community/chat/$_peer');
      BilExternalRouteNavigator(router).open('/dashboard');
      await tester.pumpAndSettle();
      expect(visit.opened, isEmpty);
      expect(find.byKey(const Key('home')), findsOneWidget);
    },
  );

  testWidgets(
    'a pending tap without a restored owner cannot follow a later sign-in',
    (tester) async {
      final router = await _mount(tester, '/startup');
      final visit = _NotificationVisit(router);
      visit.gate.open('/community/chat/$_peer');
      visit.changeOwner(null, initial: true);
      visit.changeOwner('account-b');
      await tester.pump();
      visit.gate.approveStartupDestination('/dashboard', 'account-b');
      router.go('/dashboard');
      await tester.pumpAndSettle();
      expect(visit.opened, isEmpty);
    },
  );

  testWidgets(
    'warm signed-in notification still returns to the preceding page',
    (tester) async {
      final router = await _mount(tester, '/settings');
      final visit = _NotificationVisit(router, initialOwner: 'account-a');
      const route = '/community/connections';
      visit.gate.open(route);
      await tester.pumpAndSettle();
      expect(visit.opened, [(route, 'account-a')]);
      await tester.tap(find.byKey(const Key('community-safe-return')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings')), findsOneWidget);
      router.go('/login');
      await tester.pumpAndSettle();
      visit.gate.open(route);
      await tester.pumpAndSettle();
      expect(visit.opened, [(route, 'account-a')]);
      expect(find.byKey(const Key('login')), findsOneWidget);
    },
  );

  test(
    'public invites and local health actions keep their existing pathway',
    () {
      expect(
        BilCommunityNotificationStartupGate.handles('/community/invite/token'),
        isFalse,
      );
      expect(
        BilCommunityNotificationStartupGate.handles('/daily-log?focus=meal'),
        isFalse,
      );
      expect(
        BilCommunityNotificationStartupGate.handles('/intelligence-center'),
        isFalse,
      );
    },
  );

  testWidgets('cold private message notification goes Back to Inbox', (
    tester,
  ) async {
    final router = await _mount(tester, '/startup');
    final raw = 'bil://community/chat/$_peer';
    final destination = BilNotificationNavigation.routeForPayload(raw);
    expect(destination, '/community/chat/$_peer');

    BilExternalRouteNavigator(router).open(destination!);
    await tester.pumpAndSettle();
    // go_router's RouteInformationProvider describes the declarative parent
    // after an imperative push; assert the actually mounted destination.
    expect(
      tester.widget<Text>(find.byKey(const Key('destination'))).data,
      destination,
    );
    expect(router.canPop(), isTrue);
    expect(find.byKey(const Key('community-safe-return')), findsOneWidget);

    await tester.tap(find.byKey(const Key('community-safe-return')));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/community/messages',
    );

    await tester.tap(find.byKey(const Key('community-safe-return')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/dashboard');
  });

  testWidgets('cold friend acceptance goes Back to Community', (tester) async {
    final router = await _mount(tester, '/startup');
    final route = CommunityDeepLink.routeFor(
      Uri.parse('bil://community/connections'),
    );
    expect(route, '/community/connections');
    BilExternalRouteNavigator(router).open(route!);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('community-safe-return')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/community');
  });

  testWidgets('cold Community activity opens with a working Back action', (
    tester,
  ) async {
    final router = await _mount(tester, '/startup');
    BilExternalRouteNavigator(router).open('/community/notifications');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('community-safe-return')), findsOneWidget);
    await tester.tap(find.byKey(const Key('community-safe-return')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/community');
  });

  testWidgets('warm notification returns to the actual prior screen', (
    tester,
  ) async {
    final router = await _mount(tester, '/settings');
    BilExternalRouteNavigator(router).open('/community/connections');
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('destination'))).data,
      '/community/connections',
    );
    expect(router.canPop(), isTrue);
    await tester.tap(find.byKey(const Key('community-safe-return')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/settings');
  });

  testWidgets('warm links open an underlying declarative route again', (
    tester,
  ) async {
    final router = await _mount(tester, '/settings');
    BilExternalRouteNavigator(router).open('/community/connections');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('destination')), findsOneWidget);

    // The route-information URI remains /settings after this imperative push.
    expect(router.routeInformationProvider.value.uri.path, '/settings');
    BilExternalRouteNavigator(router).open('/settings');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings')), findsOneWidget);
  });

  testWidgets('warm auth links replace an imperative route over login', (
    tester,
  ) async {
    final router = await _mount(tester, '/login');
    BilExternalRouteNavigator(router).open('/connected-health');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('connected-health')), findsOneWidget);

    // The app is visibly on Health Connect, but the declarative URI is /login.
    expect(router.routeInformationProvider.value.uri.path, '/login');
    BilExternalRouteNavigator(router).open('/login');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login')), findsOneWidget);
    expect(find.byKey(const Key('connected-health')), findsNothing);
  });

  testWidgets('warm private message returns to Community updates', (
    tester,
  ) async {
    final router = await _mount(tester, '/community/notifications');
    BilExternalRouteNavigator(router).open('/community/chat/$_peer');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-safe-return')));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/community/notifications',
    );
  });

  testWidgets('root Inbox, without any history, returns to Home', (
    tester,
  ) async {
    final router = await _mount(tester, '/community/messages');
    expect(router.canPop(), isFalse);
    await tester.tap(find.byKey(const Key('community-safe-return')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/dashboard');
  });

  testWidgets('direct legal link has a safe Back destination', (tester) async {
    final router = await _mount(tester, '/startup');
    BilExternalRouteNavigator(router).open('/legal/privacy');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bil-safe-return')), findsOneWidget);
    await tester.tap(find.byKey(const Key('bil-safe-return')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/dashboard');
  });

  testWidgets('root legal page returns to Settings even without history', (
    tester,
  ) async {
    final router = await _mount(tester, '/legal/privacy');
    expect(router.canPop(), isFalse);
    await tester.tap(find.byKey(const Key('bil-safe-return')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/settings');
  });

  testWidgets('invalid external paths and duplicate taps do not navigate', (
    tester,
  ) async {
    final router = await _mount(tester, '/settings');
    final nav = BilExternalRouteNavigator(router);
    for (final path in <String>[
      'https://bad.invalid/steal',
      '//bad.invalid/steal',
      'bil://community/messages',
      '/settings#untrusted',
    ]) {
      nav.open(path);
    }
    nav.open('/settings');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/settings');
    expect(router.canPop(), isFalse);
  });

  testWidgets(
    'all declared external screen aliases have a cold-launch return path',
    (tester) async {
      final links = File(
        'lib/features/notifications/domain/community_deep_link.dart',
      ).readAsStringSync();
      final start = links.indexOf('static const _appAliases');
      final end = links.indexOf('  };', start);
      expect(start, greaterThanOrEqualTo(0));
      expect(end, greaterThan(start));
      final aliases = <String>{
        for (final match in RegExp(
          r"'[^']+':\s*'([^']+)'",
        ).allMatches(links.substring(start, end)))
          match.group(1)!,
      };
      expect(aliases.length, greaterThanOrEqualTo(45));

      final destinations = <String>{
        '/startup',
        '/dashboard',
        '/community',
        '/community/messages',
        ...aliases,
      };
      final router = GoRouter(
        initialLocation: '/startup',
        routes: [
          for (final route in destinations)
            GoRoute(
              path: route,
              builder: (_, state) =>
                  Scaffold(appBar: AppBar(), body: Text(state.uri.path)),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      for (final route in aliases) {
        router.go('/startup');
        await tester.pumpAndSettle();
        BilExternalRouteNavigator(router).open(route);
        await tester.pumpAndSettle();
        expect(
          find.text(route),
          findsOneWidget,
          reason: 'External destination did not render: $route',
        );
        if (route != '/dashboard' && route != '/community') {
          expect(
            router.canPop(),
            isTrue,
            reason: 'No previous screen after cold external link: $route',
          );
          router.pop();
          await tester.pumpAndSettle();
          expect(
            router.routeInformationProvider.value.uri.path,
            route.startsWith('/community/') ? '/community' : '/dashboard',
            reason: 'Wrong return destination for external link: $route',
          );
        }
      }
    },
  );
}
