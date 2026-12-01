import 'dart:convert';

import 'package:body_intelligence_log/features/auth/account_age_check.dart';
import 'package:body_intelligence_log/features/auth/premium_login_page.dart';
import 'package:body_intelligence_log/features/auth/verify_email_page.dart';
import 'package:body_intelligence_log/shared/widgets/calendar/bil_crystal_date_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final requests = <http.Request>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://auth-age-check.invalid',
      publishableKey: 'synthetic-test-key',
      authOptions: FlutterAuthClientOptions(
        pkceAsyncStorage: _MemoryPkceStorage(),
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          '{}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });

  setUp(requests.clear);

  testWidgets('normal OTP rejects invalid and underage dates and honors Back', (
    tester,
  ) async {
    await _openLogin(tester);
    await _startEmailAttempt(tester);
    expect(requests, isEmpty);
    expect(_dateField, findsOneWidget);

    await _submitDate(tester, '99/99/2000');
    expect(_dateDialog, findsOneWidget);
    expect(requests, isEmpty);
    await _submitDate(tester, '1/1/${DateTime.now().year - 10}');
    expect(_dateDialog, findsNothing);
    expect(
      find.text('BIL is available only to adults aged 18 or older.'),
      findsOneWidget,
    );
    expect(requests, isEmpty);

    await _startEmailAttempt(tester);
    await tester.binding.handlePopRoute();
    await _settleTransition(tester);
    expect(_dateDialog, findsNothing);
    expect(requests, isEmpty);
    expect(find.byKey(const Key('login-email')), findsOneWidget);
  });

  testWidgets(
    'adult OTP can create and its resend cannot recreate an account',
    (tester) async {
      await _openLogin(tester);
      await _startEmailAttempt(tester);
      await _submitDate(tester, '01/01/1990');
      expect(_dateDialog, findsNothing);
      expect(
        requests,
        hasLength(1),
        reason: 'adult proof reached Auth transport',
      );
      _expectOtp(requests.single, shouldCreateUser: true);
      await _settleTransition(tester);
      expect(find.byType(VerifyEmailPage), findsOneWidget);

      await _expireResendCountdown(tester);
      final resend = find.byKey(const Key('resend-email-code'));
      await tester.ensureVisible(resend);
      expect(tester.widget<TextButton>(resend).onPressed, isNotNull);
      await tester.tap(resend);
      await _settleTransition(tester);
      expect(requests, hasLength(2));
      _expectOtp(requests.last, shouldCreateUser: false);
      expect(_dateDialog, findsNothing);
    },
  );

  testWidgets('verification without a sent challenge cannot resend', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: VerifyEmailPage(email: 'test-person@example.invalid'),
      ),
    );
    await _expireResendCountdown(tester);
    final resend = find.byKey(const Key('resend-email-code'));
    await tester.ensureVisible(resend);
    expect(tester.widget<TextButton>(resend).onPressed, isNull);
    expect(requests, isEmpty);
  });
}

final _dateDialog = find.byType(BilCrystalDatePickerDialog);
final _dateField = find.descendant(
  of: _dateDialog,
  matching: find.byType(TextFormField),
);

Future<void> _openLogin(WidgetTester tester) async {
  final router = GoRouter(
    initialLocation: '/login',
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(
        path: '/verify-email',
        builder: (_, state) {
          final challenge = state.extra! as BilEmailChallenge;
          return VerifyEmailPage(
            email: challenge.email,
            challengeKind: challenge.kind,
          );
        },
      ),
    ],
  );
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await _settleTransition(tester);
  final email = find.byKey(const Key('login-email'));
  await tester.ensureVisible(email);
  await tester.enterText(email, 'test-person@example.invalid');
}

Future<void> _startEmailAttempt(WidgetTester tester) async {
  final submit = find.byKey(const Key('login-submit'));
  await tester.ensureVisible(submit);
  await tester.tap(submit);
  await _settleTransition(tester);
  expect(_dateDialog, findsOneWidget);
}

Future<void> _submitDate(WidgetTester tester, String date) async {
  await tester.enterText(_dateField, date);
  await tester.tap(find.descendant(of: _dateDialog, matching: find.text('OK')));
  await _settleTransition(tester);
}

Future<void> _expireResendCountdown(WidgetTester tester) async {
  // The production timer compares a real wall-clock deadline so app suspension
  // cannot stretch the timeout. Advance that deadline, then let its timer tick.
  final dynamic verification = tester.state(find.byType(VerifyEmailPage));
  verification.resendDeadline = DateTime.now().subtract(
    const Duration(seconds: 1),
  );
  await tester.pump(const Duration(milliseconds: 260));
}

Future<void> _settleTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void _expectOtp(http.Request request, {required bool shouldCreateUser}) {
  expect(request.url.path, '/auth/v1/otp');
  final body = jsonDecode(request.body) as Map<String, dynamic>;
  expect(body['email'], 'test-person@example.invalid');
  expect(body['create_user'], shouldCreateUser);
  expect(body['data'], isEmpty);
}

class _MemoryPkceStorage extends GotrueAsyncStorage {
  final _items = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _items[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    _items[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    _items.remove(key);
  }
}
