import 'dart:io';

import 'package:body_intelligence_log/app/services/local_recovery_service.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/data/repositories/user_profile_repository.dart';
import 'package:body_intelligence_log/features/auth/account_gateway_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _seedProfile(UserProfileRepository profiles, int age) =>
    profiles.save(
      gender: 'male',
      age: age,
      height: 178,
      currentWeight: 79,
      targetWeight: 72,
      activityLevel: 'moderate',
      exercises: true,
    );

void main() {
  const cases = [
    (
      label: 'a verified legacy adult',
      age: 37,
      force: false,
      route: '/dashboard',
    ),
    (
      label: 'an ineligible profile',
      age: 17,
      force: false,
      route: '/onboarding',
    ),
    (
      label: 'a snapshot without a profile',
      age: null,
      force: false,
      route: '/onboarding',
    ),
    (
      label: 'an explicit restart of setup',
      age: 37,
      force: true,
      route: '/onboarding',
    ),
  ];
  for (final scenario in cases) {
    testWidgets('restoration respects ${scenario.label}', (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final profiles = UserProfileRepository(database);
      final preferences = PreferencesRepository(database);
      late final Directory directory;
      late final LocalRecoveryService recovery;
      await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp(
          'bil-gateway-recovery-',
        );
        recovery = LocalRecoveryService(
          database,
          directoryResolver: () async => directory,
        );
        if (scenario.age case final age?) await _seedProfile(profiles, age);
        if (scenario.force) await preferences.set('forceOnboarding', 'true');
        await recovery.createSnapshot();
        expect(await recovery.hasValidSnapshot(), isTrue);

        // Pre-restore profile state must never select the restored route.
        await _seedProfile(profiles, scenario.age == 37 ? 17 : 37);
        await preferences.set(
          'forceOnboarding',
          scenario.force ? 'false' : 'true',
        );
      });

      final router = GoRouter(
        initialLocation: '/gateway',
        routes: [
          GoRoute(
            path: '/gateway',
            builder: (_, _) => const AccountGatewayPage(),
          ),
          for (final path in ['/dashboard', '/onboarding', '/login'])
            GoRoute(
              path: path,
              builder: (_, _) => Scaffold(body: Text(path, key: Key(path))),
            ),
        ],
      );
      addTearDown(() async {
        router.dispose();
        await database.close();
        await directory.delete(recursive: true);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            localRecoveryServiceProvider.overrideWithValue(recovery),
            validRecoverySnapshotProvider.overrideWith((_) async => true),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Sign In remains the same first action even with an existing snapshot.
      final signIn = find.byKey(const Key('gateway-account-action'));
      await tester.ensureVisible(signIn);
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('/login')), findsOneWidget);
      router.go('/gateway');
      await tester.pumpAndSettle();

      final restore = find.byKey(const Key('gateway-restore'));
      await tester.ensureVisible(restore);
      await tester.pumpAndSettle();
      await tester.tap(restore);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      // The dialog returns in the widget test zone; reading the copied SQLite
      // file uses the real I/O event loop. Advance both until the route settles.
      for (
        var frame = 0;
        frame < 120 &&
            router.routeInformationProvider.value.uri.path == '/gateway';
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 25));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        if (find.byType(SnackBar).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(router.routeInformationProvider.value.uri.path, scenario.route);
      expect(find.byKey(Key(scenario.route)), findsOneWidget);
      expect((await profiles.getProfile())?.age, scenario.age);
      expect(await preferences.get('accountGatewayReviewed'), 'true');
      expect(await preferences.get('onboardingCompletedVersion'), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
