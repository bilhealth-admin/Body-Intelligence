part of 'notification_delivery_release_contract_test.dart';

const _quietRead = '/rest/v1/rpc/bil_get_my_community_push_quiet_hours_v1';
const _quietWrite = '/rest/v1/rpc/bil_set_my_community_push_quiet_hours_v1';
const _communityQuietSwitch = Key('community-push-quiet-hours-switch');

class _QuietJson extends YAJsonIsolate {
  @override
  Future<Object?> decode(String input) async => jsonDecode(input);

  @override
  Future<String> encode(Object? input) async => jsonEncode(input);
}

class _QuietServer {
  _QuietServer() {
    client = SupabaseClient(
      'https://quiet-hours-fixture.invalid',
      'synthetic-fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      isolate: _QuietJson(),
      httpClient: CommunityOwnerHttpClient(MockClient(_respond)),
    );
    addTearDown(client.dispose);
  }

  late final SupabaseClient client;
  CommunityPushQuietHoursService get service =>
      CommunityPushQuietHoursService(client);
  final calls = <http.Request>[];
  Map<String, Object> saved = {
    'enabled': false,
    'start_minute': 1320,
    'end_minute': 420,
    'revision': 0,
  };
  String? unsupported;
  bool denyNextWrite = false;
  Completer<void>? readEntered;
  Completer<void>? releaseRead;

  Future<http.Response> _respond(http.Request request) async {
    calls.add(request);
    final path = request.url.path;
    expect(path, anyOf(_quietRead, _quietWrite));
    expect(request.method, 'POST');
    final capturedToken = client.auth.currentSession?.accessToken;
    expect(capturedToken, isNotNull);
    expect(
      request.headers['authorization'] == 'Bearer $capturedToken',
      isTrue,
      reason:
          'Quiet hours use the authenticated owner token in the HTTP request',
    );
    if (unsupported case final code?) {
      return _reply(request, 404, {'code': code, 'message': 'Missing RPC'});
    }
    if (path == _quietRead && readEntered != null) {
      readEntered!.complete();
      await releaseRead!.future;
    }
    if (path == _quietWrite) {
      if (denyNextWrite) {
        denyNextWrite = false;
        return _reply(request, 409, {
          'code': '40001',
          'message': 'Stale revision',
        });
      }
      final params = jsonDecode(request.body) as Map<String, dynamic>;
      saved = {
        'enabled': params['p_enabled'] as bool,
        'start_minute': params['p_start_minute'] as int,
        'end_minute': params['p_end_minute'] as int,
        'revision': (saved['revision']! as int) + 1,
      };
    }
    return _reply(request, 200, saved);
  }

  static http.Response _reply(
    http.Request request,
    int status,
    Map<String, Object> body,
  ) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
    request: request,
  );
}

Future<void> _reachQuietSettingsControl(
  WidgetTester tester,
  Finder control, {
  bool backwards = false,
}) async {
  final scrollable = find.byWidgetPredicate(
    (widget) => widget is Scrollable && widget.axis == Axis.vertical,
  );
  expect(scrollable, findsOneWidget);
  final position = tester.state<ScrollableState>(scrollable).position;
  final maxScrolls =
      60 +
      ((position.maxScrollExtent + position.viewportDimension) / 140).ceil();
  final target = control.hitTestable();
  await tester.scrollUntilVisible(
    target,
    backwards ? -160 : 160,
    scrollable: scrollable,
    maxScrolls: maxScrolls,
  );
  await tester.pumpAndSettle();
  expect(target, findsOneWidget);
  expect(tester.takeException(), isNull);
}

void _addCommunityQuietHoursTests() {
  _settingsTestWidgets('community quiet hours are isolated from daily hours', (
    tester,
  ) async {
    _installPlatform();
    final server = _QuietServer();
    await server.client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    final push = _HostCommunityPushGateway(enabled: true);
    await _mountSettings(
      tester,
      language: 'en',
      push: push,
      quietHours: server.service,
    );
    final community = find.byKey(_communityQuietSwitch);
    await _reachSettingsRow(tester, community);
    expect(tester.widget<SwitchListTile>(community).value, isFalse);
    final daily = find.widgetWithText(
      SwitchListTile,
      'Quiet hours for daily reminders',
    );
    await _reachSettingsRow(tester, daily);
    await tester.tap(_toggleTarget(daily));
    await tester.pumpAndSettle();
    expect(server.calls.map((call) => call.url.path), [_quietRead]);
    expect(push.syncCalls, 0);

    final communitySwitch = _toggleTarget(community);
    await _reachQuietSettingsControl(tester, communitySwitch, backwards: true);
    expect(tester.getSize(community).height, greaterThanOrEqualTo(48));
    await tester.tap(communitySwitch);
    await tester.pumpAndSettle();
    expect(server.calls.map((call) => call.url.path), [
      _quietRead,
      _quietWrite,
    ]);
    expect(jsonDecode(server.calls.last.body), {
      'p_enabled': true,
      'p_start_minute': 1320,
      'p_end_minute': 420,
      'p_expected_revision': 0,
    });
    expect(tester.widget<SwitchListTile>(community).value, isTrue);
    expect(
      (await NotificationDeliveryPreferencesStore().load()).quietHoursEnabled,
      isTrue,
    );
    expect(push.syncCalls, 0);

    server
      ..denyNextWrite = true
      ..saved = {
        'enabled': true,
        'start_minute': 1260,
        'end_minute': 480,
        'revision': 2,
      };
    await tester.tap(_toggleTarget(community));
    await tester.pumpAndSettle();
    expect(server.calls.map((call) => call.url.path), [
      _quietRead,
      _quietWrite,
      _quietWrite,
      _quietRead,
    ]);
    expect(tester.widget<SwitchListTile>(community).value, isTrue);
    expect(find.text('Could not save changes.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  _settingsTestWidgets('legacy cloud leaves community categories available', (
    tester,
  ) async {
    _installPlatform();
    final server = _QuietServer()..unsupported = 'PGRST202';
    await server.client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    await _mountSettings(
      tester,
      language: 'en',
      push: _HostCommunityPushGateway(enabled: true),
      quietHours: server.service,
    );
    final row = find.byKey(const Key('community-push-quiet-hours'));
    await tester.scrollUntilVisible(row, 100);
    await tester.pumpAndSettle();
    expect(find.byKey(_communityQuietSwitch), findsNothing);
    expect(
      find.text('This server does not support Community quiet hours yet.'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('community-cloud-push')),
      -100,
    );
    final master = tester.widget<SwitchListTile>(
      find.byKey(const Key('community-cloud-push')),
    );
    expect(master.value, isTrue);
    expect(master.onChanged, isNotNull);
    expect(server.calls.map((call) => call.url.path), [_quietRead]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  _settingsTestWidgets('account round trip closes the old owner time picker', (
    tester,
  ) async {
    _installPlatform();
    final server = _QuietServer();
    await server.client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    await _mountSettings(
      tester,
      language: 'en',
      push: _HostCommunityPushGateway(enabled: true),
      quietHours: server.service,
    );
    final start = find.byKey(const Key('community-push-quiet-hours-start'));
    await _reachQuietSettingsControl(tester, start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);

    for (final owner in [rewardsOwnerB, rewardsOwnerA]) {
      await server.client.auth.recoverSession(
        jsonEncode(RewardsRpcFixture.session(owner)),
      );
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TimePickerDialog), findsNothing);
    expect(server.calls.every((call) => call.url.path == _quietRead), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final code in ['PGRST202', '42883']) {
    test('community quiet hours treat $code as unsupported only', () async {
      final server = _QuietServer()..unsupported = code;
      await server.client.auth.setInitialSession(
        jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
      );
      await expectLater(
        server.service.load(),
        throwsA(isA<CommunityPushQuietHoursUnsupported>()),
      );
      expect(server.calls.map((call) => call.url.path), [_quietRead]);
    });
  }

  test('same endpoints and a previous owner never write', () async {
    final server = _QuietServer();
    await server.client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    final previous = await server.service.load();
    await expectLater(
      server.service.save(
        previous: previous,
        enabled: true,
        startMinute: 420,
        endMinute: 420,
      ),
      throwsArgumentError,
    );
    await server.client.auth.recoverSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerB)),
    );
    await expectLater(
      server.service.save(
        previous: previous,
        enabled: true,
        startMinute: 1320,
        endMinute: 420,
      ),
      throwsA(isA<CommunityOwnerOperationCancelled>()),
    );
    expect(server.calls.map((call) => call.url.path), [_quietRead]);
  });

  test('read from an earlier owner visit cannot survive A to B to A', () async {
    final server = _QuietServer()
      ..readEntered = Completer<void>()
      ..releaseRead = Completer<void>();
    await server.client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    final pending = expectLater(
      server.service.load(),
      throwsA(isA<CommunityOwnerOperationCancelled>()),
    );
    await server.readEntered!.future;
    for (final owner in [rewardsOwnerB, rewardsOwnerA]) {
      await server.client.auth.recoverSession(
        jsonEncode(RewardsRpcFixture.session(owner)),
      );
    }
    await Future<void>.delayed(Duration.zero);
    server.releaseRead!.complete();
    await pending;
    expect(server.calls.map((call) => call.url.path), [_quietRead]);
  });
}
