import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/food_basis_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/paid_plan_catalog.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/food_page.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/regional_barcode_network_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnmatchedBarcode extends FoodRuntimeSearchAuthority {
  _UnmatchedBarcode(FoodRepository repository)
    : super(repository, catalogResolver: () async => null);

  @override
  Future<FoodRuntimeBarcodeResult> lookupBarcodeJourney(
    String rawBarcode, {
    int limit = 50,
  }) async => FoodRuntimeBarcodeResult(
    status: FoodRuntimeBarcodeStatus.notFound,
    foods: const [],
    source: FoodRuntimeSearchSource.localOnly,
    normalizedBarcode: rawBarcode,
  );
}

class _ReportedBarcodeMiss extends RegionalBarcodeNetworkResolver {
  final lookups = <String>[];

  @override
  Future<RegionalBarcodeLookup> resolve(String barcode) async {
    lookups.add(barcode);
    return decodeGatewayForTesting(404, {
      'status': 'unresolved',
      'gtin': barcode,
    }, barcode);
  }
}

Future<void> _mountFoodPage(
  WidgetTester tester, {
  required AppDatabase database,
  required String owner,
  required FoodRepository repository,
  required FoodRuntimeSearchAuthority authority,
}) async {
  final paid = SubscriptionState(
    plan: CommercePlan.premium,
    entitlements: PaidPlanCatalog.composedEntitlementsFor(CommercePlan.premium),
    authority: EntitlementAuthority.verifiedServer,
    isPurchasable: true,
    canRestorePurchases: true,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        foodRepositoryProvider.overrideWithValue(repository),
        foodRuntimeSearchAuthorityProvider.overrideWithValue(authority),
        foodsProvider.overrideWith((_) => Stream.value(const [])),
        favoriteFoodsProvider.overrideWith((_) => Stream.value(const [])),
        recentFoodsProvider.overrideWith((_) => Stream.value(const [])),
        verifiedEntitlementOwnerIdProvider.overrideWithValue(owner),
        verifiedSubscriptionAccessProvider.overrideWithValue(AsyncData(paid)),
      ],
      child: const MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: FoodPage(embedded: true, userOwnedOnly: true),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (weight, packCount, expected) in const [
    ('170', '4', (170.0, 'g')),
    ('', '1', (1.0, 'serving')),
  ]) {
    testWidgets(
      'QA 37 label form keeps pack count $packCount separate from weight "$weight"',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const owner = 'synthetic-qa-37';
        final database = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: owner,
        );
        addTearDown(database.close);
        await tester.runAsync(() => database.select(database.foods).get());
        final repository = FoodRepository(database);
        await _mountFoodPage(
          tester,
          database: database,
          owner: owner,
          repository: repository,
          authority: _UnmatchedBarcode(repository),
        );

        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          expect(finder.hitTestable(), findsOneWidget);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        Future<void> type(Finder field, String value) async {
          await tester.ensureVisible(field);
          await tester.pumpAndSettle();
          await tester.enterText(field, value);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const Key('food-primary-add-action')));
        await tap(find.byKey(const Key('food-add-manual-barcode')));
        final barcodeInput = find.widgetWithText(TextField, 'Barcode digits');
        await tester.enterText(barcodeInput, '021130078622');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        await tap(find.widgetWithText(FilledButton, 'Enter label values'));

        final basis = find.byKey(const Key('custom-product-label-basis'));
        final servingWeight = find.byKey(
          const Key('custom-product-label-serving-weight'),
        );
        expect(servingWeight, findsNothing);
        await tap(basis);
        await tap(find.text('Per serving').last);
        expect(servingWeight, findsOneWidget);
        if (weight.isNotEmpty) await type(servingWeight, weight);
        await type(
          find.byKey(const Key('custom-product-label-package-servings')),
          packCount,
        );
        await type(
          find.widgetWithText(TextFormField, 'Product name'),
          'QA label',
        );
        await type(
          find.widgetWithText(TextFormField, 'Calories (kcal)'),
          '170',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        final save = find.widgetWithText(FilledButton, 'Save');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(save);
          await database.select(database.foods).get();
        });
        await tester.pumpAndSettle();
        final foods = (await tester.runAsync(
          () => database.select(database.foods).get(),
        ))!;
        final food = foods.single;
        expect((food.servingSize, food.servingUnit), expected);
        expect(food.calories, 170);
        expect(food.barcode, '021130078622');
        final evidence = FoodBasisEvidence.read(
          food,
          ownerKey: database.localStorageScope,
        );
        expect(evidence.isValid, isTrue);
        expect(evidence.basisGrams, weight.isEmpty ? null : 170);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets('QA 66 unrecognized retail labne opens a blank label', (
    tester,
  ) async {
    const retailBarcode = '8684000453459';
    const owner = 'qa-labne-barcode';
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: owner,
    );
    addTearDown(database.close);
    await tester.runAsync(() => database.select(database.foods).get());
    final repository = FoodRepository(database);
    final gateway = _ReportedBarcodeMiss();
    await _mountFoodPage(
      tester,
      database: database,
      owner: owner,
      repository: repository,
      authority: FoodRuntimeSearchAuthority(
        repository,
        catalogResolver: () async => UsdaCoreCatalogRepository.open(
          'assets/catalogs/bil_food_core.sqlite',
        ),
        networkBarcodeResolver: gateway,
      ),
    );

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      expect(finder.hitTestable(), findsOneWidget);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> expectNoWrites() async {
      await tester.runAsync(() async {
        expect(await database.select(database.foods).get(), isEmpty);
        expect(await database.select(database.meals).get(), isEmpty);
        expect(await database.select(database.mealItems).get(), isEmpty);
      });
    }

    try {
      await tap(find.byKey(const Key('food-primary-add-action')));
      await tap(find.byKey(const Key('food-add-manual-barcode')));
      final input = find.widgetWithText(TextField, 'Barcode digits');
      await tester.enterText(input, retailBarcode);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(gateway.lookups, [retailBarcode]);
      expect(find.text('Barcode not found'), findsOneWidget);
      await expectNoWrites();

      await tap(find.widgetWithText(FilledButton, 'Enter label values'));
      final barcode = find.widgetWithText(TextFormField, 'Barcode');
      expect(
        tester.widget<TextFormField>(barcode).controller?.text,
        retailBarcode,
      );
      final basis = find.byKey(const Key('custom-product-label-basis'));
      final form = find.ancestor(of: basis, matching: find.byType(Form));
      final inputs = tester.widgetList<TextFormField>(
        find.descendant(of: form, matching: find.byType(TextFormField)),
      );
      expect(inputs, isNotEmpty);
      expect(
        inputs
            .map((field) => field.controller!.text)
            .where((text) => text.isNotEmpty),
        [retailBarcode],
      );
      await tap(find.widgetWithText(FilledButton, 'Save'));
      expect(find.text('Enter label values'), findsOneWidget);
      expect(find.text('Required'), findsWidgets);
      await expectNoWrites();

      await tap(find.widgetWithText(TextButton, 'Cancel'));
      expect(find.text('Enter label values'), findsNothing);
      await expectNoWrites();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
