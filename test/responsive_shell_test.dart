import 'package:flutter/services.dart';
import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/router/responsive_app_shell.dart';
import 'package:body_intelligence_log/app/theme/premium_motion_tokens.dart';
import 'package:body_intelligence_log/features/community/domain/community_attention.dart';
import 'package:body_intelligence_log/features/community/presentation/community_attention_scope.dart';
import 'package:body_intelligence_log/features/profile/profile_settings_page.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/quick_add_diary_fixture.dart';

Widget shellApp({
  Locale locale = const Locale('en'),
  String initialLocation = '/dashboard',
  Widget? dashboardChild,
  TextScaler textScaler = TextScaler.noScaling,
  ThemeData? theme,
  QuickAddDiaryFixture? diary,
}) {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/profile-settings',
        builder: (_, _) => const ProfileSettingsPage(),
      ),
      GoRoute(
        path: '/wellness/workouts',
        builder: (_, _) =>
            const Scaffold(body: Center(child: Text('workout-library'))),
      ),
      ShellRoute(
        pageBuilder: (_, state, child) => NoTransitionPage(
          child: ResponsiveAppShell(currentUri: state.uri, child: child),
        ),
        routes: [
          GoRoute(
            path: '/dashboard',
            builder: (_, _) => Scaffold(
              body: dashboardChild ?? const Center(child: Text('dashboard')),
            ),
          ),
          GoRoute(
            path: '/daily-log',
            builder: (_, state) => Scaffold(
              body: Center(
                key: ValueKey(
                  'daily-log-action-${state.uri.queryParameters['action'] ?? 'none'}',
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('daily-log'),
                    SizedBox.shrink(
                      key: ValueKey(
                        'daily-log-from-${state.uri.queryParameters['from'] ?? 'none'}',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/nutrition',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('nutrition'))),
          ),
          GoRoute(
            path: '/history',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('history'))),
          ),
          GoRoute(
            path: '/analytics',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('analytics'))),
          ),
          GoRoute(
            path: '/settings',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('settings'))),
          ),
          GoRoute(
            path: '/intelligence-center',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('ai-coach'))),
          ),
        ],
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      userProfileProvider.overrideWith((ref) => const Stream.empty()),
      ...?diary?.overrides,
    ],
    child: MaterialApp.router(
      locale: locale,
      theme: theme,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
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

void main() {
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'shell status icons follow ${brightness.name} across navigation',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          shellApp(
            theme: ThemeData(
              brightness: brightness,
              platform: TargetPlatform.iOS,
            ),
          ),
        );
        await tester.pumpAndSettle();
        void expectStyle() {
          final pop = find.byKey(const Key('responsive-app-shell-pop-scope'));
          final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find
                .ancestor(
                  of: pop,
                  matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
                )
                .first,
          );
          expect(region.value.statusBarBrightness, brightness);
          expect(
            region.value.statusBarIconBrightness,
            brightness == Brightness.dark ? Brightness.light : Brightness.dark,
          );
        }

        expectStyle();
        await tester.tap(find.byKey(const Key('shell-more-destination')));
        await tester.pumpAndSettle();
        expectStyle();
        await tester.tap(find.byKey(const Key('shell-dashboard-destination')));
        await tester.pumpAndSettle();
        expectStyle();
      },
    );
  }

  testWidgets('shared More badge follows authoritative readback and owner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var current = const CommunityAttention(
      unreadMessages: 4,
      incomingRequests: 2,
      communityUpdates: 3,
    );
    Completer<CommunityAttention>? pending;
    final controller = CommunityAttentionController(
      () => pending?.future ?? Future.value(current),
    );
    controller.setOwner('owner-a');
    await controller.refresh();
    await tester.pumpWidget(
      CommunityAttentionScope(controller: controller, child: shellApp()),
    );
    await tester.pumpAndSettle();
    final more = find.byKey(const Key('shell-more-destination'));
    expect(find.descendant(of: more, matching: find.text('9')), findsOneWidget);
    expect(find.bySemanticsLabel('More, 9'), findsOneWidget);
    expect(controller.value.unreadMessages, 4);
    expect(controller.value.incomingRequests, 2);

    pending = Completer<CommunityAttention>();
    final staleRead = controller.refresh();
    controller.setOwner(null);
    await tester.pump();
    expect(
      find.descendant(of: more, matching: find.byType(Badge)),
      findsNothing,
    );
    pending.complete(const CommunityAttention(unreadMessages: 99));
    await staleRead;
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: more, matching: find.byType(Badge)),
      findsNothing,
    );
    pending = null;
    current = const CommunityAttention(incomingRequests: 2);
    controller.setOwner('owner-b');
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.descendant(of: more, matching: find.text('2')), findsOneWidget);
    expect(find.bySemanticsLabel('More, 2'), findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('settings'), findsOneWidget);
    expect(controller.value.incomingRequests, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test(
    'Quick Add return paths preserve every shell root and reject redirects',
    () {
      for (final path in ResponsiveAppShell.paths) {
        expect(ResponsiveAppShell.safeQuickAddReturnPath(path), path);
      }
      expect(
        ResponsiveAppShell.safeQuickAddReturnPath('https://evil.test'),
        isNull,
      );
      expect(
        ResponsiveAppShell.safeQuickAddReturnPath('/settings/account-password'),
        isNull,
      );
    },
  );

  testWidgets('compact shell uses bottom navigation', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('glass-bottom-navigation')), findsOneWidget);
    expect(find.byKey(const Key('glass-top-navigation')), findsNothing);
  });

  testWidgets('wide shell uses unified top navigation', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('glass-top-navigation')), findsOneWidget);
    expect(find.byKey(const Key('glass-bottom-navigation')), findsNothing);
    expect(
      tester
          .widget<PopScope<dynamic>>(
            find.byKey(const Key('responsive-app-shell-pop-scope')),
          )
          .canPop,
      isFalse,
    );
    for (final label in [
      'Today',
      'Diary',
      'Discover',
      'Progress',
      'Insights',
      'More',
      'Profile',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });

  for (final width in const <double>[900, 1024, 1200]) {
    for (final locale in const <Locale>[Locale('en'), Locale('ar')]) {
      testWidgets(
        'wide shell identity is physically centred with profile on the left '
        '${width.toInt()} ${locale.languageCode}',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(shellApp(locale: locale));
          await tester.pumpAndSettle();

          final lockup = _visualWordmark(const Key('shell-wordmark'));
          final profile = find.byKey(const Key('shell-profile-control'));
          expect(
            (tester.getRect(lockup).center.dx - width / 2).abs(),
            lessThanOrEqualTo(1),
          );
          expect(
            tester.getRect(profile).right,
            lessThan(tester.getRect(lockup).left),
          );
          expect(tester.getSize(profile).height, greaterThanOrEqualTo(48));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('iPad landscape shell remains usable with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      shellApp(textScaler: const TextScaler.linear(1.35)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('glass-top-navigation')), findsOneWidget);
    expect(find.byKey(const Key('glass-bottom-navigation')), findsNothing);
    expect(find.byKey(const Key('shell-profile-control')), findsOneWidget);
    expect(find.text('dashboard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iPad portrait and split-width shell expose the compact dock', (
    tester,
  ) async {
    for (final size in const <Size>[Size(820, 1180), Size(507, 1112)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        shellApp(textScaler: const TextScaler.linear(1.3)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('glass-bottom-navigation')), findsOneWidget);
      expect(find.byKey(const Key('glass-top-navigation')), findsNothing);
      expect(
        find.byKey(const Key('shell-dashboard-destination')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('shell-quick-add')), findsOneWidget);
      expect(find.byKey(const Key('shell-more-destination')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('compact AI route does not mount the dashboard quick add', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(initialLocation: '/intelligence-center'));
    await tester.pumpAndSettle();
    expect(find.text('ai-coach'), findsOneWidget);
    expect(find.byKey(const Key('shell-quick-add')), findsNothing);
    expect(find.byKey(const Key('glass-bottom-navigation')), findsNothing);
  });

  testWidgets(
    'compact AI route removes the dock after navigating from Dashboard',
    (tester) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        shellApp(
          dashboardChild: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => context.push('/intelligence-center'),
              child: const Text('open-coach'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('glass-bottom-navigation')), findsOneWidget);

      await tester.tap(find.text('open-coach'));
      await tester.pumpAndSettle();

      expect(find.text('ai-coach'), findsOneWidget);
      expect(find.byKey(const Key('glass-bottom-navigation')), findsNothing);
      expect(find.byKey(const Key('shell-quick-add')), findsNothing);
    },
  );

  testWidgets('wide AI route does not cover its composer with quick add', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(initialLocation: '/intelligence-center'));
    await tester.pumpAndSettle();
    expect(find.text('ai-coach'), findsOneWidget);
    expect(find.byKey(const Key('shell-quick-add')), findsNothing);
    expect(find.byKey(const Key('glass-bottom-navigation')), findsNothing);
  });

  testWidgets('visible desktop profile control opens the profile form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell-profile-control')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ProfileSettingsPage), findsOneWidget);
    expect(find.text('settings'), findsNothing);
  });

  testWidgets('compact dock shows the five approved primary destinations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('shell-dashboard-destination')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('shell-quick-add')), findsOneWidget);
    expect(find.byKey(const Key('shell-more-destination')), findsOneWidget);
    expect(find.byKey(const Key('shell-coach-destination')), findsOneWidget);
    expect(
      find.byKey(const Key('shell-community-destination')),
      findsOneWidget,
    );
    for (final label in [
      'Home',
      'AI Coach',
      'Quick Add',
      'Community',
      'More',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Diary'), findsNothing);
    expect(find.text('Progress'), findsNothing);

    await tester.tap(find.byKey(const Key('shell-more-destination')));
    await tester.pumpAndSettle();
    expect(find.text('settings'), findsOneWidget);
  });

  testWidgets('reselecting Dashboard does not rebuild or flash its child', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var dashboardBuilds = 0;
    await tester.pumpWidget(
      shellApp(
        dashboardChild: Builder(
          builder: (context) {
            dashboardBuilds += 1;
            return const Center(child: Text('stable-dashboard'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final buildsBeforeTap = dashboardBuilds;

    await tester.tap(find.byKey(const Key('shell-dashboard-destination')));
    await tester.pumpAndSettle();

    expect(dashboardBuilds, buildsBeforeTap);
    expect(find.text('stable-dashboard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact tab replacement slides Dashboard in without a blank frame',
    (tester) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        shellApp(
          initialLocation: '/settings',
          theme: ThemeData(platform: TargetPlatform.iOS),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('shell-dashboard-destination')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('dashboard'), findsOneWidget);
      expect(tester.getTopLeft(find.text('dashboard')).dx, greaterThan(0));

      await tester.pumpAndSettle();
      expect(find.text('dashboard'), findsOneWidget);
      expect(find.text('settings'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('system back from a root tab returns to Today first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(initialLocation: '/settings'));
    await tester.pumpAndSettle();
    expect(find.text('settings'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('dashboard'), findsOneWidget);
    expect(find.text('settings'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden routes do not falsely select a compact destination', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(initialLocation: '/daily-log'));
    await tester.pumpAndSettle();

    final dashboardSemantics = tester.widget<Semantics>(
      find
          .descendant(
            of: find.byKey(const Key('shell-dashboard-destination')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    final moreSemantics = tester.widget<Semantics>(
      find
          .descendant(
            of: find.byKey(const Key('shell-more-destination')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(dashboardSemantics.properties.selected, isFalse);
    expect(moreSemantics.properties.selected, isFalse);
  });

  testWidgets('navigation and quick add semantics are present', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Primary navigation'), findsOneWidget);
    expect(find.byKey(const Key('shell-quick-add')), findsOneWidget);
  });

  testWidgets('compact dock keeps one integrated quick add control', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(initialLocation: '/settings'));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
    expect(
      find.byKey(const Key('shell-dashboard-destination')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('shell-quick-add')), findsOneWidget);
    expect(find.byKey(const Key('shell-more-destination')), findsOneWidget);
  });

  testWidgets('compact hidden routes retain the integrated quick add dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(initialLocation: '/daily-log'));
    await tester.pumpAndSettle();

    final navigationRect = tester.getRect(
      find.byKey(const Key('glass-bottom-navigation')),
    );
    final quickAddRect = tester.getRect(
      find.byKey(const Key('shell-quick-add')),
    );
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const Key('shell-quick-add')), findsOneWidget);
    expect(navigationRect.contains(quickAddRect.center), isTrue);
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      '${locale.languageCode} quick add occupies a reserved navigation slot',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          shellApp(
            locale: locale,
            dashboardChild: const Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                key: Key('dashboard-bottom-data-card'),
                width: double.infinity,
                height: 120,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final quickAddRect = tester.getRect(
          find.byKey(const Key('shell-quick-add')),
        );
        final dataRect = tester.getRect(
          find.byKey(const Key('dashboard-bottom-data-card')),
        );
        final navigationRect = tester.getRect(
          find.byKey(const Key('glass-bottom-navigation')),
        );
        expect(quickAddRect.overlaps(dataRect), isFalse);
        expect(navigationRect.contains(quickAddRect.center), isTrue);
      },
    );
  }

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      '${locale.languageCode} compact dock mirrors safely at 160% text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          shellApp(locale: locale, textScaler: const TextScaler.linear(1.6)),
        );
        await tester.pumpAndSettle();

        final dashboardRect = tester.getRect(
          find.byKey(const Key('shell-dashboard-destination')),
        );
        final quickAddRect = tester.getRect(
          find.byKey(const Key('shell-quick-add')),
        );
        final moreRect = tester.getRect(
          find.byKey(const Key('shell-more-destination')),
        );

        expect(dashboardRect.height, greaterThanOrEqualTo(48));
        expect(quickAddRect.width, greaterThanOrEqualTo(48));
        expect(quickAddRect.height, greaterThanOrEqualTo(48));
        expect(moreRect.height, greaterThanOrEqualTo(48));
        if (locale.languageCode == 'ar') {
          expect(dashboardRect.center.dx, greaterThan(quickAddRect.center.dx));
          expect(quickAddRect.center.dx, greaterThan(moreRect.center.dx));
        } else {
          expect(dashboardRect.center.dx, lessThan(quickAddRect.center.dx));
          expect(quickAddRect.center.dx, lessThan(moreRect.center.dx));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('quick add sheet uses canonical motion timing', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pump();
    expect(find.byKey(const Key('quick-add-half-sheet')), findsOneWidget);
    await tester.tapAt(const Offset(16, 16));
    await tester.pump(PremiumMotionTokens.navigationDuration);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-half-sheet')), findsNothing);
  });

  testWidgets('quick add handle supports tap dismissal', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    final handleSize = tester.getSize(
      find.byKey(const Key('quick-add-drag-handle')),
    );
    expect(handleSize.width, greaterThanOrEqualTo(48));
    expect(handleSize.height, greaterThanOrEqualTo(48));
    await tester.tap(find.byKey(const Key('quick-add-drag-handle')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('quick-add-half-sheet')), findsNothing);
    expect(find.text('dashboard'), findsOneWidget);
  });

  testWidgets('quick add sheet supports drag dismissal', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('quick-add-drag-handle')),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('quick-add-half-sheet')), findsNothing);
    expect(find.text('dashboard'), findsOneWidget);
  });

  testWidgets('quick add handle moves with the sheet during a drag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('quick-add-half-sheet'));
    final initialTop = tester.getTopLeft(sheet).dy;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('quick-add-drag-handle'))),
    );
    // First cross the drag recognizer's touch slop, then send a second update
    // that must translate the complete modal surface while the pointer stays
    // down.
    await gesture.moveBy(const Offset(0, 24));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 96));
    await tester.pump();

    expect(tester.getTopLeft(sheet).dy, greaterThan(initialTop));

    await gesture.moveBy(const Offset(0, 500));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('quick add dismisses when the dimmed area is tapped', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-half-sheet')), findsOneWidget);

    await tester.tapAt(const Offset(40, 80));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('quick-add-half-sheet')), findsNothing);
    expect(find.text('dashboard'), findsOneWidget);
  });

  testWidgets('quick add barcode navigates after sheet teardown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final diary = QuickAddDiaryFixture();
    await tester.pumpWidget(shellApp(diary: diary));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Scan barcode'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('quick-add-half-sheet')), findsNothing);
    final destination = find.byKey(const Key('daily-log-action-barcode'));
    expect(destination, findsOneWidget);
    diary.expectAdmission(GoRouterState.of(tester.element(destination)).extra);
  });

  for (final origin in const <String>[
    '/nutrition',
    '/history',
    '/analytics',
    '/settings',
  ]) {
    testWidgets('Quick Add barcode cancels from $origin back to dashboard', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final diary = QuickAddDiaryFixture();
      await tester.pumpWidget(shellApp(initialLocation: origin, diary: diary));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('shell-quick-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Scan barcode'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('daily-log-from-/dashboard')),
        findsOneWidget,
      );
    });
  }

  testWidgets('Quick Add food search returns to its originating section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(initialLocation: '/history'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search or create food'));
    await tester.pumpAndSettle();
    expect(find.text('nutrition'), findsOneWidget);

    GoRouter.of(tester.element(find.text('nutrition'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('history'), findsOneWidget);
  });

  testWidgets('Arabic quick add exposes only implemented capabilities', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp(locale: const Locale('ar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-half-sheet')), findsOneWidget);
    expect(find.text('الوزن'), findsNothing);
    expect(find.text('تسجيل الطعام'), findsOneWidget);
    expect(find.text('الماء'), findsNothing);
    expect(find.text('مكتبة التمارين'), findsOneWidget);
    expect(find.textContaining('البحث عن طعام'), findsOneWidget);
    expect(find.textContaining('مسح الباركود'), findsOneWidget);
    expect(find.text('اسأل BIL'), findsNothing);
    expect(
      Directionality.of(tester.element(find.text('تسجيل الطعام'))),
      TextDirection.rtl,
    );
  });

  testWidgets('English quick add exposes only implemented capabilities', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-half-sheet')), findsOneWidget);
    expect(find.text('Weight'), findsNothing);
    expect(find.text('Log food'), findsOneWidget);
    expect(find.text('Water'), findsNothing);
    expect(find.text('Exercise library'), findsOneWidget);
    expect(find.text('Search or create food'), findsOneWidget);
    expect(find.textContaining('Scan barcode'), findsOneWidget);
    expect(find.text('Ask BIL'), findsNothing);
  });

  testWidgets('quick add exercise opens the real workout library route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(shellApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shell-quick-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exercise library'));
    await tester.pumpAndSettle();
    expect(find.text('workout-library'), findsOneWidget);
  });
}

Finder _visualWordmark(Key ownerKey) => find
    .ancestor(
      of: find.descendant(
        of: find.byKey(ownerKey),
        matching: find.text('BODY INTELLIGENCE LOG'),
      ),
      matching: find.byType(Row),
    )
    .first;
