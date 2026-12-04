import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/wellness/presentation/recipe_library_page.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
    'verified Free recipe card opens the film before subscription plans',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1050));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      const owner = 'recipe-upgrade-preview-fixture';
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => RecipeLibraryPage(
              initialCatalog: [for (var i = 0; i < 4; i++) _recipe(i)],
              remoteImageDeliveryEnabled: false,
            ),
          ),
          GoRoute(
            path: '/plans',
            builder: (_, state) => Scaffold(
              body: Text('Plans: ${state.uri.queryParameters['focus']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            verifiedEntitlementOwnerSeedProvider.overrideWithValue(owner),
            verifiedEntitlementOwnerProvider.overrideWith(
              (_) => Stream.value(owner),
            ),
            verifiedSubscriptionStateProvider.overrideWith(
              (_) async => SubscriptionState(
                plan: CommercePlan.free,
                entitlements: FreePlan.entitlements,
                authority: EntitlementAuthority.verifiedServer,
                isPurchasable: true,
                canRestorePurchases: true,
              ),
            ),
            storefrontCatalogConfiguredProvider.overrideWithValue(false),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: const [Locale('en')],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('recipe-search-field')),
        'Fixture recipe',
      );
      await tester.pumpAndSettle();

      final upgrade = find.descendant(
        of: find.byKey(const ValueKey('recipe-premium-gate-preview-recipe-2')),
        matching: find.byKey(const ValueKey('premium-collection-upgrade')),
      );
      await tester.ensureVisible(upgrade);
      await tester.tap(upgrade);
      await tester.pumpAndSettle();

      final sheet = find.byKey(
        const ValueKey('premium-feature-upgrade-preview-sheet'),
      );
      final plans = find.text('Plans: subscription');
      expect(sheet, findsOneWidget);
      expect(find.text('1,500 nutrition-aware recipes'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('premium-feature-upgrade-preview-film')),
        findsOneWidget,
      );
      expect(plans, findsNothing);
      Navigator.of(tester.element(sheet)).pop(false);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(plans, findsNothing);

      await tester.tap(upgrade);
      await tester.pumpAndSettle();
      final confirm = find.byKey(const ValueKey('premium-route-upgrade-cta'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(plans, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

RecipeCatalogSummary _recipe(int index) => RecipeCatalogSummary(
  id: 'preview-recipe-$index',
  fingerprint: index.toRadixString(16).padLeft(64, '0'),
  shard: 0,
  ordinal: index,
  primaryLocale: 'en',
  title: 'Fixture recipe $index',
  localizedTitles: {'en': 'Fixture recipe $index'},
  totalMinutes: 18,
  mealTypes: const ['lunch'],
  dietTags: const ['balanced'],
  allergens: const [],
  imageStatus: 'placeholder',
  region: 'egypt',
  cuisine: 'egypt',
);
