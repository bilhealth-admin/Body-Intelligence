import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/features/web_diary/google_health_qa_link.dart';
import 'package:flutter_test/flutter_test.dart';

const origin = 'https://diary-stage.example';
const backend = 'https://stage-fixture.supabase.co';
const state = 'abcdefghijklmnopqrstuvwxyz0123456789abcdefg';
const callback = '$backend/functions/v1/google-health-activity/callback';
const access = 'owner-A-access';
const verified = (ownerId: 'owner-A', accessToken: access);

GoogleHealthQaConfiguration? permit({
  bool enabled = true,
  EnvironmentProfile profile = EnvironmentProfile.testing,
  String browser = origin,
  String acceptedOrigin = origin,
  String project = backend,
}) => GoogleHealthQaConfiguration.permit(
  optedIn: enabled,
  profile: profile,
  page: Uri.parse(browser),
  pageOrigin: acceptedOrigin,
  backendOrigin: project,
  expectedBackend: backend,
);

class FakeTab implements GoogleHealthQaTab {
  final opened = Completer<void>();
  final returned = Completer<GoogleHealthQaRelayMessage?>();
  Uri? target;
  String? state;
  String? origin;
  bool closed = false;

  @override
  Future<GoogleHealthQaRelayMessage?> authorize({
    required Uri target,
    required String state,
    required String origin,
  }) {
    this.target = target;
    this.state = state;
    this.origin = origin;
    opened.complete();
    return returned.future;
  }

  @override
  void close() {
    closed = true;
    if (!returned.isCompleted) returned.complete(null);
  }
}

Uri consentUrl({
  String host = 'accounts.google.com',
  String redirect = callback,
}) => Uri.https(host, '/o/oauth2/v2/auth', {
  'scope':
      'https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly',
  'state': state,
  'redirect_uri': redirect,
  'response_type': 'code',
  'code_challenge_method': 'S256',
});

void main() {
  test('private web opt-in requires exact browser origin and QA backend', () {
    expect(permit(), isNotNull);
    expect(permit(enabled: false), isNull);
    expect(permit(profile: EnvironmentProfile.production), isNull);
    expect(permit(browser: '$origin.unverified.example'), isNull);
    expect(permit(project: 'https://wrong.supabase.co'), isNull);
    expect(
      permit(
        browser: 'https://risk.bilhealth.com',
        acceptedOrigin: 'https://risk.bilhealth.com',
      ),
      isNull,
    );
  });

  test(
    'same-origin return uses the original owner and sends code only in body',
    () async {
      final calls = <(String, Map<String, Object?>, String)>[];
      final service = GoogleHealthQaLink(
        config: permit()!,
        ownerId: verified.ownerId,
        session: () => verified,
        send: (action, payload, token) async {
          calls.add((action, payload, token));
          return switch (action) {
            'begin' => {'url': consentUrl().toString()},
            'complete' => {'status': 'awaitingFirstSync'},
            _ => const {},
          };
        },
      );
      final tab = FakeTab();
      final result = service.connect(tab);
      await tab.opened.future;
      expect(tab.origin, origin);
      expect(tab.state, state);
      tab.returned.complete((
        origin: origin,
        data: jsonEncode({'state': state, 'code': '4/test-google-code'}),
      ));
      expect(await result, GoogleHealthQaStatus.awaitingFirstSync);
      expect(tab.closed, isTrue);
      expect(calls.map((call) => call.$1), ['begin', 'complete']);
      expect(calls.map((call) => call.$3), [access, access]);
      expect(calls[0].$2, {'userConsented': true});
      expect(calls[1].$2, {'state': state, 'code': '4/test-google-code'});
    },
  );

  test(
    'switching owners while either network or callback is in flight rejects the handoff',
    () async {
      for (final retireBeforeOpening in [true, false]) {
        GoogleHealthQaSession? current = verified;
        final begin = Completer<Map<String, Object?>>();
        var completed = false;
        final service = GoogleHealthQaLink(
          config: permit()!,
          ownerId: verified.ownerId,
          session: () => current,
          send: (action, payload, token) {
            if (action == 'begin') return begin.future;
            completed = true;
            return Future.value({'status': 'awaitingFirstSync'});
          },
        );
        final tab = FakeTab();
        final result = service.connect(tab);

        if (retireBeforeOpening) {
          current = (ownerId: 'new-owner', accessToken: 'owner-B-access');
          begin.complete({'url': consentUrl().toString()});
        } else {
          begin.complete({'url': consentUrl().toString()});
          await tab.opened.future;
          current = null;
          service.retire();
          current = verified;
        }

        expect(await result, GoogleHealthQaStatus.unavailable);
        expect(completed, isFalse);
        expect(tab.closed, isTrue);
        expect(tab.opened.isCompleted, !retireBeforeOpening);
      }
    },
  );

  test(
    'in-flight completion cannot publish into a different owner session',
    () async {
      GoogleHealthQaSession current = verified;
      final sent = Completer<String>();
      final exchanged = Completer<Map<String, Object?>>();
      final service = GoogleHealthQaLink(
        config: permit()!,
        ownerId: verified.ownerId,
        session: () => current,
        send: (action, payload, token) {
          if (action == 'begin') {
            return Future.value({'url': consentUrl().toString()});
          }
          sent.complete(token);
          return exchanged.future;
        },
      );
      final tab = FakeTab();
      tab.returned.complete((
        origin: origin,
        data: jsonEncode({'state': state, 'code': '4/test-google-code'}),
      ));
      final result = service.connect(tab);
      expect(await sent.future, access);
      current = (ownerId: 'new-owner', accessToken: 'owner-B-access');
      exchanged.complete({'status': 'awaitingFirstSync'});
      expect(await result, GoogleHealthQaStatus.unavailable);
    },
  );

  test(
    'untrusted provider, mismatched redirect, origin, or state never exchanges the code',
    () async {
      for (final testCase in [
        (consentUrl(host: 'accounts.google.com.evil.example'), origin, state),
        (consentUrl(redirect: 'https://attacker.example'), origin, state),
        (consentUrl(), 'https://attacker.example', state),
        (consentUrl(), origin, 'different-state'),
      ]) {
        var exchanges = 0;
        final service = GoogleHealthQaLink(
          config: permit()!,
          ownerId: verified.ownerId,
          session: () => verified,
          send: (action, payload, token) async {
            if (action == 'begin') return {'url': testCase.$1.toString()};
            exchanges++;
            return {};
          },
        );
        final tab = FakeTab();
        tab.returned.complete((
          origin: testCase.$2,
          data: jsonEncode({'state': testCase.$3, 'code': '4/test'}),
        ));
        expect(await service.connect(tab), GoogleHealthQaStatus.unavailable);
        expect(exchanges, 0);
      }
    },
  );

  test(
    'authorized step read uses bounded UTC and accepts Google hardware snapshots only',
    () async {
      var source = 'google-health-wearables';
      final service = GoogleHealthQaLink(
        config: permit()!,
        ownerId: verified.ownerId,
        session: () => verified,
        send: (action, payload, token) async {
          expect(action, 'pull');
          expect(payload, {
            'startAt': '2026-12-02T13:04:04.000Z',
            'endAt': '2026-12-03T13:04:04.000Z',
          });
          return {
            'snapshot': {
              'source': source,
              'intervals': [
                {'count': 7},
                {'count': 0},
                {'count': 31},
              ],
            },
          };
        },
      );
      expect(
        (await service.pull(
          DateTime.utc(2026, 12, 3, 13, 4, 5, 673, 112),
        )).stepCount,
        38,
      );
      source = 'health-connect';
      expect(
        (await service.pull(DateTime.utc(2026, 12, 3, 13, 4, 5))).status,
        GoogleHealthQaStatus.unavailable,
      );
    },
  );
}
