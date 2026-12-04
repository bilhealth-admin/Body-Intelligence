import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:flutter/rendering.dart';
import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_review.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/dashboard/providers/dashboard_preferences_provider.dart';
import 'package:body_intelligence_log/features/dashboard/widgets/premium_dashboard_benchmark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Widget _dashboard({bool discoverOnly = false}) => SingleChildScrollView(
  padding: const EdgeInsets.all(16),
  child: PremiumDashboardBenchmark(
    arabic: false,
    actionTitle: '',
    actionReason: '',
    actionEvidence: '',
    confidence: '',
    onAction: null,
    dailyIntelligence: const SizedBox.shrink(),
    connectedHealth: const SizedBox(
      key: Key('reference-connected-device'),
      height: 252,
    ),
    bodyTwinSummary: '',
    bodyTwinEvidence: '',
    nutritionSummary: '',
    nutritionEvidence: '',
    trendSummary: '',
    trendEvidence: '',
    loggingItems: const [],
    caloriesConsumed: 640,
    caloriesGoal: 2100,
    carbohydratesConsumed: 85,
    carbohydratesGoal: 260,
    fatConsumed: 28,
    fatGoal: 70,
    proteinConsumed: 62,
    proteinGoal: 135,
    visibleSections: discoverOnly
        ? const {DashboardSectionIds.discover}
        : const {
            DashboardSectionIds.aiCoach,
            DashboardSectionIds.connectedHealth,
            DashboardSectionIds.calories,
            DashboardSectionIds.macros,
          },
    premiumUnlocked: true,
  ),
);

double _labelContrast(Color foreground, Color background) {
  final ink = Color.alphaBlend(foreground, background).computeLuminance();
  final paper = background.computeLuminance();
  return ink >= paper
      ? (ink + .05) / (paper + .05)
      : (paper + .05) / (ink + .05);
}

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'real Dashboard Today action contrast dark=$dark retains navigation',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final base = dark ? BilFlagshipTheme.dark() : BilFlagshipTheme.light();
        final theme = base.copyWith(
          colorScheme: base.colorScheme.copyWith(
            primary: const Color(0xFF2563EB),
            primaryContainer: const Color(0xFFE4EDFF),
          ),
        );
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(body: _dashboard()),
            ),
            GoRoute(
              path: '/daily-log',
              builder: (_, _) =>
                  const Scaffold(body: Text('contrast diary target')),
            ),
          ],
        );
        try {
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp.router(
                theme: theme,
                routerConfig: router,
                locale: const Locale('en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          final action = find.byKey(
            const Key('dashboard-reference-calories-edit'),
          );
          await tester.ensureVisible(action);
          await tester.pump();
          final label = find
              .descendant(of: action, matching: find.byType(Text))
              .first;
          final ink = tester
              .renderObject<RenderParagraph>(label)
              .text
              .style!
              .color!;
          final context = tester.element(label);
          expect(
            _labelContrast(ink, Theme.of(context).colorScheme.surface),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            Theme.of(context).colorScheme.primary,
            const Color(0xFF2563EB),
          );
          if (!dark) expect(ink, const Color(0xFF2563EB));
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, '/daily-log');
          expect(find.text('contrast diary target'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          router.dispose();
        }
      },
    );
  }

  for (final checking in [false, true]) {
    testWidgets(
      'Community is free and tappable while premium checking=$checking',
      (tester) async {
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: SingleChildScrollView(
                  child: PremiumDashboardBenchmark(
                    arabic: false,
                    actionTitle: '',
                    actionReason: '',
                    actionEvidence: '',
                    confidence: '',
                    onAction: null,
                    dailyIntelligence: const SizedBox.shrink(),
                    bodyTwinSummary: '',
                    bodyTwinEvidence: '',
                    nutritionSummary: '',
                    nutritionEvidence: '',
                    trendSummary: '',
                    trendEvidence: '',
                    loggingItems: const [],
                    visibleSections: const {DashboardSectionIds.discover},
                    premiumUnlocked: false,
                    premiumAccessResolved: !checking,
                    premiumAccessChecking: checking,
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/community',
              builder: (_, _) =>
                  const Scaffold(body: Text('Free Community destination')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              routerConfig: router,
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
            ),
          ),
        );
        await tester.pump();
        final tile = find.byKey(const Key('dashboard-community-free-tile'));
        await tester.ensureVisible(tile);
        await tester.pump();
        expect(
          find.descendant(
            of: tile,
            matching: find.byIcon(Icons.arrow_forward_rounded),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: tile,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
        expect(tile.hitTestable(), findsOneWidget);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text('Free Community destination'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets(
      '${locale.toLanguageTag()} workout tile opens videos and routines at 1.6x',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(body: _dashboard(discoverOnly: true)),
            ),
            GoRoute(
              path: '/wellness/workouts/routines',
              builder: (_, _) =>
                  const Scaffold(body: Text('Workout library route reached')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              locale: locale,
              routerConfig: router,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final label = CommunityReviewCopy.resolve(
          'Workout videos',
          BilLocalePolicy.canonicalTag(locale),
        )!;
        final tile = find.text(label);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text('Workout library route reached'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '${locale.toLanguageTag()} uses reference calorie and macro rows at 1.6x',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(body: _dashboard()),
            ),
            GoRoute(path: '/plans', builder: (_, _) => const SizedBox.shrink()),
            GoRoute(
              path: '/daily-log',
              builder: (_, _) => const SizedBox.shrink(),
            ),
            GoRoute(
              path: '/settings/nutrition-goals',
              builder: (_, _) => const SizedBox.shrink(),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              locale: locale,
              routerConfig: router,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final coach = find.byKey(const Key('dashboard-mobile-ai-coach-entry'));
        final device = find.byKey(const Key('reference-connected-device'));
        final calories = find.byKey(
          const Key('dashboard-reference-calories-card'),
        );
        final macros = find.byKey(const Key('dashboard-reference-macros-card'));
        expect(coach, findsOneWidget);
        expect(device, findsOneWidget);
        expect(calories, findsOneWidget);
        expect(macros, findsNothing);
        expect(find.byKey(const Key('dashboard-free-ad-slot')), findsOneWidget);
        expect(
          tester.getTopLeft(coach).dy,
          lessThan(tester.getTopLeft(device).dy),
        );
        expect(
          tester.getTopLeft(device).dy,
          lessThan(tester.getTopLeft(calories).dy),
        );
        final calorieCardSize = tester.getSize(calories);
        expect(
          find.byKey(const Key('dashboard-calories-macros-horizontal')),
          findsOneWidget,
        );

        expect(
          find.descendant(
            of: calories,
            matching: find.byType(LinearProgressIndicator),
          ),
          findsOneWidget,
        );
        final consumedValue = tester.widget<Text>(
          find.byKey(const Key('dashboard-reference-calorie-consumed-value')),
        );
        expect(consumedValue.textSpan?.toPlainText(), '640  cal / 2,100');
        expect(consumedValue.textDirection, TextDirection.ltr);
        final remainingValue = tester.widget<Text>(
          find.byKey(const Key('dashboard-reference-calorie-remaining-value')),
        );
        expect(remainingValue.textSpan?.toPlainText(), '1,460');
        expect(remainingValue.textDirection, TextDirection.ltr);

        final todayAction = find.byKey(
          const Key('dashboard-reference-calories-edit'),
        );
        expect(todayAction, findsOneWidget);
        expect(
          find.descendant(of: calories, matching: find.byType(TextButton)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: calories, matching: find.byType(IconButton)),
          findsNothing,
        );
        if (locale.languageCode == 'en') {
          expect(find.text('Calories'), findsOneWidget);
          expect(find.text('Today'), findsOneWidget);
          final todayText = tester.widget<Text>(find.text('Today'));
          expect(
            todayText.style?.fontFamily,
            Theme.of(
              tester.element(find.text('Today')),
            ).textTheme.labelLarge?.fontFamily,
          );
          expect(
            todayText.style?.color,
            Theme.of(tester.element(find.text('Today'))).colorScheme.primary,
          );
          final caloriesTitle = tester.widget<Text>(
            find.descendant(of: calories, matching: find.text('Calories')),
          );
          final todayLabel = tester.widget<Text>(
            find.descendant(of: calories, matching: find.text('Today')),
          );
          // Title and Today action have intentionally different hierarchy.
          expect(caloriesTitle.style?.fontSize, 15);
          expect(caloriesTitle.style?.fontWeight, FontWeight.w700);
          expect(todayLabel.style?.fontSize, 18);
          expect(todayLabel.style?.fontWeight, FontWeight.w800);
          expect(todayLabel.style?.letterSpacing, -.25);
          await tester.tap(todayAction);
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, '/daily-log');
          router.go('/');
          await tester.pumpAndSettle();
        }

        final carousel = find.byKey(
          const Key('dashboard-calories-macros-horizontal'),
        );
        final pageView = tester.widget<PageView>(carousel);
        pageView.controller!.jumpToPage(1);
        await tester.pumpAndSettle();
        expect(calories, findsNothing);
        expect(macros, findsOneWidget);
        expect(
          tester.getSize(macros).height,
          moreOrLessEquals(calorieCardSize.height, epsilon: 0.5),
        );
        expect(
          find.descendant(
            of: macros,
            matching: find.byType(LinearProgressIndicator),
          ),
          findsNWidgets(3),
        );
        expect(
          find.descendant(
            of: calories,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: macros,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
        expect(find.text('85 g'), findsOneWidget);
        expect(find.text('28 g'), findsOneWidget);
        expect(find.text('62 g'), findsOneWidget);
        expect(find.textContaining('/ 260', findRichText: true), findsNothing);
        expect(find.textContaining('/ 70', findRichText: true), findsNothing);
        expect(find.textContaining('/ 135', findRichText: true), findsNothing);
        if (!const {
          'ar',
          'en',
          'fr',
          'es',
          'tr',
        }.contains(locale.languageCode)) {
          for (final source in const {
            'Calories',
            'consumed',
            'left',
            'Edit goal',
            'Macros',
            'Carbs',
            'Fat',
            'Protein',
            'Premium nutrient goals',
            'See protein, carbs, and fat progress at a glance.',
          }) {
            expect(
              RuntimeCopy.resolve(source, locale.toLanguageTag()),
              isNotNull,
              reason: '${locale.toLanguageTag()} must review $source',
            );
          }
        }
        final rtl = const {'ar', 'fa', 'ur'}.contains(locale.languageCode);
        expect(
          Directionality.of(tester.element(macros)),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(
          find.descendant(
            of: macros,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Directionality &&
                  widget.textDirection == TextDirection.ltr,
            ),
          ),
          findsAtLeastNWidgets(3),
        );
        expect(tester.takeException(), isNull);

        // Unmount before the test binding checks Drift stream teardown timers.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
