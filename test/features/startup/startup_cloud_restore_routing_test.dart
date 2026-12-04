import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/user_profile_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/providers/cloud_sync_providers.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_runtime_access_gate.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_runtime_preparation.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/features/startup/startup_page.dart';
import 'package:body_intelligence_log/features/weight/providers/weight_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'selective cloud restore success routes signed-in users to dashboard',
    (tester) async {
      const ownerId = 'owner-restored-dashboard';

      await tester.pumpWidget(
        _app(
          authClient: _FakeGoTrueClient(_session(ownerId)),
          overrides: [
            userProfileProvider.overrideWith((ref) => Stream.value(null)),
            dailyCheckInDueProvider.overrideWith((ref) async => false),
            forceOnboardingProvider.overrideWith((ref) async => false),
            accountGatewayReviewedProvider.overrideWith((ref) async => false),
            localDataAccountBindingProvider.overrideWith(
              (ref) => Future.value(_cleanBinding),
            ),
            startupCloudProfileRestoreProvider.overrideWith((ref, owner) async {
              expect(owner, ownerId);
              return true;
            }),
            cloudRuntimePreparationProvider.overrideWith(
              (ref) async => const CloudRuntimePreparation(
                disposition: CloudRuntimeAccessDisposition.unavailable,
              ),
            ),
          ],
        ),
      );

      await tester.pump(const Duration(milliseconds: 2300));
      await _pumpUntilVisible(tester, find.text('Dashboard Page'));
      expect(find.text('Dashboard Page'), findsOneWidget);
      expect(find.text('Onboarding Page'), findsNothing);
    },
  );

  testWidgets(
    'recover errors keep startup retryable and do not route to onboarding',
    (tester) async {
      const ownerId = 'owner-restored-network-error';
      var attempts = 0;

      await tester.pumpWidget(
        _app(
          authClient: _FakeGoTrueClient(_session(ownerId)),
          overrides: [
            userProfileProvider.overrideWith((ref) => Stream.value(null)),
            dailyCheckInDueProvider.overrideWith((ref) async => false),
            forceOnboardingProvider.overrideWith((ref) async => false),
            accountGatewayReviewedProvider.overrideWith((ref) async => false),
            localDataAccountBindingProvider.overrideWith(
              (ref) => Future.value(_cleanBinding),
            ),
            startupCloudProfileRestoreProvider.overrideWith((ref, owner) async {
              expect(owner, ownerId);
              if (++attempts > 1) return true;
              throw const SocketException('network lost');
            }),
            cloudRuntimePreparationProvider.overrideWith(
              (ref) async => const CloudRuntimePreparation(
                disposition: CloudRuntimeAccessDisposition.unavailable,
              ),
            ),
          ],
        ),
      );

      await tester.pump(const Duration(milliseconds: 2300));
      await _pumpUntilVisible(
        tester,
        find.text('تعذّرت استعادة بياناتك السحابية'),
      );

      expect(find.text('تعذّرت استعادة بياناتك السحابية'), findsOneWidget);
      expect(find.text('تعذّر فتح بياناتك المحلية'), findsNothing);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(find.text('Onboarding Page'), findsNothing);
      expect(attempts, 1);
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2300));
      await _pumpUntilVisible(tester, find.text('Dashboard Page'));
      expect(attempts, 2);
    },
  );

  testWidgets('true new account without cloud restore routes to onboarding', (
    tester,
  ) async {
    const ownerId = 'owner-new-account';

    await tester.pumpWidget(
      _app(
        authClient: _FakeGoTrueClient(_session(ownerId)),
        overrides: [
          userProfileProvider.overrideWith((ref) => Stream.value(null)),
          dailyCheckInDueProvider.overrideWith((ref) async => false),
          forceOnboardingProvider.overrideWith((ref) async => false),
          accountGatewayReviewedProvider.overrideWith((ref) async => false),
          localDataAccountBindingProvider.overrideWith(
            (ref) => Future.value(_cleanBinding),
          ),
          startupCloudProfileRestoreProvider.overrideWith((ref, owner) async {
            expect(owner, ownerId);
            return false;
          }),
          cloudRuntimePreparationProvider.overrideWith(
            (ref) async => const CloudRuntimePreparation(
              disposition: CloudRuntimeAccessDisposition.unavailable,
            ),
          ),
        ],
      ),
    );

    await tester.pump(const Duration(milliseconds: 2300));
    await _pumpUntilVisible(tester, find.text('Onboarding Page'));

    expect(find.text('Onboarding Page'), findsOneWidget);
    expect(find.text('Dashboard Page'), findsNothing);
  });

  testWidgets(
    'native auth handoff survives a delayed currentSession persistence',
    (tester) async {
      const ownerId = 'owner-native-handoff';

      await tester.pumpWidget(
        _app(
          authClient: _FakeGoTrueClient(null),
          initialAuthSession: _session(ownerId),
          overrides: [
            userProfileProvider.overrideWith((ref) => Stream.value(null)),
            dailyCheckInDueProvider.overrideWith((ref) async => false),
            forceOnboardingProvider.overrideWith((ref) async => false),
            accountGatewayReviewedProvider.overrideWith((ref) async => false),
            localDataAccountBindingProvider.overrideWith(
              (ref) => Future.value(_cleanBinding),
            ),
            startupCloudProfileRestoreProvider.overrideWith(
              (ref, owner) async => false,
            ),
            cloudRuntimePreparationProvider.overrideWith(
              (ref) async => const CloudRuntimePreparation(
                disposition: CloudRuntimeAccessDisposition.unavailable,
              ),
            ),
          ],
        ),
      );

      await tester.pump(const Duration(milliseconds: 2300));
      await _pumpUntilVisible(tester, find.text('Onboarding Page'));

      expect(find.text('Onboarding Page'), findsOneWidget);
      expect(find.text('Account Gateway Page'), findsNothing);
    },
  );

  testWidgets(
    'signed-in v23 adult reopens the same owner data on the ordinary startup path',
    (tester) async {
      const ownerId = 'owner-upgrading-from-v23';
      final day = DateTime.utc(2026, 11, 22, 12, 30);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('bil-returning-v23-'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/member.sqlite');
      final fixture = (await tester.runAsync(
        () => _seedReturningV23(file, ownerId, day),
      ))!;
      final database = AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: ownerId,
      );
      final active = ValueNotifier(database);
      addTearDown(database.close);
      addTearDown(active.dispose);
      LocalDataAccountBinding? binding;
      var cloudRestoreCalls = 0;

      await tester.pumpWidget(
        _app(
          authClient: _FakeGoTrueClient(_session(ownerId)),
          activeDatabase: active,
          overrides: [
            dailyCheckInDueProvider.overrideWith((ref) async => false),
            localDataAccountBindingProvider.overrideWith((ref) async {
              final scopedDatabase = ref.watch(databaseProvider);
              final result = await LocalDataAccountBoundary(
                scopedDatabase,
              ).bindAuthenticatedOwner(ownerId);
              binding = result;
              return result;
            }),
            startupCloudProfileRestoreProvider.overrideWith((ref, owner) async {
              cloudRestoreCalls++;
              return false;
            }),
            cloudRuntimePreparationProvider.overrideWith(
              (ref) async => const CloudRuntimePreparation(
                disposition: CloudRuntimeAccessDisposition.unavailable,
              ),
            ),
          ],
        ),
      );

      await tester.pump(const Duration(milliseconds: 2300));
      await _pumpUntilVisible(tester, find.text('Dashboard Page'));
      expect(find.text('Onboarding Page'), findsNothing);
      expect(find.text('Account Gateway Page'), findsNothing);
      expect(cloudRestoreCalls, 0);
      expect(
        binding?.disposition,
        LocalDataAccountBindingDisposition.matchedExistingOwner,
      );
      expect(binding?.hasSubstantiveLocalData, isTrue);
      final retained = (await tester.runAsync(() async {
        final profiles = await database.select(database.userProfile).get();
        final water = await database.select(database.waterEntries).get();
        return (
          profiles: profiles,
          water: water,
          owner: await LocalDataAccountBoundary(database).readBoundOwnerId(),
          version:
              (await database.customSelect('PRAGMA user_version').getSingle())
                  .read<int>('user_version'),
        );
      }))!;
      expect(retained.owner, ownerId);
      expect(retained.version, 24);
      expect(retained.profiles, [fixture.profile]);
      expect(retained.water, [fixture.water]);

      // Drain the deferred Drift subscription close within the test clock.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets('older database owner cannot trigger onboarding after sign-in', (
    tester,
  ) async {
    const ownerId = 'owner-returning';
    final priorDb = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'owner-previous',
    );
    final currentDb = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: ownerId,
    );
    final activeDb = ValueNotifier(priorDb);
    addTearDown(priorDb.close);
    addTearDown(currentDb.close);
    addTearDown(activeDb.dispose);
    var restores = 0;
    await tester.pumpWidget(
      _app(
        authClient: _FakeGoTrueClient(_session(ownerId)),
        activeDatabase: activeDb,
        overrides: _readyOverrides(
          binding: () => _cleanBinding,
          restore: (owner) async {
            expect(owner, ownerId);
            expect(activeDb.value, same(currentDb));
            restores++;
            return true;
          },
        ),
      ),
    );

    await tester.pump(const Duration(seconds: 3));
    expect(restores, 0);
    expect(find.text('Onboarding Page'), findsNothing);
    expect(find.text('Dashboard Page'), findsNothing);
    activeDb.value = currentDb;
    await _pumpUntilVisible(tester, find.text('Dashboard Page'));
    expect(find.text('Onboarding Page'), findsNothing);
    expect(restores, 1);
  });

  testWidgets(
    'a missing signed-in binding stays retryable without onboarding',
    (tester) async {
      const ownerId = 'owner-binding-in-progress';
      var bound = false;
      var restores = 0;
      await tester.pumpWidget(
        _app(
          authClient: _FakeGoTrueClient(_session(ownerId)),
          overrides: _readyOverrides(
            binding: () => bound ? _cleanBinding : null,
            restore: (owner) async {
              expect(owner, ownerId);
              restores++;
              return true;
            },
          ),
        ),
      );
      await _pumpUntilVisible(tester, find.byIcon(Icons.refresh), maxPumps: 85);
      expect(restores, 0);
      expect(find.text('Onboarding Page'), findsNothing);

      bound = true;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2400));
      await _pumpUntilVisible(tester, find.text('Dashboard Page'));
      expect(restores, 1);
    },
  );

  test('restored progress is re-read before startup chooses its route', () {
    final source = File(
      'lib/features/startup/startup_page.dart',
    ).readAsStringSync();
    final restoreStart = source.indexOf(
      'final startupCloudProfileRestoreProvider',
    );
    final restoreEnd = source.indexOf('class StartupPage', restoreStart);
    final restore = source.substring(restoreStart, restoreEnd);

    expect(restore, contains('ref.invalidate(userProfileProvider)'));
    expect(restore, contains('ref.invalidate(dailyCheckInDueProvider)'));
    expect(restore, contains('await ref.read(userProfileProvider.future)'));
    expect(restore, contains('await ref.read(dailyCheckInDueProvider.future)'));
  });
}

Future<void> _pumpUntilVisible(
  WidgetTester tester,
  Finder finder, {
  int maxPumps = 50,
}) async {
  for (var index = 0; index < maxPumps; index++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  final visibleText = tester
      .widgetList<Text>(find.byType(Text))
      .map((widget) => widget.data)
      .whereType<String>()
      .toList(growable: false);
  throw TestFailure(
    'Expected widget did not appear within the bounded wait. '
    'Visible text: $visibleText',
  );
}

Future<({UserProfileData profile, WaterEntry water})> _seedReturningV23(
  File file,
  String ownerId,
  DateTime day,
) async {
  final database = AppDatabase.forTesting(
    NativeDatabase(file),
    localOwnerId: ownerId,
  );
  try {
    await UserProfileRepository(database).save(
      gender: 'female',
      age: 37,
      height: 167,
      currentWeight: 73,
      targetWeight: 71,
      activityLevel: 'moderate',
      exercises: true,
    );
    await WaterRepository(database).add(occurredAt: day, amountMl: 420);
    await LocalDataAccountBoundary(database).bindAuthenticatedOwner(ownerId);
    final profile = (await UserProfileRepository(database).getProfile())!;
    final water = await database.select(database.waterEntries).getSingle();

    // iOS 50 and Android 43 both used schema 23. Recreate that shape by
    // removing only the three nullable columns added by schema 24.
    await database.customStatement(
      'ALTER TABLE foods DROP COLUMN printed_label_nutrition_json',
    );
    await database.customStatement(
      'ALTER TABLE meal_items DROP COLUMN printed_label_nutrition_json',
    );
    await database.customStatement(
      'ALTER TABLE daily_logs DROP COLUMN final_printed_label_net_json',
    );
    await database.customStatement('PRAGMA user_version = 23');
    expect(
      (await database.customSelect('PRAGMA user_version').getSingle())
          .read<int>('user_version'),
      23,
    );
    return (profile: profile, water: water);
  } finally {
    await database.close();
  }
}

List<Override> _readyOverrides({
  required LocalDataAccountBinding? Function() binding,
  required Future<bool> Function(String) restore,
}) => [
  userProfileProvider.overrideWith((ref) => Stream.value(null)),
  dailyCheckInDueProvider.overrideWith((ref) async => false),
  forceOnboardingProvider.overrideWith((ref) async => false),
  accountGatewayReviewedProvider.overrideWith((ref) async => false),
  localDataAccountBindingProvider.overrideWith((ref) async => binding()),
  startupCloudProfileRestoreProvider.overrideWith(
    (ref, owner) => restore(owner),
  ),
  cloudRuntimePreparationProvider.overrideWith(
    (ref) async => const CloudRuntimePreparation(
      disposition: CloudRuntimeAccessDisposition.unavailable,
    ),
  ),
];

Widget _app({
  required List<Override> overrides,
  required GoTrueClient authClient,
  Session? initialAuthSession,
  ValueNotifier<AppDatabase>? activeDatabase,
}) {
  final database =
      activeDatabase?.value ??
      AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId:
            (initialAuthSession ?? authClient.currentSession)?.user.id,
      );
  if (activeDatabase == null) addTearDown(database.close);
  return ProviderScope(
    overrides: [
      ...overrides,
      databaseProvider.overrideWith((ref) {
        if (activeDatabase == null) return database;
        final notify = ref.invalidateSelf;
        activeDatabase.addListener(notify);
        ref.onDispose(() => activeDatabase.removeListener(notify));
        return activeDatabase.value;
      }),
    ],
    child: MaterialApp.router(
      locale: const Locale('ar'),
      routerConfig: _router(authClient, initialAuthSession),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
  );
}

GoRouter _router(GoTrueClient authClient, Session? initialAuthSession) =>
    GoRouter(
      routes: [
        GoRoute(
          path: '/startup',
          builder: (context, state) => MediaQuery(
            data: const MediaQueryData(),
            child: StartupPage(
              authClient: authClient,
              initialAuthSession: initialAuthSession,
            ),
          ),
        ),
        GoRoute(
          path: '/onboarding',
          builder: (_, _) => const Scaffold(body: Text('Onboarding Page')),
        ),
        GoRoute(
          path: '/account-gateway',
          builder: (_, _) => const Scaffold(body: Text('Account Gateway Page')),
        ),
        GoRoute(
          path: '/daily-check-in',
          builder: (_, _) => const Scaffold(body: Text('Daily Check-in Page')),
        ),
        GoRoute(
          path: '/dashboard',
          builder: (_, _) => const Scaffold(body: Text('Dashboard Page')),
        ),
      ],
      initialLocation: '/startup',
    );

final _cleanBinding = LocalDataAccountBinding(
  disposition: LocalDataAccountBindingDisposition.matchedExistingOwner,
  hasSubstantiveLocalData: false,
);

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: null,
  aud: 'authenticated',
  createdAt: DateTime.now().toIso8601String(),
);

Session _session(String ownerId) => Session(
  accessToken: 'test-access-token',
  expiresIn: 3600,
  refreshToken: 'refresh-$ownerId',
  tokenType: 'bearer',
  user: _fakeUser(ownerId),
);

final class _FakeGoTrueClient extends Fake implements GoTrueClient {
  _FakeGoTrueClient(this.currentSession);

  @override
  final Session? currentSession;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream<AuthState>.empty();
}
