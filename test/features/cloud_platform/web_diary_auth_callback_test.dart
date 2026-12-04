import 'dart:convert';

import 'package:body_intelligence_log/features/cloud_platform/services/web_diary_sync.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_app.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_auth_redirect.dart';
import 'package:body_intelligence_log/web_diary_main.dart' as entry;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _origin = 'https://diary.example.test';
const _owner = '19190000-0000-4000-8000-000000000001';

void main() {
  test(
    'native callback is PKCE only at the exact approved origin and root path',
    () {
      final redirect = WebDiaryAuthRedirect.forOrigin(_origin);
      final options = entry.webDiaryAuthOptions(redirect);
      expect(redirect.target.toString(), '$_origin/');
      expect(options.authFlowType, AuthFlowType.pkce);
      expect(options.detectSessionInUri, isTrue);
      expect(options.localStorage, isA<EmptyLocalStorage>());
      final accepts = options.detectSessionInUriPredicate!;
      expect(accepts(Uri.parse('$_origin/?code=synthetic-pkce-code')), isTrue);
      expect(accepts(Uri.parse('$_origin?code=synthetic-pkce-code')), isTrue);
      for (final uri in [
        'http://diary.example.test/?code=synthetic',
        'https://diary.example.test.evil/?code=synthetic',
        'https://user@diary.example.test/?code=synthetic',
        'https://diary.example.test:444/?code=synthetic',
        '$_origin/other-callback?code=synthetic',
        '$_origin//?code=synthetic',
        '$_origin/?code=',
        '$_origin/?code=one&code=two',
        '$_origin/?code=synthetic&owner_id=$_owner',
        '$_origin/?code=synthetic&aud=authenticated',
        '$_origin/?code=synthetic&next=https://other.example.test',
        '$_origin/?token_hash=synthetic&type=email',
        '$_origin/?error=access_denied&error_description=private-provider-detail',
        '$_origin/#code=synthetic',
        '$_origin/?code=synthetic#access_token=synthetic',
        '$_origin/#access_token=synthetic&refresh_token=synthetic&expires_in=3600&token_type=bearer',
        '$_origin/?code=${'a' * 4097}',
      ]) {
        expect(accepts(Uri.parse(uri)), isFalse);
      }
      for (final invalid in [
        'http://diary.example.test',
        '$_origin/',
        '$_origin/path',
        '$_origin?next=elsewhere',
        'https://user@diary.example.test',
      ]) {
        expect(
          () => WebDiaryAuthRedirect.forOrigin(invalid),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'same-browser SDK challenge and verifier redeem a callback without reading identity from URL',
    () async {
      final redirect = WebDiaryAuthRedirect.forOrigin(_origin);
      final storage = _MemoryPkceStorage();
      String? challenge;
      var exchanges = 0;
      final client = SupabaseClient(
        'https://auth.example.test',
        'synthetic-key',
        authOptions: entry
            .webDiaryAuthOptions(redirect)
            .copyWith(autoRefreshToken: false, pkceAsyncStorage: storage),
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (request.url.path.endsWith('/otp')) {
            expect(
              request.url.queryParameters['redirect_to'],
              redirect.target.toString(),
            );
            expect(body['create_user'], isFalse);
            expect(body['code_challenge_method'], 's256');
            challenge = body['code_challenge'] as String;
            expect(challenge, isNotEmpty);
            return _json({});
          }
          expect(request.url.path, '/auth/v1/token');
          expect(request.url.queryParameters['grant_type'], 'pkce');
          expect(body['auth_code'], 'synthetic-pkce-code');
          final verifier = body['code_verifier'] as String;
          expect(
            base64Url
                .encode(sha256.convert(utf8.encode(verifier)).bytes)
                .replaceAll('=', ''),
            challenge,
          );
          exchanges++;
          return _json(_session());
        }),
      );
      addTearDown(client.dispose);
      await client.auth.signInWithOtp(
        email: 'qa@example.invalid',
        emailRedirectTo: redirect.target.toString(),
        shouldCreateUser: false,
      );
      final callback = Uri.parse('$_origin/?code=synthetic-pkce-code');
      expect(
        entry.webDiaryAuthOptions(redirect).detectSessionInUriPredicate!(
          callback,
        ),
        isTrue,
      );
      final result = await client.auth.getSessionFromUrl(callback);
      expect(exchanges, 1);
      expect(signedWebDiaryOwner(result.session), _owner);
      expect(storage.values, isEmpty);
    },
  );

  test(
    'a callback without this browser verifier cannot start a session or auth request',
    () async {
      var requests = 0;
      final redirect = WebDiaryAuthRedirect.forOrigin(_origin);
      final client = SupabaseClient(
        'https://auth.example.test',
        'synthetic-key',
        authOptions: entry
            .webDiaryAuthOptions(redirect)
            .copyWith(
              autoRefreshToken: false,
              pkceAsyncStorage: _MemoryPkceStorage(),
            ),
        httpClient: MockClient((request) async {
          requests++;
          return _json(_session());
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        client.auth.getSessionFromUrl(
          Uri.parse('$_origin/?code=synthetic-pkce-code'),
        ),
        throwsA(isA<AuthException>()),
      );
      expect(requests, 0);
      expect(client.auth.currentSession, isNull);
    },
  );

  testWidgets(
    'OTP form retains explicit email verification and offers the same-browser link alternative',
    (tester) async {
      tester.binding.platformDispatcher.defaultRouteNameTestValue =
          '/#error_description=private-provider-detail';
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      final requests = <http.Request>[];
      final redirect = WebDiaryAuthRedirect.forOrigin(_origin);
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://auth.example.test',
          'synthetic-key',
          authOptions: entry
              .webDiaryAuthOptions(redirect)
              .copyWith(
                autoRefreshToken: false,
                pkceAsyncStorage: _MemoryPkceStorage(),
              ),
          httpClient: MockClient((request) async {
            requests.add(request);
            return request.url.path.endsWith('/otp')
                ? _json({})
                : _json({
                    'msg': 'private-provider-detail',
                    'error_code': 'otp_expired',
                  }, status: 400);
          }),
        ),
      ))!;
      try {
        await tester.pumpWidget(
          WebDiaryApp(client: client, authRedirect: redirect),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'qa@example.invalid');
        await tester.tap(find.text('Send sign-in code'));
        await tester.pumpAndSettle();
        expect(requests, hasLength(1));
        expect(
          requests.first.url.queryParameters['redirect_to'],
          redirect.target.toString(),
        );
        expect(
          (jsonDecode(requests.first.body) as Map)['create_user'],
          isFalse,
        );
        expect(find.text('Email code'), findsOneWidget);
        expect(
          find.textContaining('browser where you requested it'),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextField), '123456');
        await tester.tap(find.text('Verify code'));
        await tester.pumpAndSettle();
        expect(requests, hasLength(2));
        expect(requests.last.url.path, '/auth/v1/verify');
        final verification = jsonDecode(requests.last.body) as Map;
        expect(verification['email'], 'qa@example.invalid');
        expect(verification['token'], '123456');
        expect(verification['type'], 'email');
        expect(
          find.text('Sign-in could not be completed. Try again.'),
          findsOneWidget,
        );
        expect(find.text('private-provider-detail'), findsNothing);
        expect(client.auth.currentSession, isNull);
        expect(find.text('Sync diary'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(client.dispose);
        await tester.pump(Duration.zero);
      }
    },
  );
}

http.Response _json(Map<String, Object?> body, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, Object?> _session() {
  final expires = DateTime.now().toUtc().add(const Duration(hours: 1));
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({
            'sub': _owner,
            'exp': expires.millisecondsSinceEpoch ~/ 1000,
          }),
        ),
      )
      .replaceAll('=', '');
  return {
    'access_token': 'eyJhbGciOiJub25lIn0.$payload.synthetic',
    'refresh_token': 'synthetic-refresh',
    'expires_in': 3600,
    'token_type': 'bearer',
    'user': {
      'id': _owner,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'qa@example.invalid',
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
      'created_at': '2026-01-01T00:00:00Z',
      'is_anonymous': false,
    },
  };
}

final class _MemoryPkceStorage extends GotrueAsyncStorage {
  final values = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => values[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async => values.remove(key);
}
