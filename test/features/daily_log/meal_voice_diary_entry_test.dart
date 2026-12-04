import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_food_picker.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/food_translation_attribution.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/system_speech_disclosure_test_support.dart';

final _databaseOverride = StateProvider<AppDatabase>(
  (_) => throw StateError('An isolated QA database is required'),
);

class _NoRemoteFoodSearch extends TrustedFoodNetworkSearchResolver {
  const _NoRemoteFoodSearch();

  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async =>
      const [];
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() ready,
  String label,
) async {
  for (var i = 0; i < 80 && !ready(); i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
  expect(ready(), isTrue, reason: label);
}

bool Function() _mockSpeech(WidgetTester tester, {List<String>? calls}) {
  final messenger = tester.binding.defaultBinaryMessenger;
  var listening = false;
  final methods = {
    const MethodChannel('bil/speech'): (MethodCall call) {
      calls?.add(call.method);
      if (call.method == 'listen') listening = true;
      if (call.method == 'cancel' || call.method == 'stop') listening = false;
      if (call.method == 'available') return true;
      if (call.method == 'locales') return ['en-US', 'ar-JO'];
      return null;
    },
    const MethodChannel('bil/speech/events'): (MethodCall call) {
      calls?.add('events:${call.method}');
      return null;
    },
    const MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    ): (MethodCall call) =>
        call.method == 'checkPermissionStatus' ? 1 : null,
  };
  for (final entry in methods.entries) {
    messenger.setMockMethodCallHandler(
      entry.key,
      (call) async => entry.value(call),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(entry.key, null));
  }
  return () => listening;
}

Future<void> _emitTranscript(
  WidgetTester tester,
  String transcript,
  String speechLocale, {
  bool isFinal = true,
  String? expectedText,
}) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'bil/speech/events',
    const StandardMethodCodec().encodeSuccessEnvelope({
      'type': 'result',
      'words': transcript,
      'final': isFinal,
      'localeId': speechLocale,
    }),
    (_) {},
  );
  await tester.pumpAndSettle();
  final editor = find.byKey(const Key('editable-voice-food-candidate'));
  expect(
    tester.widget<TextField>(editor).controller?.text,
    expectedText ?? transcript,
  );
}

Future<void> _pickVoiceRow(
  WidgetTester tester,
  int index,
  String name, {
  String? exactSearch,
}) async {
  final open = find.byKey(ValueKey('voice-meal-pick-$index'));
  await tester.ensureVisible(open);
  await tester.tap(open);
  final picker = find.byType(NutritionFoodPicker);
  if (exactSearch != null) {
    final search = find.descendant(
      of: picker,
      matching: find.byType(TextField),
    );
    await _pumpUntil(
      tester,
      () => search.hitTestable().evaluate().length == 1,
      'The food-picker refinement field is visible',
    );
    await tester.enterText(search, exactSearch);
  }
  final identity = find.descendant(
    of: picker,
    matching: find.byWidgetPredicate(
      (widget) => widget is GoogleFoodNameText && widget.name == name,
    ),
  );
  final tile = find.ancestor(of: identity, matching: find.byType(ListTile));
  final add = find.descendant(
    of: tile,
    matching: find.byIcon(Icons.add_circle_outline),
  );
  await _pumpUntil(
    tester,
    () => add.hitTestable().evaluate().length == 1,
    'The requested food is available in its own row picker',
  );
  await tester.ensureVisible(add);
  await tester.tap(add);
  await tester.pumpAndSettle();
  expect(picker, findsNothing);
}

Future<void> _verifyMixedReview(
  WidgetTester tester, {
  required AppDatabase database,
  required String transcript,
  required String reviewedPhrase,
  required int chickenId,
  required int breadId,
  required String dayKey,
  required bool cancel,
  required Future<void> Function()? changeScope,
}) async {
  final original = find.byKey(const Key('voice-meal-original-transcript'));
  expect(tester.widget<Text>(original).data, transcript);
  expect(
    tester
        .widget<Text>(find.byKey(const Key('voice-meal-reviewed-transcript')))
        .data,
    reviewedPhrase,
  );
  expect(find.byKey(const Key('voice-meal-item-0')), findsOneWidget);
  expect(find.byKey(const Key('voice-meal-item-1')), findsOneWidget);
  final chickenAmount = find.byKey(const Key('voice-meal-quantity-0'));
  final breadAmount = find.byKey(const Key('voice-meal-quantity-1'));
  expect(
    double.parse(tester.widget<TextField>(chickenAmount).controller!.text),
    150,
  );
  expect(
    double.parse(tester.widget<TextField>(breadAmount).controller!.text),
    .5,
  );
  final save = find.byKey(const Key('voice-meal-save'));

  await _pickVoiceRow(tester, 0, 'Chicken');
  await _pickVoiceRow(tester, 1, 'Dry bread per weight');
  expect(find.text('اختر رغيفًا أو قطعة لها قيم حصة موثقة.'), findsOneWidget);
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
  expect(await database.select(database.mealItems).get(), isEmpty);
  expect(await database.select(database.meals).get(), isEmpty);
  await _pickVoiceRow(tester, 1, 'Bread loaf');

  await tester.ensureVisible(chickenAmount);
  await tester.enterText(chickenAmount, '١٢٠');
  await tester.pumpAndSettle();
  expect(await database.select(database.mealItems).get(), isEmpty);
  if (changeScope != null) await changeScope();

  final button = cancel ? find.byKey(const Key('voice-meal-cancel')) : save;
  await tester.ensureVisible(button);
  await tester.tap(button);
  // A queued second tap before the busy UI repaints must not duplicate rows.
  if (!cancel && changeScope == null) await tester.tap(button);
  await tester.pumpAndSettle();

  final rows = await database.select(database.mealItems).get();
  final buckets = await database.select(database.meals).get();
  if (cancel || changeScope != null) {
    expect(rows, isEmpty);
    expect(buckets, isEmpty);
    if (changeScope != null) {
      expect(
        find.text('تغيّرت اليومية. أغلق المراجعة وابدأ من جديد.'),
        findsOneWidget,
      );
    }
    return;
  }
  expect(original, findsNothing);
  expect(rows, hasLength(2));
  expect(buckets, hasLength(1));
  expect(buckets.single.type, 'lunch');
  expect(buckets.single.dayKey, dayKey);
  final byFood = {for (final row in rows) row.foodId: row};
  expect(byFood[chickenId]!.quantity, 120);
  expect(byFood[chickenId]!.servingUnitSnapshot, 'g');
  expect(byFood[chickenId]!.calories, closeTo(120, .001));
  expect(byFood[breadId]!.quantity, .5);
  expect(byFood[breadId]!.servingUnitSnapshot, 'piece');
  expect(byFood[breadId]!.calories, closeTo(100, .001));
}

Future<void> _expectDryRiceMeal(AppDatabase database, String dayKey) async {
  final meal = await database.select(database.meals).getSingle();
  final item = await database.select(database.mealItems).getSingle();
  final food = await (database.select(
    database.foods,
  )..where((food) => food.id.equals(item.foodId))).getSingle();
  expect(meal.type, 'lunch');
  expect(meal.dayKey, dayKey);
  expect(item.mealId, meal.id);
  expect(food.uuid, 'usda:2710838');
  expect(food.name, 'Rice, red, unenriched, dry, raw');
  expect(food.source, 'USDA FoodData Central — foundation');
  expect(item.quantity, 250);
  expect(item.servingUnitSnapshot, 'g');
  expect(item.servingSizeSnapshot, 100);
  expect(item.calories, closeTo(369.828 * 2.5, .001));
}

Future<void> _reviewCookedRiceAndChicken(
  WidgetTester tester,
  AppDatabase database,
) async {
  const cookedRice =
      'Rice, white, long-grain, regular, unenriched, cooked without salt';
  const chicken =
      'Chicken, broilers or fryers, breast, meat only, cooked, roasted';
  for (final (index, foodQuery, quantity) in [
    (0, 'رز مطبوخ', 1),
    (1, 'دجاج', 150),
  ]) {
    expect(
      tester.widget<Text>(find.byKey(ValueKey('voice-meal-item-$index'))).data,
      foodQuery,
    );
    final field = find.byKey(ValueKey('voice-meal-quantity-$index'));
    expect(
      double.parse(tester.widget<TextField>(field).controller!.text),
      quantity,
    );
  }
  await _pickVoiceRow(
    tester,
    0,
    cookedRice,
    exactSearch: 'rice white long grain regular unenriched cooked without salt',
  );
  await _pickVoiceRow(
    tester,
    1,
    chicken,
    exactSearch: 'chicken broilers breast meat only cooked roasted',
  );

  final unit = find.byKey(const Key('voice-meal-confirm-unit-0'));
  expect(tester.widget<CheckboxListTile>(unit).value, isFalse);
  expect(find.byKey(const Key('voice-meal-cup-basis-0')), findsOneWidget);
  final save = find.byKey(const Key('voice-meal-save'));
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
  expect(
    find.text('أكّد الوحدة المعروضة لهذه الكمية قبل الحفظ.'),
    findsOneWidget,
  );
  expect(await database.select(database.meals).get(), isEmpty);
  expect(await database.select(database.mealItems).get(), isEmpty);

  await tester.ensureVisible(unit);
  await tester.tap(unit);
  await tester.pumpAndSettle();
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
  expect(save, findsNothing);
  expect(tester.takeException(), isNull);
}

Future<void> _expectCookedRiceAndChicken(
  AppDatabase database,
  String dayKey,
) async {
  final meal = await database.select(database.meals).getSingle();
  expect(meal.dayKey, dayKey);
  expect(meal.type, 'lunch');

  final foods = {
    for (final food in await database.select(database.foods).get())
      food.id: food,
  };
  final saved = await database.select(database.mealItems).get();
  expect(saved, hasLength(2));
  expect(saved.map((item) => item.mealId), everyElement(meal.id));
  final byUsdaId = {for (final item in saved) foods[item.foodId]!.uuid: item};
  expect(byUsdaId.keys, unorderedEquals(['usda:169757', 'usda:171477']));
  final ownerKey = LocalDatabaseScope.keyForOwner('voice-draft-owner-a');
  for (final (id, grams, kcal) in [
    ('usda:169757', 158.0, 205.4),
    ('usda:171477', 150.0, 247.5),
  ]) {
    final item = byUsdaId[id]!;
    expect(item.quantity, grams);
    expect(item.servingUnitSnapshot, 'g');
    expect(item.calories, closeTo(kcal, .001));
    final evidence = MealFoodEvidence.read(item, ownerKey: ownerKey);
    expect(evidence.isValid, isTrue, reason: id);
    if (id == 'usda:169757') {
      expect(evidence.state, MealFoodEvidenceState.valid, reason: id);
      final conversion = evidence.portion!.quantity.evidence.conversion!;
      expect(conversion.source.ref, 'usda:169757:cup:85462');
      expect(conversion.inputAmount, 1);
      expect(conversion.gramsPerUnit, 158);
    } else {
      final food = foods[item.foodId]!;
      expect(food.source, startsWith('USDA FoodData Central'));
      expect(item.servingSizeSnapshot, 100);
      expect(item.protein, closeTo(46.53, .001));
      if (evidence.isModern) {
        expect(evidence.portion!.quantity.evidence.conversion, isNull);
      } else {
        expect(item.foodSourceSnapshot, food.source);
      }
    }
  }
}

void main() {
  for (final standalone in [true, false]) {
    for (final scenario in List<int>.generate(19, (index) => index)) {
      final continuesSpeech = scenario == 14;
      final excludeMisheard = scenario == 13;
      final mixed =
          (scenario >= 2 && scenario <= 4) ||
          excludeMisheard ||
          continuesSpeech;
      final fraction = scenario == 5;
      final riceAndLentils = scenario == 17 || scenario == 18;
      final unresolved = scenario == 6 || scenario == 7 || riceAndLentils;
      final combined = scenario == 6 || scenario == 17;
      final correctTwoHundredGrams = scenario == 16;
      final ambiguousFood = switch ((riceAndLentils, combined)) {
        (true, true) => (
          title: 'Cooked rice and lentils',
          arabic: 'رز وعدس',
          unit: 'g',
        ),
        (true, false) => (title: 'Cooked rice', arabic: 'رز', unit: 'g'),
        (false, true) => (
          title: 'Tea and honey drink',
          arabic: 'شاي وعسل',
          unit: 'ml',
        ),
        (false, false) => (title: 'Tea per 250 mL', arabic: 'شاي', unit: 'ml'),
      };
      final secondFoodTitle = riceAndLentils
          ? 'Cooked lentils'
          : 'Honey by weight';
      final milliliters = scenario == 8;
      final mixedInvalid = scenario == 11;
      final dryRice = scenario == 12;
      final cookedRiceAndChicken = scenario == 15;
      final realCatalog = dryRice || cookedRiceAndChicken;
      final invalidAmount = switch (scenario) {
        9 || 11 => 0,
        10 => -5,
        _ => null,
      };
      final cancel = scenario == 3;
      final invalidateAfterReview = scenario == 1 || scenario == 4;
      final surface = standalone ? 'Food Log' : 'Daily Log';
      final transition = switch (scenario) {
        0 => 'save reviewed quantity',
        1 => standalone ? 'owner round trip' : 'day round trip',
        2 => 'save mixed voice items atomically',
        3 => 'cancel mixed review',
        5 => 'save a fraction on an explicitly matched cup basis',
        6 => 'unresolved voice review in one dish',
        7 => 'unresolved voice review in separate foods',
        8 => 'preserve 250 milliliters of milk from voice to the diary',
        9 =>
          'correct a nonpositive voice portion recognized as zero before save',
        10 =>
          'correct a nonpositive voice portion recognized as negative before save',
        11 =>
          'correct a nonpositive voice portion without a partial mixed save',
        12 => 'preserve Arabic 0.25 kg of dry rice as 250 g after reopening',
        13 =>
          'reversibly exclude a misheard food and save only the included row',
        14 =>
          'continue after stopping and save both segments only after explicit review',
        15 => 'preserve cooked rice with its documented cup and chicken grams',
        16 => 'F021 correct ٢٠٠ grams to ١٢٠ before committing',
        17 => 'F004 select رز وعدس as one dish',
        18 => 'F004 separately select رز and عدس',
        _ => standalone ? 'mixed owner round trip' : 'mixed day round trip',
      };
      testWidgets(
        '$surface voice entry: $transition',
        (tester) async {
          tester.view.physicalSize = const Size(540, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final now = DateTime.now();
          final yesterday = DateTime(now.year, now.month, now.day - 1);
          final dayKey = yesterday.toIso8601String().split('T').first;
          final riceDirectory = realCatalog
              ? await tester.runAsync(
                  () => Directory.systemTemp.createTemp('bil-dry-rice-'),
                )
              : null;
          if (realCatalog) expect(riceDirectory, isNotNull);
          final databaseFile = riceDirectory == null
              ? null
              : File('${riceDirectory.path}/diary.sqlite');
          final database = AppDatabase.forTesting(
            DatabaseConnection(
              databaseFile == null
                  ? NativeDatabase.memory()
                  : NativeDatabase(databaseFile),
              closeStreamsSynchronously: true,
            ),
            localOwnerId: 'voice-draft-owner-a',
          );
          final other = standalone && invalidateAfterReview
              ? AppDatabase.forTesting(
                  DatabaseConnection(
                    NativeDatabase.memory(),
                    closeStreamsSynchronously: true,
                  ),
                  localOwnerId: 'voice-draft-owner-b',
                )
              : null;
          var reopenRiceMeal = false;
          addTearDown(() async {
            await database.close();
            if (riceDirectory == null || databaseFile == null) return;
            try {
              if (reopenRiceMeal) {
                final reopened = AppDatabase.forTesting(
                  NativeDatabase(databaseFile),
                  localOwnerId: 'voice-draft-owner-a',
                );
                try {
                  if (dryRice) {
                    await _expectDryRiceMeal(reopened, dayKey);
                  } else {
                    await _expectCookedRiceAndChicken(reopened, dayKey);
                  }
                } finally {
                  await reopened.close();
                }
              }
            } finally {
              if (await databaseFile.exists()) await databaseFile.delete();
              await riceDirectory.delete();
            }
          });
          if (other != null) addTearDown(other.close);
          final foods = FoodRepository(database);
          final foodId = await foods.addFood(
            name: 'Chicken',
            arabicName: 'دجاج',
            category: 'poultry',
            calories: 100,
            protein: 20,
            carbs: 0,
            fats: 3,
            servingSize: 100,
            servingUnit: 'g',
          );
          final int? breadId;
          final int? dryBreadId;
          if (mixed || mixedInvalid) {
            breadId = await foods.addFood(
              name: 'Bread loaf',
              arabicName: 'رغيف خبز',
              category: 'bread',
              servingSize: 1,
              servingUnit: 'piece',
              calories: 200,
              protein: 8,
              carbs: 39,
              fats: 2,
              source: 'label',
              verified: true,
            );
            dryBreadId = await foods.addFood(
              name: 'Dry bread per weight',
              arabicName: mixedInvalid ? 'خبز جاف بالغرام' : 'رغيف جاف بالغرام',
              category: 'bread',
              servingSize: 100,
              servingUnit: 'g',
              calories: 250,
              protein: 8,
              carbs: 50,
              fats: 2,
            );
          } else {
            breadId = null;
            dryBreadId = null;
          }
          final int? milkId;
          if (milliliters) {
            milkId = await foods.addFood(
              name: 'Milk by volume',
              arabicName: 'حليب بالحجم',
              category: 'dairy',
              servingSize: 100,
              servingUnit: 'ml',
              calories: 60,
              protein: 4,
              carbs: 5,
              fats: 3,
              source: 'label',
              verified: true,
            );
            await foods.addFood(
              name: 'Milk by weight',
              arabicName: 'حليب بالوزن',
              category: 'dairy',
              servingSize: 100,
              servingUnit: 'g',
              calories: 60,
              protein: 4,
              carbs: 5,
              fats: 3,
              source: 'label',
              verified: true,
            );
          } else {
            milkId = null;
          }
          if (fraction) {
            await foods.addFood(
              name: 'Cooked lentils by cup',
              arabicName: 'عدس مطبوخ بالكوب',
              category: 'lentils',
              servingSize: 1,
              servingUnit: 'cup',
              calories: 160,
              protein: 10,
              carbs: 28,
              fats: 1,
              source: 'label',
              verified: true,
            );
            await foods.addFood(
              name: 'Dry lentils by gram',
              arabicName: 'عدس جاف بالغرام',
              category: 'lentils',
              servingSize: 100,
              servingUnit: 'g',
              calories: 350,
              protein: 24,
              carbs: 60,
              fats: 1,
            );
          }
          int? ambiguousFoodId;
          int? secondFoodId;
          if (unresolved) {
            ambiguousFoodId = await foods.addFood(
              name: ambiguousFood.title,
              arabicName: ambiguousFood.arabic,
              category: riceAndLentils ? 'grains' : 'beverages',
              servingSize: 250,
              servingUnit: ambiguousFood.unit,
              calories: 200,
              protein: 10,
              carbs: 20,
              fats: 4,
              source: 'label',
              verified: true,
            );
            if (!combined) {
              secondFoodId = await foods.addFood(
                name: secondFoodTitle,
                arabicName: riceAndLentils ? 'عدس' : 'عسل',
                category: riceAndLentils ? 'legumes' : 'sweets',
                servingSize: 100,
                servingUnit: 'g',
                calories: 300,
                protein: 0,
                carbs: 75,
                fats: 0,
              );
            }
          }
          final container = ProviderContainer(
            overrides: [
              _databaseOverride.overrideWith((ref) => database),
              databaseProvider.overrideWith(
                (ref) => ref.watch(_databaseOverride),
              ),
              selectedLogDateProvider.overrideWith((ref) => yesterday),
              seedCatalogProvider.overrideWith((ref) async {}),
              foodRuntimeSearchAuthorityProvider.overrideWith((ref) {
                return FoodRuntimeSearchAuthority(
                  ref.watch(foodRepositoryProvider),
                  catalogResolver: () async => realCatalog
                      ? UsdaCoreCatalogRepository.open(
                          'assets/catalogs/bil_food_core.sqlite',
                        )
                      : null,
                  networkSearchResolver: const _NoRemoteFoodSearch(),
                );
              }),
            ],
          );
          final router = GoRouter(
            initialLocation: standalone
                ? '/daily-log?meal=lunch&action=voice&foodLog=1'
                : '/daily-log?meal=lunch&action=voice',
            routes: [
              GoRoute(
                path: '/daily-log',
                builder: (_, state) {
                  final parameters = state.uri.queryParameters;
                  return parameters['foodLog'] == '1'
                      ? FoodLogPage(
                          initialMealType: parameters['meal'],
                          initialAction: parameters['action'],
                        )
                      : DailyLogPage(
                          initialMealType: parameters['meal'],
                          initialAction: parameters['action'],
                        );
                },
              ),
            ],
          );

          final isArabic =
              standalone ||
              mixed ||
              fraction ||
              unresolved ||
              milliliters ||
              realCatalog ||
              correctTwoHundredGrams ||
              invalidAmount != null;
          const reviewedPhrase = '١٥٠ غرام دجاج ونص رغيف';
          final transcript = switch (scenario) {
            8 => '٢٥٠ مل حليب',
            9 => '٠ غرام دجاج',
            10 =>
              defaultTargetPlatform == TargetPlatform.android
                  ? '-٥ غرام دجاج'
                  : '−٥ غرام دجاج',
            11 => '١٥٠ غرام دجاج و٠ غرام خبز',
            12 => '٠٫٢٥ كغ أرز جاف',
            15 => 'كوب رز مطبوخ و١٥٠ غرام دجاج',
            16 => '٢٠٠غ دجاج',
            17 || 18 => 'رز وعدس',
            _ when mixed => '١٥٠ غرام دجاج ونصف رغيف',
            _ when fraction => '¾ كوب عدس',
            _ when unresolved => 'شاي وعسل',
            _ when standalone => '١٥٠غ دجاج',
            _ => '150 g Chicken',
          };
          final speechLocale = isArabic ? 'ar-JO' : 'en-US';
          final speechCalls = <String>[];
          int listenAttempts() =>
              speechCalls.where((call) => call == 'listen').length;
          final listening = _mockSpeech(tester, calls: speechCalls);
          try {
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp.router(
                  routerConfig: router,
                  locale: Locale(isArabic ? 'ar' : 'en'),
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
            if (defaultTargetPlatform == TargetPlatform.android) {
              await acceptSystemSpeechDisclosure(
                tester,
                settleAfterAccept: false,
              );
            }
            await _pumpUntil(
              tester,
              listening,
              'Native recognition was requested',
            );
            if (continuesSpeech) {
              const firstSegment = '١٥٠ غرام دجاج';
              const secondSegment = 'ونصف رغيف';
              await _emitTranscript(
                tester,
                firstSegment,
                speechLocale,
                isFinal: false,
              );
              final stop = find.byKey(const Key('stop-voice-food-candidate'));
              await tester.ensureVisible(stop);
              await tester.tap(stop);
              await tester.pumpAndSettle();
              expect(listening(), isFalse);
              expect(listenAttempts(), 1);
              expect(await database.select(database.mealItems).get(), isEmpty);

              await _emitTranscript(
                tester,
                'النص المتأخر للجولة الأولى',
                speechLocale,
                expectedText: firstSegment,
              );
              final resume = find.byKey(
                const Key('continue-voice-food-candidate'),
              );
              await tester.ensureVisible(resume);
              expect(resume.hitTestable(), findsOneWidget);
              expect(
                tester.widget<OutlinedButton>(resume).onPressed,
                isNotNull,
              );
              await tester.tap(resume);
              for (var frame = 0; frame < 80 && !listening(); frame++) {
                await tester.pump(const Duration(milliseconds: 30));
              }
              expect(
                listenAttempts(),
                2,
                reason:
                    'Expected two native microphone windows, calls=$speechCalls',
              );
              expect(listening(), isTrue);
              expect(
                speechCalls.where((call) => call == 'events:listen'),
                hasLength(1),
              );
              expect(speechCalls, isNot(contains('events:cancel')));

              await _emitTranscript(
                tester,
                'ونصف',
                speechLocale,
                isFinal: false,
                expectedText: '$firstSegment ونصف',
              );
              await _emitTranscript(
                tester,
                secondSegment,
                speechLocale,
                expectedText: transcript,
              );
              expect(await database.select(database.meals).get(), isEmpty);
              expect(await database.select(database.mealItems).get(), isEmpty);
            } else {
              await _emitTranscript(tester, transcript, speechLocale);
            }
            if (mixed && !continuesSpeech) {
              await tester.enterText(
                find.byKey(const Key('editable-voice-food-candidate')),
                reviewedPhrase,
              );
              await tester.pumpAndSettle();
            }
            expect(await database.select(database.mealItems).get(), isEmpty);
            final use = find.byKey(
              const Key('accept-reviewed-voice-candidate'),
            );
            await tester.ensureVisible(use);
            expect(use.hitTestable(), findsOneWidget);
            expect(tester.widget<FilledButton>(use).onPressed, isNotNull);
            await tester.tap(use);
            await tester.pumpAndSettle();
            await tester.runAsync(() async {
              await Future<void>.delayed(Duration.zero);
            });
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(use, findsNothing);
            if (cookedRiceAndChicken) {
              await _reviewCookedRiceAndChicken(tester, database);
              await _expectCookedRiceAndChicken(database, dayKey);
              reopenRiceMeal = true;
              return;
            }
            if (invalidAmount != null) {
              final amount = find.byKey(
                Key('voice-meal-quantity-${mixedInvalid ? 1 : 0}'),
              );
              final save = find.byKey(const Key('voice-meal-save'));
              expect(
                tester
                    .widget<Text>(
                      find.byKey(const Key('voice-meal-original-transcript')),
                    )
                    .data,
                transcript,
              );
              if (mixedInvalid) {
                final separate = find.byKey(
                  const Key('voice-meal-review-separately'),
                );
                expect(tester.widget<FilledButton>(save).onPressed, isNull);
                await tester.ensureVisible(separate);
                await tester.tap(separate);
                await tester.pumpAndSettle();
                expect(
                  tester
                      .widget<Text>(find.byKey(const Key('voice-meal-item-1')))
                      .data,
                  'خبز',
                );
              }
              await _pickVoiceRow(tester, 0, 'Chicken');
              if (mixedInvalid) {
                await _pickVoiceRow(tester, 1, 'Dry bread per weight');
              }
              expect(
                double.parse(tester.widget<TextField>(amount).controller!.text),
                invalidAmount,
              );
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              expect(
                find.text('اختر طعامًا لكل صف وأدخل كمية صحيحة لكل صنف.'),
                findsOneWidget,
              );
              expect(await database.select(database.meals).get(), isEmpty);
              expect(await database.select(database.mealItems).get(), isEmpty);

              await tester.ensureVisible(amount);
              await tester.enterText(amount, mixedInvalid ? '٥٠' : '١٢٠');
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              final rows = await database.select(database.mealItems).get();
              final meal = await database.select(database.meals).getSingle();
              expect(rows, hasLength(mixedInvalid ? 2 : 1));
              final chicken = rows.singleWhere((row) => row.foodId == foodId);
              expect(chicken.quantity, mixedInvalid ? 150 : 120);
              expect(chicken.servingUnitSnapshot, 'g');
              expect(chicken.calories, closeTo(chicken.quantity, .001));
              expect(rows.map((row) => row.mealId), everyElement(meal.id));
              if (mixedInvalid) {
                final bread = rows.singleWhere(
                  (row) => row.foodId == dryBreadId,
                );
                expect(bread.quantity, 50);
                expect(bread.servingUnitSnapshot, 'g');
                expect(bread.calories, closeTo(125, .001));
              }
              expect(meal.dayKey, dayKey);
              expect(meal.type, 'lunch');
              expect(tester.takeException(), isNull);
              return;
            }
            if (milliliters) {
              final amount = find.byKey(const Key('voice-meal-quantity-0'));
              final save = find.byKey(const Key('voice-meal-save'));
              expect(
                double.parse(tester.widget<TextField>(amount).controller!.text),
                250,
              );
              await _pickVoiceRow(tester, 0, 'Milk by weight');
              expect(
                find.text('اختر طعامًا تستخدم حصته وحدة الحجم المحددة.'),
                findsOneWidget,
              );
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              expect(await database.select(database.meals).get(), isEmpty);
              expect(await database.select(database.mealItems).get(), isEmpty);

              await _pickVoiceRow(tester, 0, 'Milk by volume');
              expect(
                double.parse(tester.widget<TextField>(amount).controller!.text),
                250,
              );
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              final row = await database.select(database.mealItems).getSingle();
              final meal = await database.select(database.meals).getSingle();
              expect(row.foodId, milkId);
              expect(row.quantity, 250);
              expect(row.servingUnitSnapshot, 'ml');
              expect(row.servingSizeSnapshot, 100);
              expect(row.calories, closeTo(150, .001));
              expect(row.protein, closeTo(10, .001));
              expect(row.mealId, meal.id);
              expect(meal.dayKey, dayKey);
              expect(meal.type, 'lunch');
              expect(tester.takeException(), isNull);
              return;
            }
            if (unresolved) {
              final quantities = find.byKey(const Key('voice-meal-quantity-0'));
              final save = find.byKey(const Key('voice-meal-save'));
              expect(tester.widget<FilledButton>(save).onPressed, isNull);
              expect(quantities, findsNothing);
              expect(
                tester
                    .widget<Text>(
                      find.byKey(const Key('voice-meal-original-transcript')),
                    )
                    .data,
                transcript,
              );
              final mode = find.byKey(
                Key(
                  combined
                      ? 'voice-meal-search-combined-dish'
                      : 'voice-meal-review-separately',
                ),
              );
              await tester.ensureVisible(mode);
              await tester.tap(mode);
              await tester.pumpAndSettle();
              expect(
                tester
                    .widget<Text>(find.byKey(const Key('voice-meal-item-0')))
                    .data,
                ambiguousFood.arabic,
              );
              expect(tester.widget<TextField>(quantities).enabled, isFalse);
              expect(tester.widget<TextField>(quantities).controller!.text, '');
              final quantity2 = find.byKey(const Key('voice-meal-quantity-1'));
              expect(quantity2, combined ? findsNothing : findsOneWidget);

              await _pickVoiceRow(tester, 0, ambiguousFood.title);
              expect(tester.widget<TextField>(quantities).enabled, isTrue);
              expect(tester.widget<TextField>(quantities).controller!.text, '');
              if (!combined) {
                await _pickVoiceRow(tester, 1, secondFoodTitle);
              }

              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              expect(await database.select(database.meals).get(), isEmpty);
              expect(await database.select(database.mealItems).get(), isEmpty);
              await tester.ensureVisible(quantities);
              await tester.enterText(quantities, '١٠٠');
              if (!combined) {
                await tester.ensureVisible(save);
                await tester.tap(save);
                await tester.pumpAndSettle();
                expect(await database.select(database.meals).get(), isEmpty);
                expect(
                  await database.select(database.mealItems).get(),
                  isEmpty,
                );
                await tester.ensureVisible(quantity2);
                await tester.enterText(quantity2, '٢٠');
              }
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              final rows = await database.select(database.mealItems).get();
              expect(rows, hasLength(combined ? 1 : 2));
              final first = rows.singleWhere(
                (row) => row.foodId == ambiguousFoodId,
              );
              expect(first.servingUnitSnapshot, ambiguousFood.unit);
              expect(first.quantity, 100);
              expect(first.servingSizeSnapshot, 250);
              expect(first.calories, closeTo(80, .001));
              expect(first.protein, closeTo(4, .001));
              if (!combined) {
                final second = rows.singleWhere(
                  (row) => row.foodId == secondFoodId,
                );
                expect(second.servingUnitSnapshot, 'g');
                expect(second.quantity, 20);
                expect(second.calories, closeTo(60, .001));
              }
              final meal = await database.select(database.meals).getSingle();
              expect(meal.dayKey, dayKey);
              expect(meal.type, 'lunch');
              expect(tester.takeException(), isNull);
              return;
            }
            if (fraction) {
              final amount = find.byKey(const Key('voice-meal-quantity-0'));
              expect(tester.widget<TextField>(amount).controller?.text, '0.75');
              await _pickVoiceRow(tester, 0, 'Dry lentils by gram');
              expect(
                find.text('اختر طعامًا له قياس كوب موثق ومحدد.'),
                findsOneWidget,
              );
              final save = find.byKey(const Key('voice-meal-save'));
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              expect(await database.select(database.meals).get(), isEmpty);
              expect(await database.select(database.mealItems).get(), isEmpty);
              await _pickVoiceRow(tester, 0, 'Cooked lentils by cup');
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();
              final row = await database.select(database.mealItems).getSingle();
              final meal = await database.select(database.meals).getSingle();
              expect(row.quantity, .75);
              expect(row.servingUnitSnapshot, 'cup');
              expect(row.calories, 120);
              expect(meal.dayKey, dayKey);
              expect(meal.type, 'lunch');
              expect(tester.takeException(), isNull);
              return;
            }
            if (excludeMisheard) {
              final first = find.byKey(const Key('voice-meal-include-0'));
              final second = find.byKey(const Key('voice-meal-include-1'));
              final save = find.byKey(const Key('voice-meal-save'));

              Future<void> toggle(Finder row) async {
                await tester.ensureVisible(row);
                await tester.tap(row);
                await tester.pumpAndSettle();
              }

              expect(tester.widget<Checkbox>(first).value, isTrue);
              expect(tester.widget<Checkbox>(second).value, isTrue);
              await toggle(first);
              await toggle(second);
              expect(tester.widget<FilledButton>(save).onPressed, isNull);
              expect(await database.select(database.mealItems).get(), isEmpty);

              await toggle(first);
              final restoredAmount = find.byKey(
                const Key('voice-meal-quantity-0'),
              );
              expect(
                double.parse(
                  tester.widget<TextField>(restoredAmount).controller!.text,
                ),
                150,
              );
              await toggle(first);
              await toggle(second);
              expect(find.byKey(const Key('voice-meal-pick-0')), findsNothing);
              expect(tester.widget<Checkbox>(second).value, isTrue);
              await _pickVoiceRow(tester, 1, 'Bread loaf');
              expect(await database.select(database.mealItems).get(), isEmpty);
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();

              final row = await database.select(database.mealItems).getSingle();
              final meal = await database.select(database.meals).getSingle();
              expect(row.foodId, breadId);
              expect(row.quantity, .5);
              expect(row.mealId, meal.id);
              expect(meal.dayKey, dayKey);
              expect(meal.type, 'lunch');
              expect(tester.takeException(), isNull);
              return;
            }
            if (continuesSpeech) {
              final transcriptKey = find.byKey(
                const Key('voice-meal-original-transcript'),
              );
              expect(tester.widget<Text>(transcriptKey).data, transcript);
              final save = find.byKey(const Key('voice-meal-save'));
              await _pickVoiceRow(tester, 0, 'Chicken');
              await _pickVoiceRow(tester, 1, 'Bread loaf');
              expect(await database.select(database.meals).get(), isEmpty);
              expect(await database.select(database.mealItems).get(), isEmpty);
              await tester.ensureVisible(save);
              await tester.tap(save);
              await tester.pumpAndSettle();

              final rows = await database.select(database.mealItems).get();
              final meal = await database.select(database.meals).getSingle();
              expect(meal.dayKey, dayKey);
              expect(meal.type, 'lunch');
              expect(rows, hasLength(2));
              expect(
                rows.singleWhere((row) => row.foodId == foodId).quantity,
                150,
              );
              expect(
                rows.singleWhere((row) => row.foodId == breadId).quantity,
                .5,
              );
              expect(rows.map((row) => row.mealId).toSet(), {meal.id});
              expect(tester.takeException(), isNull);
              return;
            }
            if (mixed) {
              await _verifyMixedReview(
                tester,
                database: database,
                transcript: transcript,
                reviewedPhrase: reviewedPhrase,
                chickenId: foodId,
                breadId: breadId!,
                dayKey: dayKey,
                cancel: cancel,
                changeScope: !invalidateAfterReview
                    ? null
                    : () async {
                        if (standalone) {
                          container.read(_databaseOverride.notifier).state =
                              other!;
                          await tester.pumpAndSettle();
                          container.read(_databaseOverride.notifier).state =
                              database;
                        } else {
                          container
                                  .read(selectedLogDateProvider.notifier)
                                  .state =
                              now;
                          await tester.pumpAndSettle();
                          container
                                  .read(selectedLogDateProvider.notifier)
                                  .state =
                              yesterday;
                        }
                        await tester.pumpAndSettle();
                      },
              );
              if (other != null) {
                expect(await other.select(other.mealItems).get(), isEmpty);
              }
              expect(tester.takeException(), isNull);
              return;
            }
            final expectedQuery = dryRice
                ? 'أرز جاف'
                : isArabic
                ? 'دجاج'
                : 'Chicken';
            final query = find.byWidgetPredicate(
              (widget) =>
                  widget is EditableText &&
                  widget.controller.text == expectedQuery,
            );
            await _pumpUntil(
              tester,
              () => query.evaluate().isNotEmpty,
              'Voice review must replace search text on the actual editable field',
            );
            if (dryRice && standalone) {
              await tester.pumpAndSettle();
              expect(
                await (database.select(database.foods)
                      ..where((food) => food.uuid.equals('usda:2710838')))
                    .getSingleOrNull(),
                isNull,
              );
            }
            final dailyAdd = find.byKey(
              const Key('daily-search-add-food-action'),
            );
            final result = standalone
                ? find.byKey(
                    Key(
                      dryRice
                          ? 'food-log-add-usda:2710838'
                          : 'food-log-add-$foodId',
                    ),
                  )
                : dryRice
                ? dailyAdd.first
                : dailyAdd;
            await _pumpUntil(
              tester,
              () =>
                  result.hitTestable().evaluate().length == 1 &&
                  (!standalone ||
                      tester.widget<IconButton>(result).onPressed != null),
              'The reviewed food must be selectable in diary search',
            );
            expect(await database.select(database.mealItems).get(), isEmpty);
            if (dryRice && !standalone) {
              final firstResultName = find
                  .descendant(
                    of: find.byKey(const Key('daily-meal-search-results')),
                    matching: find.byType(GoogleFoodNameText),
                  )
                  .first;
              expect(
                tester.widget<GoogleFoodNameText>(firstResultName).name,
                'Rice, red, unenriched, dry, raw',
              );
            }
            await tester.ensureVisible(result);
            await tester.tap(result);
            await tester.pumpAndSettle();
            if (dryRice) {
              final dryFood = await (database.select(
                database.foods,
              )..where((food) => food.uuid.equals('usda:2710838'))).getSingle();
              expect(dryFood.name, 'Rice, red, unenriched, dry, raw');
            }
            final amount = find.byKey(
              Key(
                standalone
                    ? 'food-log-serving-quantity-field'
                    : 'daily-log-serving-amount-field',
              ),
            );
            expect(amount, findsOneWidget);
            final entry = tester.widget<EditableText>(
              find.descendant(of: amount, matching: find.byType(EditableText)),
            );
            final parsedAmount = switch (scenario) {
              12 => .25,
              16 => 200,
              _ => 150,
            };
            expect(double.parse(entry.controller.text), parsedAmount);
            if (!standalone) {
              final unit = tester.widget<DropdownButtonFormField<String>>(
                find.byKey(const Key('daily-log-serving-unit-field')),
              );
              expect(unit.initialValue, dryRice ? 'kg' : 'g');
            } else if (dryRice) {
              final field = tester.widget<TextField>(
                find.descendant(of: amount, matching: find.byType(TextField)),
              );
              expect(field.decoration?.labelText, startsWith('kg '));
            }
            if (!dryRice) {
              await tester.ensureVisible(amount);
              await tester.enterText(amount, isArabic ? '١٢٠' : '120');
              await tester.pumpAndSettle();
            }
            expect(await database.select(database.mealItems).get(), isEmpty);

            if (invalidateAfterReview) {
              if (standalone) {
                container.read(_databaseOverride.notifier).state = other!;
                await tester.pumpAndSettle();
                container.read(_databaseOverride.notifier).state = database;
              } else {
                container.read(selectedLogDateProvider.notifier).state = now;
                await tester.pumpAndSettle();
                container.read(selectedLogDateProvider.notifier).state =
                    yesterday;
              }
              await tester.pumpAndSettle();
            }
            final confirm = find.byKey(
              Key(
                standalone
                    ? 'food-log-serving-confirm'
                    : 'daily-log-save-meal-action',
              ),
            );
            if (!invalidateAfterReview || confirm.evaluate().isNotEmpty) {
              await tester.ensureVisible(confirm);
              await tester.tap(confirm);
              await tester.pumpAndSettle();
            }

            final rows = await database.select(database.mealItems).get();
            final buckets = await database.select(database.meals).get();
            if (invalidateAfterReview) {
              expect(rows, isEmpty);
              expect(buckets, isEmpty);
              if (other != null) {
                expect(await other.select(other.mealItems).get(), isEmpty);
              }
            } else if (dryRice) {
              await _expectDryRiceMeal(database, dayKey);
              reopenRiceMeal = true;
            } else {
              expect(rows, hasLength(1));
              expect(rows.single.quantity, 120);
              expect(rows.single.servingUnitSnapshot, 'g');
              expect(rows.single.foodId, foodId);
              expect(buckets, hasLength(1));
              expect(buckets.single.type, 'lunch');
              expect(buckets.single.dayKey, dayKey);
              expect(rows.single.mealId, buckets.single.id);
            }
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            router.dispose();
            container.dispose();
            await tester.pumpAndSettle();
          }
        },
        variant: const TargetPlatformVariant({
          TargetPlatform.iOS,
          TargetPlatform.android,
        }),
      );
    }
  }
}
