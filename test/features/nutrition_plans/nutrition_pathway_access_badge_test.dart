import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/profile/providers/profile_auth_identity_provider.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/nutrition_plans/domain/pathways/carb_cycling.dart';
import 'package:body_intelligence_log/features/nutrition_plans/domain/pathways/smart_fat_loss.dart';
import 'package:body_intelligence_log/features/nutrition_plans/presentation/nutrition_pathways_page.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('pathway hero fits bundled Arabic fonts at large text sizes', (
    tester,
  ) async {
    final arabic = FontLoader('BILArabic')
      ..addFont(rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoNaskhArabic-Bold.ttf'));
    final display = FontLoader('BILDisplay')
      ..addFont(rootBundle.load('assets/fonts/Montserrat-Bold.ttf'));
    await tester.runAsync(() async {
      await arabic.load();
      await display.load();
      // Drain the engine font notification before text renderers attach.
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in ['ar', 'en']) {
      for (final scale in [1.0, 2.0, 3.0]) {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('$locale-$scale'),
            overrides: [
              activeNutritionPathwayProvider.overrideWithValue(
                AsyncData(carbCyclingPathway.id),
              ),
            ],
            child: MaterialApp(
              theme: BilFlagshipTheme.light(isArabic: locale == 'ar'),
              locale: Locale(locale),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: const NutritionPathwaysPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final pinnedHeader = find.byKey(
          const Key('nutrition-pathways-pinned-header'),
        );
        final headerBefore = tester.getRect(pinnedHeader);
        final hero = find.byKey(
          Key('nutrition-pathway-access-hero-${carbCyclingPathway.id}'),
        );
        await tester.scrollUntilVisible(
          hero,
          180,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(hero, findsOneWidget);
        expect(tester.getRect(pinnedHeader).topLeft, headerBefore.topLeft);
        expect(tester.takeException(), isNull, reason: '$locale / $scale');
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'pathway access badges are localized without repeated Premium text',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final freePlanId = carbCyclingPathway.id;
      final premiumPlanId = smartFatLossPathway.id;

      for (final localeAndPremiumLabel in const <(Locale, String)>[
        (Locale('en'), 'Premium'),
        (Locale('ar'), 'مميز'),
      ]) {
        final (locale, premiumLabel) = localeAndPremiumLabel;
        await tester.pumpWidget(
          ProviderScope(
            // Each locale is a fresh screen. The previous case deliberately
            // scrolls past the hero to inspect the compact access badge.
            key: ValueKey(locale.toLanguageTag()),
            overrides: [
              activeNutritionPathwayProvider.overrideWithValue(
                const AsyncData(null),
              ),
            ],
            child: MaterialApp(
              locale: locale,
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
              home: const NutritionPathwaysPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final premiumBadge = find.byKey(
          Key('nutrition-pathway-access-hero-$premiumPlanId'),
        );
        expect(premiumBadge, findsOneWidget);
        // Premium appears once at page level. Individual paid badges retain
        // localized screen-reader labels instead of repeating visible text.
        expect(find.text(premiumLabel), findsOneWidget);
        expect(
          find.descendant(of: premiumBadge, matching: find.text(premiumLabel)),
          findsNothing,
        );
        final premiumIconFinder = find.descendant(
          of: premiumBadge,
          matching: find.byType(Icon),
        );
        final premiumIcon = tester.widget<Icon>(premiumIconFinder);
        expect(premiumIcon.icon, Icons.lock_outline_rounded);
        expect(premiumIcon.color, const Color(0xFF614409));
        expect(premiumIcon.icon, isNot(Icons.circle));
        expect(premiumIcon.semanticLabel, premiumLabel);
        // Flutter merges the icon into the card's tappable semantics node.
        // Keep the access label exactly once alongside the plan description.
        expect(
          tester
              .getSemantics(premiumIconFinder)
              .label
              .split('\n')
              .where((label) => label == premiumLabel),
          hasLength(1),
        );

        final freeBadge = find.byKey(
          Key('nutrition-pathway-access-hero-$freePlanId'),
        );
        expect(freeBadge, findsOneWidget);
        expect(
          find.descendant(
            of: freeBadge,
            matching: find.text(locale.languageCode == 'ar' ? 'مجاني' : 'Free'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Icon>(
                find.descendant(of: freeBadge, matching: find.byType(Icon)),
              )
              .icon,
          Icons.lock_open_rounded,
        );

        final compactPremiumBadge = find.byKey(
          Key('nutrition-pathway-access-row-$premiumPlanId'),
        );
        await tester.scrollUntilVisible(
          compactPremiumBadge,
          260,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(compactPremiumBadge, findsOneWidget);
        expect(
          find.descendant(
            of: compactPremiumBadge,
            matching: find.text(premiumLabel),
          ),
          findsNothing,
        );
        final compactPremiumIcon = find.descendant(
          of: compactPremiumBadge,
          matching: find.byType(Icon),
        );
        expect(
          tester.widget<Icon>(compactPremiumIcon).icon,
          Icons.lock_outline_rounded,
        );
        expect(
          tester.widget<Icon>(compactPremiumIcon).semanticLabel,
          premiumLabel,
        );
        expect(
          tester
              .getSemantics(compactPremiumIcon)
              .label
              .split('\n')
              .where((label) => label == premiumLabel),
          hasLength(1),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: locale.toLanguageTag());
      }
    },
    semanticsEnabled: true,
  );

  testWidgets('pathways distinguish verified Free, paid, and unresolved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paidPlanId = smartFatLossPathway.id;
    final offer = find.byKey(
      const Key('nutrition-pathways-premium-page-label'),
    );
    final paidHero = find.byKey(
      Key('nutrition-pathway-access-hero-$paidPlanId'),
    );

    for (final plan in [CommercePlan.free, CommercePlan.premium, null]) {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const NutritionPathwaysPage()),
          GoRoute(
            path: '/plans',
            builder: (_, _) => const Scaffold(body: Text('plans target')),
          ),
          GoRoute(
            path: '/nutrition-plans/:id',
            builder: (_, _) => const Scaffold(body: Text('comparison target')),
          ),
        ],
      );
      final access = plan == null
          ? const AsyncLoading<SubscriptionState>()
          : AsyncData(
              SubscriptionState(
                plan: plan,
                entitlements: {
                  if (plan == CommercePlan.premium)
                    CommerceEntitlement.premiumPrograms,
                },
                authority: EntitlementAuthority.verifiedServer,
                canRestorePurchases: true,
                isPurchasable: true,
              ),
            );
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(plan),
          overrides: [
            activeNutritionPathwayProvider.overrideWithValue(
              const AsyncData(null),
            ),
            profileAuthIdentityProvider.overrideWith(
              (_) => Stream.value(
                const ProfileAuthIdentity(ownerId: 'test-owner', email: null),
              ),
            ),
            verifiedSubscriptionAccessProvider.overrideWithValue(access),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (plan == CommercePlan.free) {
        expect(offer, findsOneWidget);
        expect(
          find.descendant(
            of: paidHero,
            matching: find.byIcon(Icons.lock_outline_rounded),
          ),
          findsOneWidget,
        );
        await tester.tap(offer);
        await tester.pumpAndSettle();
        expect(find.text('plans target'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        await tester.ensureVisible(paidHero);
        await tester.pumpAndSettle();
        await tester.tap(paidHero);
        await tester.pumpAndSettle();
        expect(find.text('comparison target'), findsOneWidget);
      } else if (plan == CommercePlan.premium) {
        expect(offer, findsNothing);
        final icon = tester.widget<Icon>(
          find.descendant(
            of: paidHero,
            matching: find.byIcon(Icons.lock_open_rounded),
          ),
        );
        expect(icon.color, const Color(0xFF354654));
        expect(icon.semanticLabel, 'Premium, Active');
        await tester.ensureVisible(paidHero);
        await tester.pumpAndSettle();
        await tester.tap(paidHero);
        await tester.pumpAndSettle();
        expect(find.text('comparison target'), findsOneWidget);
      } else {
        expect(offer, findsNothing);
        expect(paidHero, findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
    }
  });
}
