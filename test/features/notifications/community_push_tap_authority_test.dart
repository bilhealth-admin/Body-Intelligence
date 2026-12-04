import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/router/bil_community_notification_startup_gate.dart';
import 'package:body_intelligence_log/app/router/bil_external_route_navigator.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_operation.dart';
import 'package:body_intelligence_log/features/notifications/presentation/community_push_tap_feedback.dart';
import 'package:body_intelligence_log/features/notifications/services/bil_notification_navigation.dart';
import 'package:body_intelligence_log/features/notifications/services/community_push_service.dart';
import 'package:body_intelligence_log/features/notifications/services/community_push_tap_authority.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:yet_another_json_isolate/yet_another_json_isolate.dart';

import '../community/support/community_rewards_rpc_fixture.dart';

const _channel = MethodChannel('bil/verified-push-test');
const _outbox = '8c2d80b2-266c-4a7c-820e-a36b4ef9ac28';
const _hint = 'bil://community/chat/$rewardsOwnerA';
const _post = '/community/post/$rewardsOwnerB';
const _token = ' Exact synthetic native token with whitespace\t';

class _WidgetJson extends YAJsonIsolate {
  @override
  Future<Object?> decode(String input) async => jsonDecode(input);

  @override
  Future<String> encode(Object? input) async => jsonEncode(input);
}

class _Token implements PushTokenProvider {
  Future<String?>? held;
  int reads = 0;

  @override
  Future<String?> existingPermissionToken() {
    reads++;
    return held ?? Future<String?>.value(_token);
  }

  @override
  Future<String?> requestToken() =>
      throw StateError('May not request permission');

  @override
  Future<PushProviderCapability> capability() =>
      throw StateError('Unexpected capability call');

  @override
  Future<void> deleteToken() => throw StateError('Unexpected token deletion');
}

final class _Visit {
  _Visit({required String initial, required YAJsonIsolate isolate}) {
    router = GoRouter(
      navigatorKey: navigatorKey,
      initialLocation: initial,
      routes: [
        for (final route in [
          '/startup',
          '/dashboard',
          '/weekly-report',
          '/community',
          '/community/notifications',
          '/community/messages',
          '/community/chat/:id',
          '/community/post/:id',
        ])
          GoRoute(
            path: route,
            builder: (_, state) => Scaffold(body: Text(state.uri.path)),
          ),
      ],
    );
    client = SupabaseClient(
      'https://push-tap-fixture.invalid',
      'synthetic-fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      isolate: isolate,
      httpClient: CommunityOwnerHttpClient(
        MockClient((request) async {
          requests.add(request);
          if (holdRpc case final response?) return response;
          return http.Response(
            jsonEncode(receipt),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      ),
    );
    final authority = CommunityPushTapAuthority(client, tokenProvider: token);
    gate = BilCommunityNotificationStartupGate(
      router: router,
      readOwner: () => client.auth.currentUser?.id,
      ownerEvents: () => client.auth.onAuthStateChange.map(
        (event) => (
          owner: communityOwnerEventSession(
            event,
            client.auth.currentSession,
          )?.user.id,
          initial: event.event == AuthChangeEvent.initialSession,
        ),
      ),
      navigate: (route, _, {required coldHome}) => BilExternalRouteNavigator(
        router,
      ).open(route, coldCommunityTap: coldHome),
      verifyAndNavigate: (id, owner, {required coldHome}) => unawaited(
        authority.open(
          outboxId: id,
          owner: owner,
          visitIsCurrent: () => gate.canNavigateFor(owner),
          onUnavailable: () {
            unavailableCalls++;
            showCommunityPushTapUnavailable(navigatorKey.currentContext!);
          },
          navigate: (route) => BilExternalRouteNavigator(
            router,
          ).open(route, coldCommunityTap: coldHome),
        ),
      ),
    );
    addTearDown(() async {
      gate.cancel();
      router.dispose();
      await client.dispose();
      BilNotificationNavigation.resetForTesting();
      messenger.setMockMethodCallHandler(_channel, null);
    });
  }

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final token = _Token();
  final navigatorKey = GlobalKey<NavigatorState>();
  final requests = <http.Request>[];
  late final GoRouter router;
  late final SupabaseClient client;
  late final BilCommunityNotificationStartupGate gate;
  String? receipt = 'bil:/$_post';
  Future<http.Response>? holdRpc;
  int unavailableCalls = 0;

  Future<void> mount(
    WidgetTester tester, {
    Object? initial,
    Locale locale = const Locale('en'),
  }) async {
    await client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
      ),
    );
    await tester.pumpAndSettle();
    messenger.setMockMethodCallHandler(_channel, (_) async => initial);
    BilNotificationNavigation.configure(
      navigate: (route) {
        if (BilCommunityNotificationStartupGate.handles(route)) {
          gate.open(route);
        } else {
          BilExternalRouteNavigator(router).open(route);
        }
      },
    );
    await BilNotificationNavigation.initializeNativeRemoteTapBridge(
      platform: TargetPlatform.android,
      channel: _channel,
      verifyCommunityTap: gate.openVerified,
    );
  }

  Future<void> receive(Object envelope) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall('notificationTap', envelope)),
      null,
    );
  }

  Future<void> switchRoundTrip() async {
    for (final owner in [rewardsOwnerB, rewardsOwnerA]) {
      await client.auth.recoverSession(
        jsonEncode(RewardsRpcFixture.session(owner)),
      );
    }
  }
}

void main() {
  late _WidgetJson json;
  setUp(() async {
    json = _WidgetJson();
    await json.initialize();
  });
  tearDown(() => json.dispose());

  testWidgets(
    'cold provider payload waits for startup and uses only verified post receipt',
    (tester) async {
      final x = _Visit(initial: '/startup', isolate: json);
      await x.mount(
        tester,
        initial: [
          const {'deepLink': _hint, 'outboxId': _outbox},
        ],
      );
      expect(x.token.reads, 0);
      expect(x.requests, isEmpty);
      expect(find.text('/startup'), findsOneWidget);
      expect(BilNotificationNavigation.routeForPayload('bil:/$_post'), isNull);
      x.gate.approveStartupDestination('/dashboard', rewardsOwnerA);
      x.router.go('/dashboard');
      await tester.pumpAndSettle();
      expect(x.token.reads, 1);
      expect(x.requests, hasLength(1));
      expect(
        x.requests.single.url.path,
        '/rest/v1/rpc/bil_resolve_my_community_push_tap_v1',
      );
      expect(jsonDecode(x.requests.single.body), {
        'p_outbox_id': _outbox,
        'p_device_token_fingerprint': sha256
            .convert(utf8.encode(_token))
            .toString(),
      });
      expect(x.requests.single.body, isNot(contains(_token)));
      expect(find.text(_post), findsOneWidget);
      expect(find.text('/community/chat/$rewardsOwnerA'), findsNothing);
      expect(x.unavailableCalls, 0);
    },
  );

  testWidgets(
    'legacy opens inbox, authoritative errors and malformed IDs never use the hint',
    (tester) async {
      final x = _Visit(initial: '/dashboard', isolate: json);
      await x.mount(tester);
      await x.receive(_hint);
      await tester.pumpAndSettle();
      expect(find.text('/community/notifications'), findsOneWidget);
      expect(x.requests, isEmpty);
      x.router.go('/dashboard');
      await tester.pumpAndSettle();

      await x.receive(const {'deepLink': _hint, 'outboxId': ''});
      await tester.pumpAndSettle();
      expect(x.token.reads, 0);
      expect(x.unavailableCalls, 0);
      x.token.held = Future<String?>.value(null);
      await x.receive(const {'deepLink': _hint, 'outboxId': _outbox});
      await tester.pumpAndSettle();
      expect(x.requests, isEmpty);
      expect(find.text('/dashboard'), findsOneWidget);
      expect(x.unavailableCalls, 1);
      x.token.held = null;
      x.receipt = null;
      await x.receive(const {'deepLink': _hint, 'outboxId': _outbox});
      await tester.pumpAndSettle();
      expect(x.requests, hasLength(1));
      expect(find.text('/dashboard'), findsOneWidget);
      expect(find.text('/community/notifications'), findsNothing);
      expect(x.unavailableCalls, 2);

      await x.receive(const {
        'deepLink': 'bil://weekly-report',
        'outboxId': _outbox,
      });
      await tester.pumpAndSettle();
      expect(find.text('/weekly-report'), findsOneWidget);
      expect(x.requests, hasLength(1));
    },
  );

  testWidgets('expired and denied taps share one localized generic notice', (
    tester,
  ) async {
    final x = _Visit(initial: '/dashboard', isolate: json);
    await x.mount(tester, locale: const Locale('ar'));
    x.receipt = null;
    await x.receive(const {'deepLink': _hint, 'outboxId': _outbox});
    await tester.pumpAndSettle();
    expect(find.text('هذا الإشعار غير متاح.'), findsOneWidget);
    expect(find.text('/dashboard'), findsOneWidget);
    expect(x.unavailableCalls, 1);

    x.holdRpc = Future.value(
      http.Response('{"message":"synthetic private error details"}', 403),
    );
    await x.receive(const {'deepLink': _hint, 'outboxId': _outbox});
    await tester.pumpAndSettle();
    expect(x.unavailableCalls, 2);
    expect(find.text('هذا الإشعار غير متاح.'), findsOneWidget);
    expect(
      find.textContaining('synthetic private error details'),
      findsNothing,
    );
    expect(find.text('/community/chat/$rewardsOwnerA'), findsNothing);
  });

  testWidgets('account A-B-A also retires an unavailable RPC result', (
    tester,
  ) async {
    final x = _Visit(initial: '/dashboard', isolate: json);
    await x.mount(tester);
    final rpc = Completer<http.Response>();
    x.holdRpc = rpc.future;
    await x.receive(const {'deepLink': _hint, 'outboxId': _outbox});
    await tester.pump();
    expect(x.requests, hasLength(1));
    await x.switchRoundTrip();
    await tester.pump();
    rpc.complete(
      http.Response(
        'null',
        200,
        headers: {'content-type': 'application/json'},
        request: x.requests.single,
      ),
    );
    await tester.pumpAndSettle();
    expect(x.unavailableCalls, 0);
    expect(
      find.byKey(const Key('verified-community-notification-unavailable')),
      findsNothing,
    );
    expect(find.text('/dashboard'), findsOneWidget);
  });

  for (final tokenPhase in [true, false]) {
    testWidgets(
      'account A-B-A retires a tap during ${tokenPhase ? 'token read' : 'RPC'}',
      (tester) async {
        final x = _Visit(initial: '/dashboard', isolate: json);
        await x.mount(tester);
        final token = Completer<String?>();
        final rpc = Completer<http.Response>();
        if (tokenPhase) {
          x.token.held = token.future;
        } else {
          x.holdRpc = rpc.future;
        }
        await x.receive(const {'deepLink': _hint, 'outboxId': _outbox});
        await tester.pump();
        expect(x.token.reads, 1);
        expect(x.requests, hasLength(tokenPhase ? 0 : 1));
        await x.switchRoundTrip();
        await tester.pump();
        token.complete(_token);
        rpc.complete(
          http.Response(
            jsonEncode('bil:/$_post'),
            200,
            headers: {'content-type': 'application/json'},
            request: tokenPhase ? null : x.requests.single,
          ),
        );
        await tester.pumpAndSettle();
        expect(x.requests, hasLength(tokenPhase ? 0 : 1));
        expect(find.text(_post), findsNothing);
        expect(find.text('/dashboard'), findsOneWidget);
        expect(x.unavailableCalls, 0);
      },
    );
  }
}
