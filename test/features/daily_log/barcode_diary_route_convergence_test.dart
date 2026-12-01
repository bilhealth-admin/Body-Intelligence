import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/services/runtime_permission_policy.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/repositories/first_meal_milestone.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_capture_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_identity.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/regional_barcode_network_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _barcode = '4006381333931';
const _labneBarcode = '8684000453459';

enum _ManualLabelAction { cancel, save, staleDate }

class _GrantedCamera extends BilRuntimePermissionPolicy {
  const _GrantedCamera();
  @override
  Future<BilRuntimePermissionState> status(
    BilRuntimeCapability capability,
  ) async => BilRuntimePermissionState.granted;
}

class _BarcodeGateway extends RegionalBarcodeNetworkResolver {
  _BarcodeGateway(this.status, {this.classifiedHousehold = false});
  final int status;
  final bool classifiedHousehold;
  int calls = 0;
  String? lastBarcode;

  @override
  Future<RegionalBarcodeLookup> resolve(String barcode) async {
    calls++;
    lastBarcode = barcode;
    if (classifiedHousehold) {
      return RegionalBarcodeLookup(
        food: null,
        product: ProductIdentity(
          barcode: barcode,
          kind: ProductKind.household,
          name: 'QA household cleaner',
          source: 'Fixture catalog',
          confidence: ProductIdentityConfidence.high,
        ),
        source: 'Fixture catalog',
        fromCache: false,
      );
    }
    return decodeGatewayForTesting(
      status,
      status == 404
          ? {'status': 'unresolved', 'gtin': barcode}
          : {'error': 'barcode_providers_unavailable'},
      barcode,
    );
  }
}

void main() {
  test(
    'only a matching, explicit gateway miss is a completed empty lookup',
    () {
      const gateway = RegionalBarcodeNetworkResolver();
      expect(
        gateway.decodeGatewayForTesting(404, {
          'status': 'unresolved',
          'gtin': _barcode,
        }, _barcode).unavailable,
        isFalse,
      );
      for (final (status, body) in <(int, Object?)>[
        (404, {'message': 'function unavailable'}),
        (404, {'status': 'unresolved', 'gtin': 'different'}),
        (503, {'error': 'barcode_providers_unavailable'}),
        (429, {'error': 'rate_limited'}),
        (200, {'status': 'found', 'gtin': _barcode}),
        (
          200,
          {
            'status': 'found',
            'gtin': _barcode,
            'payload': {'gtin': 'different', 'name': 'Incorrect product'},
          },
        ),
      ]) {
        expect(
          gateway.decodeGatewayForTesting(status, body, _barcode).unavailable,
          isTrue,
        );
      }
    },
  );

  test(
    'gateway outage keeps existing calories without filling unknown macros',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = FoodRepository(database);
      final gateway = _BarcodeGateway(503);
      await repository.addFood(
        name: 'Previously recorded drink',
        category: 'drink',
        barcode: _barcode,
        servingUnit: 'ml',
        servingSize: 125,
        calories: 50,
        protein: 0,
        carbs: 0,
        fats: 0,
        proteinKnown: false,
        carbsKnown: false,
        fatsKnown: false,
        source: 'Fixture package label',
      );
      final authority = FoodRuntimeSearchAuthority(
        repository,
        catalogResolver: () async => null,
        networkBarcodeResolver: gateway,
      );
      final result = await authority.lookupBarcodeJourney(_barcode);
      expect(gateway.calls, 1);
      expect(result.found, isTrue);
      expect(result.source, FoodRuntimeSearchSource.localOnly);
      expect(result.foods.single.calories, 50);
      expect(
        result.foods.single.nutrientEvidenceMask,
        NutrientEvidenceMask.bit(TrackedNutrient.calories),
      );
    },
  );

  for (final standalone in [false, true]) {
    for (final (barcode, status, expectedTitle, manualLabel) in [
      ('12345', 404, 'Invalid barcode', null),
      (_barcode, 404, 'Barcode not found', null),
      (_barcode, 503, 'Catalog unavailable', null),
      (_barcode, 404, 'Household product', null),
      (_barcode, 200, 'success', null),
      (_labneBarcode, 404, 'Barcode not found', _ManualLabelAction.cancel),
      (_barcode, 404, 'Barcode not found', _ManualLabelAction.save),
      if (!standalone)
        (_barcode, 404, 'Barcode not found', _ManualLabelAction.staleDate),
    ]) {
      testWidgets(
        '${standalone ? 'Food Log' : 'Daily Log'} scanner honors $expectedTitle'
        '${manualLabel == null ? '' : ' with manual label ${manualLabel.name}'}',
        (tester) async {
          tester.view.physicalSize = const Size(600, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final database = AppDatabase.forTesting(NativeDatabase.memory());
          final repository = FoodRepository(database);
          final gateway = _BarcodeGateway(
            status,
            classifiedHousehold: expectedTitle == 'Household product',
          );
          var launches = 0;
          if (status == 200) {
            await repository.addFood(
              name: 'Fixture milk',
              category: 'drink',
              barcode: _barcode,
              servingUnit: 'ml',
              servingSize: 125,
              calories: 50,
              protein: 4,
              carbs: 6,
              fats: 3,
              source: 'Fixture package label',
              verified: true,
            );
          }
          await PreferencesRepository(
            database,
          ).set(firstMealCelebrationPreferenceKey, 'done');
          final date = DateTime(2026, 11, 26);
          final now = DateTime.now().toUtc();
          final subscription = SubscriptionState(
            plan: CommercePlan.premium,
            entitlements: const {CommerceEntitlement.advancedIntelligence},
            authority: EntitlementAuthority.verifiedServer,
            startedAt: now.subtract(const Duration(days: 1)),
            currentPeriodEndsAt: now.add(const Duration(days: 7)),
            isPurchasable: true,
            canRestorePurchases: true,
          );
          final router = GoRouter(
            initialLocation: '/daily-log?action=barcode',
            routes: [
              GoRoute(
                path: '/daily-log',
                builder: (_, state) {
                  final action = state.uri.queryParameters['action'];
                  return standalone
                      ? FoodLogPage(
                          initialMealType: 'lunch',
                          initialAction: action,
                        )
                      : DailyLogPage(
                          initialMealType: 'lunch',
                          initialAction: action,
                        );
                },
              ),
            ],
          );
          Finder keyed(String value) => find.byKey(Key(value));
          try {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  databaseProvider.overrideWithValue(database),
                  foodRepositoryProvider.overrideWithValue(repository),
                  seedCatalogProvider.overrideWith((ref) async {}),
                  selectedLogDateProvider.overrideWith((ref) => date),
                  verifiedSubscriptionStateProvider.overrideWithValue(
                    AsyncData(subscription),
                  ),
                  dailyLogRuntimePermissionPolicyProvider.overrideWithValue(
                    const _GrantedCamera(),
                  ),
                  dailyLogBarcodeScannerLauncherProvider.overrideWithValue((
                    _,
                  ) async {
                    launches++;
                    return manualLabel == _ManualLabelAction.cancel
                        ? '٨٦٨٤٠٠٠٤٥٣٤٥٩'
                        : barcode;
                  }),
                  foodRuntimeSearchAuthorityProvider.overrideWithValue(
                    FoodRuntimeSearchAuthority(
                      repository,
                      catalogResolver: () async => null,
                      networkBarcodeResolver: gateway,
                    ),
                  ),
                ],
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
            await tester.pumpAndSettle();
            expect(launches, 1);
            expect(await database.select(database.mealItems).get(), isEmpty);
            if (status != 200) {
              expect(find.text(expectedTitle), findsOneWidget);
              expect(gateway.calls, barcode == '12345' ? 0 : 1);
              final labelAction = keyed('diary-barcode-enter-label');
              if (expectedTitle != 'Barcode not found') {
                expect(labelAction, findsNothing);
              }
              if (manualLabel != null) {
                expect(gateway.lastBarcode, barcode);
                expect(await database.select(database.foods).get(), isEmpty);
                expect(await database.select(database.meals).get(), isEmpty);
                await tester.tap(labelAction);
                await tester.pumpAndSettle();
                expect(find.text('Enter label values'), findsOneWidget);
                final barcodeField = find.widgetWithText(
                  TextFormField,
                  'Barcode',
                );
                final barcodeEditor = tester.widget<EditableText>(
                  find.descendant(
                    of: barcodeField,
                    matching: find.byType(EditableText),
                  ),
                );
                expect(barcodeEditor.readOnly, isTrue);
                expect(barcodeEditor.controller.text, barcode);
                final name = find.widgetWithText(TextFormField, 'Product name');
                final calories = find.widgetWithText(
                  TextFormField,
                  'Calories (kcal)',
                );
                expect(
                  tester.widget<TextFormField>(name).controller!.text,
                  isEmpty,
                );
                expect(
                  tester.widget<TextFormField>(calories).controller!.text,
                  isEmpty,
                );

                if (manualLabel != _ManualLabelAction.cancel) {
                  await tester.enterText(name, 'QA local printed label');
                  final basis = keyed('custom-product-label-basis');
                  await tester.ensureVisible(basis);
                  await tester.tap(basis);
                  await tester.pumpAndSettle();
                  await tester.tap(find.text('Per 100 g').last);
                  await tester.pumpAndSettle();
                  await tester.ensureVisible(calories);
                  await tester.enterText(calories, '100');
                  FocusManager.instance.primaryFocus?.unfocus();
                  await tester.pumpAndSettle();
                  if (manualLabel == _ManualLabelAction.staleDate) {
                    final page = tester.element(find.byType(DailyLogPage));
                    final container = ProviderScope.containerOf(
                      page,
                      listen: false,
                    );
                    final selected = container.read(
                      selectedLogDateProvider.notifier,
                    );
                    selected.state = date.add(const Duration(days: 1));
                    await tester.pumpAndSettle();
                    selected.state = date;
                    await tester.pumpAndSettle();
                  }
                  final saveLabel = find.widgetWithText(FilledButton, 'Save');
                  await tester.ensureVisible(saveLabel);
                  await tester.runAsync(() async {
                    await tester.tap(saveLabel);
                    await database.select(database.foods).get();
                  });
                  await tester.pumpAndSettle();
                }

                if (manualLabel == _ManualLabelAction.save) {
                  final food = await database
                      .select(database.foods)
                      .getSingle();
                  expect(
                    (food.barcode, food.name, food.servingSize, food.calories),
                    (barcode, 'QA local printed label', 100, 100),
                  );
                  expect(food.isCustom, isTrue);
                  expect(food.verified, isFalse);
                  expect(
                    keyed(
                      standalone
                          ? 'food-log-serving-quantity-field'
                          : 'daily-log-serving-amount-field',
                    ),
                    findsOneWidget,
                  );
                } else {
                  if (manualLabel == _ManualLabelAction.staleDate) {
                    expect(
                      find.text(
                        'Could not save this food. Review the values and try again.',
                      ),
                      findsOneWidget,
                    );
                  }
                  await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
                  await tester.pumpAndSettle();
                  expect(await database.select(database.foods).get(), isEmpty);
                }
                expect(await database.select(database.meals).get(), isEmpty);
                expect(
                  await database.select(database.mealItems).get(),
                  isEmpty,
                );
                expect(tester.takeException(), isNull);
                return;
              }
              await tester.tap(find.text('OK'));
              await tester.pumpAndSettle();
              expect(await database.select(database.mealItems).get(), isEmpty);
              return;
            }
            expect(gateway.calls, 0);
            expect(keyed('barcode-food-review-title'), findsOneWidget);
            await tester.tap(keyed('barcode-food-review-confirm'));
            await tester.pumpAndSettle();
            expect(await database.select(database.mealItems).get(), isEmpty);
            final amount = keyed(
              standalone
                  ? 'food-log-serving-quantity-field'
                  : 'daily-log-serving-amount-field',
            );
            expect(
              tester
                  .widget<EditableText>(
                    find.descendant(
                      of: amount,
                      matching: find.byType(EditableText),
                    ),
                  )
                  .controller
                  .text,
              standalone ? '125.0' : '125',
            );
            final save = keyed(
              standalone
                  ? 'food-log-serving-confirm'
                  : 'daily-log-save-meal-action',
            );
            await tester.ensureVisible(save);
            await tester.pumpAndSettle();
            expect(save.hitTestable(), findsOneWidget);
            await tester.tap(save);
            await tester.pumpAndSettle();
            final item = await database.select(database.mealItems).getSingle();
            final meal = await database.select(database.meals).getSingle();
            expect(item.quantity, 125);
            expect(item.servingUnitSnapshot, 'ml');
            expect(meal.type, 'lunch');
            expect(meal.dayKey, '2026-11-26');
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
            router.dispose();
            await database.close();
          }
        },
      );
    }
  }
}
