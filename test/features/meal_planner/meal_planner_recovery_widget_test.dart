import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/meal_planner/domain/planner_recipe_display.dart';
import '../../support/bil_waiting_indicators.dart';
import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/meal_planner/domain/meal_plan.dart';
import 'package:body_intelligence_log/features/meal_planner/services/meal_plan_engine.dart';
import 'package:body_intelligence_log/features/meal_planner/services/planner_grocery_export.dart';
import 'package:body_intelligence_log/features/meal_planner/services/planner_grocery_partner_provider.dart';
import 'package:body_intelligence_log/features/meal_planner/services/planner_pantry_photo_reader.dart';
import 'package:body_intelligence_log/features/meal_planner/services/released_meal_plan.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_vision_image_preprocessor.dart';
import 'package:body_intelligence_log/features/meal_planner/presentation/meal_planner_page.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

const _weekKey = 'mealPlanner.week.v1';
const _checksKey = 'mealPlanner.groceryChecks.v1';
late final ReleasedMealPlanCatalog _release;

final _ownerRepositoryProvider = StateProvider<PreferencesRepository?>(
  (ref) => null,
);

final class _ControlledRepository extends PreferencesRepository {
  _ControlledRepository(super.database);

  bool offline = false;
  bool rejectMutation = false;
  Completer<void>? readGate;
  Completer<void>? writeGate;
  int attemptedMutations = 0;

  @override
  Future<String?> get(String key) async {
    if (readGate case final gate?) await gate.future;
    if (offline) throw StateError('synthetic offline');
    return super.get(key);
  }

  @override
  Future<bool> mutateIfUnchanged({
    required Map<String, String?> expected,
    Map<String, String> set = const {},
    Iterable<String> remove = const [],
    bool Function()? isCurrent,
  }) async {
    attemptedMutations++;
    if (writeGate case final gate?) await gate.future;
    if (rejectMutation) throw StateError('synthetic write failure');
    return super.mutateIfUnchanged(
      expected: expected,
      set: set,
      remove: remove,
      isCurrent: isCurrent,
    );
  }
}

WeeklyMealPlan _plan(String id) => WeeklyMealPlan(
  createdAt: DateTime(2026, 10, 25),
  meals: [PlannedMeal(day: 0, recipeId: id)],
);

Future<void> _seed(PreferencesRepository repo, String id) async {
  await repo.set(_weekKey, _plan(id).encode());
}

Future<void> _pumpPlanner(
  WidgetTester tester,
  PreferencesRepository repository, {
  Size size = const Size(390, 844),
  Locale locale = const Locale('en'),
  GoRouter? router,
  bool settle = true,
  PlannerPantryPhotoReader? photoReader,
  PlannerPantryPhotoRecognition? photoRecognition,
  PlannerGroceryPartnerAccess? groceryPartner,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesRepositoryProvider.overrideWithValue(repository),
        releasedMealPlanCatalogProvider.overrideWithValue(_release),
        if (photoReader != null)
          plannerPantryPhotoReaderProvider.overrideWithValue(photoReader),
        if (photoRecognition != null)
          plannerPantryPhotoRecognitionProvider.overrideWithValue(
            photoRecognition,
          ),
        if (groceryPartner != null)
          plannerGroceryPartnerAccessProvider.overrideWith(
            (_) => groceryPartner,
          ),
      ],
      child: router == null
          ? MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const MealPlannerPage(),
            )
          : MaterialApp.router(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              routerConfig: router,
            ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Future<void> _dispose(WidgetTester tester, AppDatabase database) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await database.close();
  await tester.binding.setSurfaceSize(null);
}

class _FixturePantryPhotoNormalizer implements MealVisionImagePreprocessor {
  @override
  Future<MealVisionPreparedImage> prepare({
    required List<int> bytes,
    required String mimeType,
  }) async => MealVisionPreparedImage(
    bytes: Uint8List.fromList(bytes),
    mimeType: mimeType,
    sha256: sha256.convert(bytes).toString(),
    width: 2,
    height: 2,
    reencoded: true,
    orientationCorrected: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final repository = RecipeReleaseRepository();
    _release = ReleasedMealPlanCatalog(repository);
    final shards = <int>{};
    for (final summary in await repository.loadIndex()) {
      if (shards.add(summary.shard)) await repository.loadDetail(summary);
    }
  });

  testWidgets('grocery partner asks first and sends only measured shortages', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = _ControlledRepository(database);
    addTearDown(() => _dispose(tester, database));
    await repository.set(
      'mealPlanner.recipeGroceries.v1',
      jsonEncode({
        'week': null,
        'recipes': {
          'test': [
            {'key': 'release:rice', 'ingredient': 'rice', 'grams': 125},
            {'key': 'release:salt', 'ingredient': 'salt', 'grams': 20},
          ],
        },
      }),
    );
    await repository.set(_checksKey, '["release:salt"]');
    const url = 'https://www.instacart.com/store/shopping_lists/test-list';
    final requests = <Map<String, Object?>>[];
    final opens = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    messenger.setMockMethodCallHandler(launcher, (call) async {
      opens.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final connector = InstacartGroceryReviewConnector(
      approvedMarkets: ['US'],
      requestReviewPage:
          ({required verifiedMarket, required shoppingList}) async {
            expect(verifiedMarket, 'US');
            requests.add(shoppingList);
            return requests.length == 1 ? null : url;
          },
    );
    await _pumpPlanner(
      tester,
      repository,
      size: const Size(720, 1100),
      groceryPartner: PlannerGroceryPartnerAccess(
        market: 'US',
        platform: TargetPlatform.android,
        connector: connector,
      ),
    );
    await tester.tap(find.text('Grocery list'));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('review-meal-plan-on-instacart'));
    final confirm = find.byKey(const Key('confirm-meal-plan-instacart-review'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    expect(opens, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(opens, isEmpty);
    expect(
      find.byKey(const Key('copy-meal-plan-grocery-list')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('share-meal-plan-grocery-list')),
      findsOneWidget,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    final rows = requests.last['line_items'] as List;
    expect(rows, hasLength(1));
    expect((rows.single as Map)['line_item_measurements'], [
      {'quantity': 125.0, 'unit': 'g'},
    ]);
    expect(opens.single.arguments['url'], url);
    expect(await repository.get(_checksKey), '["release:salt"]');
    expect(await database.select(database.mealItems).get(), isEmpty);
  });

  testWidgets('date choices stay a draft until a plan is generated', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = _ControlledRepository(db);
    addTearDown(() => _dispose(tester, db));
    await _pumpPlanner(tester, repo, size: const Size(700, 1100));
    final dateRange = find.byKey(const Key('select-meal-plan-dates'));
    final day = find.byKey(const ValueKey('meal-planner-date-1'));
    await tester.ensureVisible(dateRange);
    await tester.tap(dateRange);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(day).selected, isTrue);
    await tester.tap(day);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-meal-plan-dates')));
    await tester.pumpAndSettle();
    expect(await repo.get(_weekKey), isNull);
    final generate = find.byKey(const Key('generate-weekly-meal-plan'));
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pumpAndSettle();
    expect(await db.select(db.mealItems).get(), isEmpty);
    final plan = WeeklyMealPlan.decode((await repo.get(_weekKey))!);
    expect(plan.schedule?.duration, 7);
    expect(plan.meals.map((meal) => meal.day), [0, 2, 3, 4, 5, 6]);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpPlanner(tester, repo, size: const Size(700, 1100));
    await tester.ensureVisible(dateRange);
    await tester.tap(dateRange);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(day).selected, isFalse);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'new week opens the exact released recipe and keeps the shopping check when reopened',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const MealPlannerPage()),
          GoRoute(
            path: '/wellness/recipes',
            builder: (_, state) => Scaffold(
              body: Text('recipe=${state.uri.queryParameters['recipe']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _pumpPlanner(
        tester,
        repo,
        router: router,
        size: const Size(700, 1200),
      );
      final generate = find.byKey(const Key('generate-weekly-meal-plan'));
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pumpAndSettle();
      final week = WeeklyMealPlan.decode((await repo.get(_weekKey))!);
      expect(week.meals.map((m) => m.recipeId).toSet(), hasLength(7));
      final first = find.byKey(const ValueKey('planned-recipe-0'));
      await tester.ensureVisible(first);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('recipe=${week.meals.first.recipeId}'), findsOneWidget);
      expect(await db.select(db.mealItems).get(), isEmpty);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final firstCheck = find.byType(CheckboxListTile).first;
      final key = tester.widget<CheckboxListTile>(firstCheck).key!;
      await tester.ensureVisible(firstCheck);
      await tester.tap(firstCheck);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpPlanner(tester, repo, size: const Size(700, 1200));
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(find.byKey(key)).value, isTrue);
    },
  );

  testWidgets(
    'general pantry photo sends only after consent and keeps names editable',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      final reader = PlannerPantryPhotoReader(
        pick: (_) async => XFile.fromData(
          Uint8List.fromList(img.encodeJpg(img.Image(width: 2, height: 2))),
        ),
        readBarcodes: (_) async => [],
        loadLocalFoods: () async => [],
      );
      var probes = 0;
      var uploads = 0;
      final service = PlannerPantryPhotoRecognition(
        preprocessor: _FixturePantryPhotoNormalizer(),
        exchange:
            ({body, requestId, required isCurrent, required abort}) async {
              const purpose = 'pantry_photo_ingredients';
              if (body == null) {
                probes++;
                return (
                  status: 200,
                  data: {
                    'purpose': purpose,
                    'schema_version': 1,
                    'policy_version': '1',
                    'available': true,
                    'max_image_bytes': 2 * 1024 * 1024,
                  },
                );
              }
              uploads++;
              return (
                status: 200,
                data: {
                  'purpose': purpose,
                  'schema_version': 1,
                  'request_id': requestId,
                  'response_locale': 'en',
                  'candidates': [
                    {'name': 'Onion', 'confidence': .81},
                    {'name': 'Olive oil', 'confidence': .68},
                  ],
                },
              );
            },
      );
      await _pumpPlanner(
        tester,
        repo,
        size: const Size(700, 1200),
        photoReader: reader,
        photoRecognition: service,
      );
      Future<void> tap(Key key) async {
        final target = find.byKey(key);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(const Key('open-planner-pantry'));
      await tap(const Key('pantry-choose-photo-gallery'));
      expect(probes, 0);
      expect(uploads, 0);
      await tap(const Key('pantry-suggest-photo-ingredients'));
      expect(probes, 1);
      expect(uploads, 0);
      await tap(const Key('pantry-keep-photo-local'));
      expect(uploads, 0);
      expect(find.text('Onion'), findsNothing);

      await tap(const Key('pantry-suggest-photo-ingredients'));
      await tap(const Key('pantry-consent-photo-upload'));
      expect(probes, 2);
      expect(uploads, 1);
      expect(find.textContaining('Gemini 81%'), findsOneWidget);
      expect(
        find.byKey(const Key('pantry-suggest-photo-ingredients')),
        findsNothing,
      );
      await tap(const ValueKey('pantry-remove-entry-1'));
      await tap(const ValueKey('pantry-edit-entry-0'));
      final name = find.byKey(const Key('pantry-entry-name'));
      final amount = find.byKey(const Key('pantry-entry-amount'));
      expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
      await tester.enterText(name, 'Red onion');
      await tester.enterText(amount, '100');
      await tap(const Key('pantry-entry-unit'));
      await tester.tap(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is DropdownMenuItem<PlannerPantryUnit> &&
                  widget.value == PlannerPantryUnit.g,
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(name, findsNothing);
      expect(find.text('Red onion'), findsOneWidget);
      expect(find.textContaining('Gemini 81%'), findsNothing);
      expect(repo.attemptedMutations, 0);
      expect(await repo.get(PlannerHomeInventory.storageKey), isNull);
      expect(await db.select(db.mealItems).get(), isEmpty);
    },
  );

  testWidgets(
    'local pantry package photo keeps the name editable until confirmation',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      const storage = 'mealPlanner.recipeGroceries.v1';
      const barcode = '4006381333931';
      final sources = <ImageSource>[];
      final reader = PlannerPantryPhotoReader(
        pick: (source) async {
          sources.add(source);
          return XFile.fromData(img.encodePng(img.Image(width: 2, height: 2)));
        },
        readBarcodes: (_) async => [barcode],
        loadLocalFoods: () async => const [
          UnifiedFood(
            id: 'package-onion',
            name: 'Packaged onion',
            barcode: barcode,
            serving: FoodServing(amount: 100, unit: 'g', grams: 100),
            nutrients: {},
            source: FoodDataSource.custom,
            sourceLabel: 'Local catalog',
            verified: false,
            isCustom: true,
          ),
        ],
      );
      await _pumpPlanner(
        tester,
        repo,
        size: const Size(700, 1200),
        photoReader: reader,
      );
      final open = find.byKey(const Key('open-planner-pantry'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(sources, isEmpty);

      final gallery = find.byKey(const Key('pantry-choose-photo-gallery'));
      await tester.ensureVisible(gallery);
      await tester.tap(gallery);
      await tester.pumpAndSettle();
      expect(sources, [ImageSource.gallery]);
      expect(
        find.byKey(const Key('pantry-photo-review-preview')),
        findsOneWidget,
      );

      final edit = find.byKey(const ValueKey('pantry-edit-entry-0'));
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final name = find.byKey(const Key('pantry-entry-name'));
      final amount = find.byKey(const Key('pantry-entry-amount'));
      expect(tester.widget<TextField>(name).controller!.text, 'Packaged onion');
      expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
      await tester.enterText(name, 'Onion');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(repo.attemptedMutations, 0);
      expect(await repo.get(storage), isNull);

      final confirm = find.byKey(const Key('confirm-pantry-ingredients'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('pantry-photo-review-preview')),
        findsNothing,
      );
      final recipes = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>).value.startsWith(
              'pantry-open-recipe-',
            ),
      );
      expect(recipes, findsNWidgets(3));
      expect(await repo.get(storage), isNull);
      expect(await db.select(db.mealItems).get(), isEmpty);
    },
  );

  testWidgets(
    'confirmed pantry text opens real recipe choices and saves only requested groceries',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _pumpPlanner(tester, repo, size: const Size(700, 1200));
      const storage = 'mealPlanner.recipeGroceries.v1';

      final open = find.byKey(const Key('open-planner-pantry'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('pantry-ingredient-text'));
      final confirm = find.byKey(const Key('confirm-pantry-ingredients'));
      final add = find.byKey(const Key('pantry-add-entries'));
      await tester.enterText(
        input,
        '٢٥٠ مل onion, remove this before matching',
      );
      await tester.pump();
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pantry-remove-entry-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pantry-edit-entry-0')));
      await tester.pumpAndSettle();
      final edited = find.byKey(const Key('pantry-entry-name'));
      expect(tester.widget<TextField>(edited).controller!.text, 'onion');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('pantry-entry-amount')))
            .controller!
            .text,
        '250.0',
      );
      await tester.enterText(edited, 'Onion');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(await repo.get(storage), isNull);
      expect(await db.select(db.mealItems).get(), isEmpty);
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      final matches = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>).value.startsWith(
              'pantry-open-recipe-',
            ),
      );
      expect(matches, findsNWidgets(3));
      expect(await repo.get(storage), isNull);

      final firstMissing = find
          .byWidgetPredicate(
            (widget) =>
                widget.key is ValueKey<String> &&
                (widget.key as ValueKey<String>).value.startsWith(
                  'pantry-add-groceries-',
                ),
          )
          .first;
      await tester.ensureVisible(firstMissing);
      await tester.tap(firstMissing);
      await tester.pumpAndSettle();
      expect(repo.attemptedMutations, 1);
      expect(
        find.text('Missing items added to your grocery list.'),
        findsOneWidget,
      );
      final saved = jsonDecode((await repo.get(storage))!) as Map;
      final recipes = saved['recipes'] as Map;
      final rows = recipes.values.single as List;
      expect(rows, isNotEmpty);
      expect(
        rows.map((item) => (item as Map)['ingredient']),
        isNot(contains('onion')),
      );
      final itemKey = ValueKey<String>((rows.first as Map)['key'] as String);
      expect(await repo.get(_weekKey), isNull);
      expect(await db.select(db.mealItems).get(), isEmpty);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final check = find.byKey(itemKey);
      await tester.ensureVisible(check);
      expect(tester.widget<CheckboxListTile>(check).value, isFalse);
      await tester.tap(check);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpPlanner(tester, repo, size: const Size(700, 1200));
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(check).value, isTrue);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pantry labels render in all 25 exact app locales', (
    tester,
  ) async {
    const names = {
      'en': 'Ingredients at home',
      'ar': 'المكونات المتوفرة في البيت',
      'fr': 'Ingrédients à la maison',
      'es': 'Ingredientes que tienes en casa',
      'tr': 'Evdeki malzemeler',
      'de': 'Zutaten zu Hause',
      'it': 'Ingredienti che hai in casa',
      'pt-BR': 'Ingredientes que você tem em casa',
      'pt-PT': 'Ingredientes que tem em casa',
      'ur': 'گھر میں موجود اجزا',
      'fa': 'مواد موجود در خانه',
      'hi': 'घर में मौजूद सामग्री',
      'id': 'Bahan yang ada di rumah',
      'ms': 'Bahan yang ada di rumah',
      'ja': '家にある食材',
      'ko': '집에 있는 재료',
      'zh-Hans': '家里现有食材',
      'zh-Hant': '家裡現有的食材',
      'ru': 'Ингредиенты дома',
      'bn': 'বাড়িতে থাকা উপকরণ',
      'vi': 'Nguyên liệu có sẵn ở nhà',
      'th': 'วัตถุดิบที่มีที่บ้าน',
      'pl': 'Składniki w domu',
      'nl': 'Ingrediënten in huis',
      'uk': 'Інгредієнти вдома',
    };
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = _ControlledRepository(db);
    addTearDown(() => _dispose(tester, db));
    expect(names.keys.toSet(), BilLocalePolicy.productionTags);
    const openKey = Key('open-planner-pantry');
    const confirmKey = Key('confirm-pantry-ingredients');
    const inputKey = Key('pantry-ingredient-text');
    for (final locale in names.entries) {
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpPlanner(
        tester,
        repo,
        locale: BilLocalePolicy.localeFromTag(locale.key),
        size: const Size(650, 1100),
      );
      final open = find.byKey(openKey);
      expect(
        find.descendant(of: open, matching: find.text(locale.value)),
        findsOneWidget,
        reason: locale.key,
      );
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final input = tester.widget<TextField>(find.byKey(inputKey));
      final confirm = tester.widget<FilledButton>(find.byKey(confirmKey));
      expect(input.decoration!.labelText, isNotEmpty, reason: locale.key);
      expect((confirm.child as Text).data, isNotEmpty, reason: locale.key);
      if (locale.key != 'en') {
        expect(
          input.decoration!.labelText,
          isNot('Ingredient names'),
          reason: locale.key,
        );
        expect(
          (confirm.child as Text).data,
          isNot('Confirm and find recipes'),
          reason: locale.key,
        );
      }
      expect(tester.takeException(), isNull, reason: locale.key);
    }
    expect(repo.attemptedMutations, 0);
  });

  testWidgets(
    'selected Coach recipe only replaces its dated slot after approval',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      final original = await repo.get(_weekKey);
      final available = await _release.generate(
        const MealPlanPreferences(),
        const DietaryPreferences(),
        previousIds: {},
      );
      final choice = available.details.values.first;
      final router = GoRouter(
        initialLocation:
            '/meal-planner?recipeId=${choice.summary.id}&date=2026-10-25',
        routes: [
          GoRoute(
            path: '/meal-planner',
            builder: (_, state) => MealPlannerPage(
              proposalRecipeId: state.uri.queryParameters['recipeId'],
              proposalDayKey: state.uri.queryParameters['date'],
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _pumpPlanner(
        tester,
        repo,
        router: router,
        size: const Size(700, 1100),
      );
      final action = find.byKey(const Key('review-proposed-plan-recipe'));
      final confirm = find.byKey(
        const Key('confirm-planned-recipe-replacement'),
      );
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text(choice.summary.titleFor('en')), findsOneWidget);
      expect(find.text('Sunday, October 25, 2026'), findsOneWidget);
      expect(repo.attemptedMutations, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await repo.get(_weekKey), original);

      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      final current = WeeklyMealPlan.decode((await repo.get(_weekKey))!);
      expect(current.createdAt, DateTime(2026, 10, 25));
      expect(current.meals.single.day, 0);
      expect(current.meals.single.recipeId, choice.summary.id);
      expect(
        current.meals.single.releaseFingerprint,
        choice.summary.fingerprint,
      );
      expect(repo.attemptedMutations, 1);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(
        find.text('This recipe is already planned for that date.'),
        findsOneWidget,
      );

      router.go('/meal-planner?recipeId=${choice.summary.id}&date=2026-10-24');
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Saturday, October 24, 2026'), findsOneWidget);
      expect(repo.attemptedMutations, 1);
      await tester.tap(find.byKey(const Key('confirm-plan-proposed-recipe')));
      await tester.pumpAndSettle();
      final expanded = WeeklyMealPlan.decode((await repo.get(_weekKey))!);
      expect(expanded.meals.map(expanded.dateFor), [
        DateTime(2026, 10, 24),
        DateTime(2026, 10, 25),
      ]);
      expect(expanded.meals.last.toJson(), current.meals.single.toJson());
      expect(repo.attemptedMutations, 2);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(
        find.text('This recipe is already planned for that date.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a Coach proposal starts the first plan only for the current date',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      final available = await _release.generate(
        const MealPlanPreferences(),
        const DietaryPreferences(),
        previousIds: {},
      );
      final choice = available.details.values.first;
      final route = '/meal-planner?recipeId=${choice.summary.id}';
      final router = GoRouter(
        initialLocation: '$route&date=2026-12-05',
        routes: [
          GoRoute(
            path: '/meal-planner',
            builder: (_, state) => MealPlannerPage(
              proposalRecipeId: state.uri.queryParameters['recipeId'],
              proposalDayKey: state.uri.queryParameters['date'],
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _pumpPlanner(
        tester,
        repo,
        router: router,
        size: const Size(700, 1100),
      );
      final review = find.byKey(const Key('review-proposed-plan-recipe'));
      final confirm = find.byKey(const Key('confirm-plan-proposed-recipe'));
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(await repo.get(_weekKey), isNull);
      repo.writeGate = Completer<void>();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(repo.attemptedMutations, 1);
      router.go('$route&date=2026-12-06');
      await tester.pumpAndSettle();
      repo.writeGate!.complete();
      await tester.pumpAndSettle();
      expect(await repo.get(_weekKey), isNull);

      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Sunday, December 6, 2026'), findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      final plan = WeeklyMealPlan.decode((await repo.get(_weekKey))!);
      expect(plan.dateFor(plan.meals.single), DateTime(2026, 12, 6));
      expect(plan.meals.single.recipeId, choice.summary.id);
      expect(repo.attemptedMutations, 2);
      expect(await db.select(db.mealItems).get(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food matrix 89 applies servings to the saved meals and refreshes grocery quantities',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      final originalWeek = await repo.get(_weekKey);
      await repo.set(_checksKey, jsonEncode(['Red lentils (cups)']));
      await _pumpPlanner(tester, repo, size: const Size(700, 1200));
      const itemKey = ValueKey('Red lentils (cups)');
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      var grocery = tester.widget<CheckboxListTile>(find.byKey(itemKey));
      expect((grocery.subtitle! as Text).data, '1');
      expect(grocery.value, isTrue);

      await tester.tap(find.text('Preferences'));
      await tester.pumpAndSettle();
      final servings = find.byType(Slider).last;
      await tester.ensureVisible(servings);
      tester.widget<Slider>(servings).onChanged!(6);
      await tester.pumpAndSettle();

      // Draft quantities do not affect the saved shopping list.
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      grocery = tester.widget<CheckboxListTile>(find.byKey(itemKey));
      expect((grocery.subtitle! as Text).data, '1');
      expect(grocery.value, isTrue);

      await tester.tap(find.text('Preferences'));
      await tester.pumpAndSettle();
      final apply = find.byKey(const Key('apply-servings-to-current-week'));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();

      expect(await repo.get(_weekKey), originalWeek);
      expect(
        jsonDecode((await repo.get('mealPlanner.preferences.v1'))!)['servings'],
        6,
      );
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      grocery = tester.widget<CheckboxListTile>(find.byKey(itemKey));
      expect((grocery.subtitle! as Text).data, '3');
      expect(grocery.value, isFalse, reason: 'The old check covered one cup.');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food matrix 90 confirms an allergy-filtered recipe then refreshes the shopping list',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      const dietary = DietaryPreferences(allergens: {DietaryAllergen.milk});
      await repo.set(DietaryPreferences.storageKey, dietary.encode());
      final original = WeeklyMealPlan(
        createdAt: DateTime(2026, 10, 25),
        meals: const [
          PlannedMeal(day: 0, recipeId: 'yogurt_oats'),
          PlannedMeal(day: 1, recipeId: 'chickpea_bowl'),
        ],
      );
      await repo.set(_weekKey, original.encode());
      await repo.set(_checksKey, jsonEncode(['Chickpeas (cups)']));
      await _pumpPlanner(tester, repo, size: const Size(900, 1600));
      const milkGrocery = ValueKey('Plain yogurt (cups)');
      const preservedGrocery = ValueKey('Chickpeas (cups)');
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      expect(find.byKey(milkGrocery), findsOneWidget);
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();

      final replace = find.byKey(const ValueKey('replace-planned-recipe-0'));
      await tester.ensureVisible(replace);
      await tester.tap(replace);
      await tester.pumpAndSettle();
      expect(await repo.get(_weekKey), original.encode());
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await repo.get(_weekKey), original.encode());
      expect(repo.attemptedMutations, 0);

      await tester.tap(replace);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('confirm-planned-recipe-replacement')),
      );
      await tester.pumpAndSettle();

      final stored = WeeklyMealPlan.decode((await repo.get(_weekKey))!);
      expect(stored.createdAt, original.createdAt);
      expect(stored.meals.first.day, 0);
      expect(stored.meals.first.recipeId, isNot('yogurt_oats'));
      expect(stored.meals.last.recipeId, 'chickpea_bowl');
      final details = await _release.reopen(stored, dietary);
      final replacement = details[stored.meals.first.recipeId]!;
      expect(replacement.summary.mealTypes, contains('breakfast'));
      expect(replacement.dietaryEvidence.allows(dietary), isTrue);
      expect(replacement.dietaryEvidence.allergens, isNot(contains('milk')));
      final rows = releasedGroceries(stored, 2, details, 'en');
      expect(rows, isNotEmpty);

      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      expect(find.byKey(milkGrocery), findsNothing);
      expect(
        tester.widget<CheckboxListTile>(find.byKey(preservedGrocery)).value,
        isTrue,
      );
      expect(find.byKey(ValueKey(rows.first.key)), findsOneWidget);
      expect(repo.attemptedMutations, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved planner names and slots follow all locales without rewriting the week',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'bean_wrap');
      final original = await repo.get(_weekKey);
      final recipe = recipeById('bean_wrap')!;
      for (final tag in ['en', ...BilLocalePolicy.productionTags, 'en']) {
        await _pumpPlanner(
          tester,
          repo,
          locale: BilLocalePolicy.localeFromTag(tag),
        );
        final title = PlannerRecipeDisplay.title(recipe, tag);
        final tile = find.widgetWithText(ListTile, title);
        final weekScroll = find.descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(tile, 160, scrollable: weekScroll);
        expect(tile, findsOneWidget, reason: '$tag saved weekly title');
        final subtitle = tester.widget<ListTile>(tile).subtitle! as Text;
        expect(
          subtitle.data,
          contains(PlannerRecipeDisplay.slot('Lunch', tag)),
        );
        if (tag == 'ar') {
          expect(title, 'لفافة بالفاصولياء والسلطة');
          expect(find.text('Bean and salad wrap'), findsNothing);
          await tester.tap(tile);
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byKey(const Key('meal-planner-recipe-pinned-header')),
              matching: find.text(title),
            ),
            findsOneWidget,
          );
          Navigator.of(tester.element(find.byType(BottomSheet))).pop();
          await tester.pumpAndSettle();
        }
        expect(await repo.get(_weekKey), original);
        expect(repo.attemptedMutations, 0);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'a stalled read expires without accepting its late result or changing the saved week',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      await _seed(repo, 'lentil_soup');
      final original = await repo.get(_weekKey);
      final held = Completer<void>();
      repo.readGate = held;
      addTearDown(() async {
        if (!held.isCompleted) held.complete();
        await _dispose(tester, db);
      });
      await _pumpPlanner(tester, repo, settle: false);
      expect(find.byType(BilFeatureWelcomeStatus), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
      await tester.pump();
      expect(find.text('Retry'), findsOneWidget);
      expect(bilWaitingIndicators(), findsNothing);
      final generate = find.byKey(const Key('generate-weekly-meal-plan'));
      expect(tester.widget<FilledButton>(generate).onPressed, isNull);
      expect(repo.attemptedMutations, 0);
      expect(await PreferencesRepository(db).get(_weekKey), original);
      held.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Retry'),
        findsOneWidget,
        reason: 'A late expired read cannot silently clear the error.',
      );
      repo.readGate = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Red lentil soup'), findsOneWidget);
      expect(tester.widget<FilledButton>(generate).onPressed, isNotNull);
      expect(repo.attemptedMutations, 0);
      expect(await repo.get(_weekKey), original);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'offline saved week cannot be overwritten until successful retry',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      final original = await repo.get(_weekKey);
      repo.offline = true;
      await _pumpPlanner(tester, repo);
      final generate = find.byKey(const Key('generate-weekly-meal-plan'));
      expect(tester.widget<FilledButton>(generate).onPressed, isNull);
      expect(repo.attemptedMutations, 0);
      expect(await PreferencesRepository(db).get(_weekKey), original);

      repo.offline = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(generate).onPressed, isNotNull);
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(repo.attemptedMutations, 1);
      expect(await repo.get(_weekKey), isNotNull);
    },
  );

  testWidgets(
    'corrupt final grocery key never partially installs stored plan',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await repo.set(_checksKey, '{broken');
      await _pumpPlanner(tester, repo);
      expect(find.text('Red lentil soup'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('generate-weekly-meal-plan')),
            )
            .onPressed,
        isNull,
      );
      expect(await repo.get(_weekKey), _plan('lentil_soup').encode());

      await repo.set(_checksKey, '[]');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Red lentil soup'), findsOneWidget);
    },
  );

  testWidgets(
    'missing saved recipe remains visible safely in Week and Meal prep',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'deleted_recipe');
      final original = await repo.get(_weekKey);
      await _pumpPlanner(tester, repo);
      expect(find.textContaining('no longer available'), findsOneWidget);
      await tester.ensureVisible(find.text('Meal prep'));
      await tester.tap(find.text('Meal prep'));
      await tester.pumpAndSettle();
      expect(find.textContaining('no longer available'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await repo.get(_weekKey), original);
      expect(repo.attemptedMutations, 0);
    },
  );

  testWidgets(
    'failed generation keeps previous durable week and explicit retry',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      final original = await repo.get(_weekKey);
      repo.rejectMutation = true;
      await _pumpPlanner(tester, repo);
      await tester.tap(find.byKey(const Key('generate-weekly-meal-plan')));
      await tester.pumpAndSettle();
      expect(await repo.get(_weekKey), original);
      expect(find.textContaining('could not be saved'), findsOneWidget);
      repo.rejectMutation = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repo.attemptedMutations, 2);
    },
  );

  testWidgets(
    'rapid grocery taps serialize writes and never save stale checklist',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await _pumpPlanner(tester, repo);
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final carrot = find.widgetWithText(CheckboxListTile, 'Carrot');
      final onion = find.widgetWithText(CheckboxListTile, 'Onion');
      repo.writeGate = Completer<void>();
      await tester.tap(carrot);
      await tester.pump();
      expect(repo.attemptedMutations, 1);
      expect(tester.widget<CheckboxListTile>(onion).onChanged, isNull);
      await tester.tap(onion, warnIfMissed: false);
      await tester.pump();
      expect(repo.attemptedMutations, 1);
      repo.writeGate!.complete();
      await tester.pumpAndSettle();
      final persisted = (jsonDecode((await repo.get(_checksKey))!) as List)
          .cast<String>();
      expect(persisted, ['Carrot']);
      expect(repo.attemptedMutations, 1);
    },
  );

  testWidgets(
    'share stays disabled for pending writes and stale grocery snapshots',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await _pumpPlanner(tester, repo);
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final share = find.byKey(const Key('share-meal-plan-grocery-list'));
      expect(tester.widget<OutlinedButton>(share).onPressed, isNotNull);

      repo.writeGate = Completer<void>();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Carrot'));
      await tester.pump();
      expect(tester.widget<OutlinedButton>(share).onPressed, isNull);
      repo.writeGate!.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(share).onPressed, isNotNull);

      // Another session changes the checklist after the visible snapshot.
      // The next check is rejected; the stale list must not be exportable.
      await repo.set(_checksKey, '["Onion"]');
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Onion'));
      await tester.pumpAndSettle();
      expect(repo.attemptedMutations, 2);
      expect(tester.widget<OutlinedButton>(share).onPressed, isNull);
      expect(await repo.get(_checksKey), '["Onion"]');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(share).onPressed, isNotNull);
      final onionTile = find.widgetWithText(CheckboxListTile, 'Onion');
      expect(tester.widget<CheckboxListTile>(onionTile).value, isTrue);
    },
  );

  testWidgets(
    'confirmed stock, use and undo persist separately from the saved week',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      final generated = await _release.generate(
        const MealPlanPreferences(),
        const DietaryPreferences(),
        previousIds: const {},
      );
      final planned = generated.plan.meals.first;
      final week = WeeklyMealPlan(
        createdAt: generated.plan.createdAt,
        meals: [planned],
      );
      await repo.set(_weekKey, week.encode());
      final item = releasedGroceries(
        week,
        const MealPlanPreferences().servings,
        generated.details,
        'en',
      ).reduce((a, b) => a.amount >= b.amount ? a : b);
      expect(item.amount, greaterThan(1));
      const amount = Key('home-inventory-amount');
      const save = Key('save-home-inventory');
      final leftovers = find.byKey(ValueKey('edit-leftovers-${planned.day}'));
      final stock = find.byKey(ValueKey('edit-stock-${item.key}'));

      await _pumpPlanner(tester, repo, size: const Size(750, 1280));
      await tester.ensureVisible(leftovers);
      await tester.tap(leftovers);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(amount), '2.5');
      await tester.tap(find.byKey(save));
      await tester.pumpAndSettle();
      expect(find.text('Leftovers · 2.5 Servings'), findsOneWidget);

      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        stock,
        300,
        maxScrolls: 12,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(stock);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(amount), '1');
      await tester.tap(find.byKey(save));
      await tester.pumpAndSettle();
      final grocery = find.byKey(ValueKey(item.key));
      final subtitle =
          tester.widget<CheckboxListTile>(grocery).subtitle as Text;
      expect(subtitle.data, contains('To buy'));
      expect(subtitle.data, contains('At home'));
      expect(await db.select(db.mealItems).get(), isEmpty);

      final raw = (await repo.get(PlannerHomeInventory.storageKey))!;
      final inventory = PlannerHomeInventory.decode(
        raw,
        expectedOwnerKey: LocalDatabaseScope.keyForOwner(repo.localOwnerId),
      );
      expect(inventory.stockByKey[item.key]?.amount, 1);
      expect(inventory.leftoversByRecipe.values.single.servings, 2.5);
      expect(await repo.get(_weekKey), week.encode());

      final startUse = find.byKey(const Key('start-stock-use'));
      final confirmUse = find.byKey(const Key('confirm-stock-use'));
      final useAmount = find.byKey(const Key('stock-use-amount'));
      final undoUse = find.byKey(const Key('undo-stock-use'));
      await tester.tap(stock);
      await tester.pumpAndSettle();
      await tester.ensureVisible(startUse);
      await tester.tap(startUse);
      await tester.pumpAndSettle();
      await tester.enterText(useAmount, '2');
      await tester.tap(confirmUse);
      await tester.pumpAndSettle();
      expect(useAmount, findsOneWidget);
      expect(await repo.get(PlannerHomeInventory.storageKey), raw);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await repo.get(PlannerHomeInventory.storageKey), raw);

      await tester.tap(stock);
      await tester.pumpAndSettle();
      await tester.ensureVisible(startUse);
      await tester.tap(startUse);
      await tester.pumpAndSettle();
      await tester.enterText(useAmount, '1');
      final beforeUse = repo.attemptedMutations;
      await tester.tap(confirmUse);
      await tester.pumpAndSettle();
      expect(repo.attemptedMutations, beforeUse + 1);
      final usedRaw = (await repo.get(PlannerHomeInventory.storageKey))!;
      final used = PlannerHomeInventory.decode(
        usedRaw,
        expectedOwnerKey: inventory.ownerKey,
      );
      expect(used.stockByKey[item.key], isNull);
      expect(used.lastStockUseByKey[item.key]!.amount, 1);
      expect(used.leftoversByRecipe.values.single.servings, 2.5);
      expect(await repo.get(_weekKey), week.encode());
      expect(await repo.get(_checksKey), isNull);
      expect(await db.select(db.mealItems).get(), isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await repo.remove(_weekKey);
      await _pumpPlanner(tester, repo, size: const Size(750, 1280));
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final offPlanItem = tester.widget<ListTile>(stock);
      expect((offPlanItem.title as Text).data, item.title);
      expect((offPlanItem.subtitle as Text).data, contains('Undo stock use'));
      await tester.scrollUntilVisible(
        stock,
        300,
        maxScrolls: 12,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(stock);
      await tester.pumpAndSettle();
      await tester.ensureVisible(undoUse);
      await tester.tap(undoUse);
      await tester.pumpAndSettle();
      final restoredRaw = (await repo.get(PlannerHomeInventory.storageKey))!;
      final restored = PlannerHomeInventory.decode(
        restoredRaw,
        expectedOwnerKey: inventory.ownerKey,
      );
      expect(restored.stockByKey[item.key]!.amount, 1);
      expect(restored.lastStockUseByKey, isEmpty);
      expect(await repo.get(_weekKey), isNull);
      expect(await db.select(db.mealItems).get(), isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await _seed(repo, 'lentil_soup');
      await _pumpPlanner(tester, repo);
      expect(await repo.get(PlannerHomeInventory.storageKey), restoredRaw);
      expect(await db.select(db.mealItems).get(), isEmpty);
    },
  );

  testWidgets(
    'reviewed copy and native share preserve the same grocery list and status',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await repo.set(_checksKey, '["Carrot"]');
      const pantryKey = 'mealPlanner.pantry.v1';
      const channel = MethodChannel('dev.fluttercommunity.plus/share');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final shares = <Map>[];
      final copies = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'share');
        shares.add(call.arguments as Map);
        return '';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copies.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      Future<void> groceries() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpPlanner(tester, repo, size: const Size(700, 1000));
        await tester.tap(find.text('Grocery list'));
        await tester.pumpAndSettle();
      }

      await groceries();
      expect(find.text('Fruit and vegetables'), findsOneWidget);
      expect(find.text('Legumes and nuts'), findsOneWidget);
      expect(
        tester
            .widget<CheckboxListTile>(find.byKey(const ValueKey('Carrot')))
            .value,
        isTrue,
      );
      final home = find.byKey(const ValueKey('pantry-Onion'));
      await tester.tap(home);
      await tester.pumpAndSettle();
      expect((jsonDecode((await repo.get(pantryKey))!) as Map)['items'], [
        'Onion',
      ]);
      expect(await repo.get(_checksKey), '["Carrot"]');
      await groceries();
      expect(tester.widget<IconButton>(home).isSelected, isTrue);
      expect(find.text('1 · At home'), findsOneWidget);
      expect(shares, isEmpty);
      await tester.tap(find.byKey(const Key('share-meal-plan-grocery-list')));
      await tester.pumpAndSettle();
      final payload = shares.single['text'] as String;
      expect(payload, contains('Carrot · 1 · Purchased'));
      expect(payload, contains('Onion · 1 · At home'));
      expect(payload, contains('Red lentils (cups) · 1 · To buy'));
      expect(payload, contains('Fruit and vegetables'));
      expect(payload, contains('Legumes and nuts'));
      expect(shares.single['originWidth'], greaterThan(0));
      expect(find.text('Shop on Instacart'), findsNothing);
      final copy = find.byKey(const Key('copy-meal-plan-grocery-list'));
      final confirmCopy = find.byKey(
        const Key('confirm-copy-meal-plan-grocery-list'),
      );
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(copies, isEmpty);
      final review = tester.widget<Text>(
        find.byKey(const Key('grocery-copy-review-text')),
      );
      expect(review.data, payload);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(copies, isEmpty);
      final writesBeforeCopy = repo.attemptedMutations;
      await tester.tap(copy);
      await tester.pumpAndSettle();
      await tester.tap(confirmCopy);
      await tester.pumpAndSettle();
      expect(copies, [payload]);
      expect(repo.attemptedMutations, writesBeforeCopy);
      expect(await repo.get(_checksKey), '["Carrot"]');
      expect(await db.select(db.mealItems).get(), isEmpty);
      await tester.tap(find.byKey(const ValueKey('Onion')));
      await tester.pumpAndSettle();
      expect(await repo.get(pantryKey), isNull);
      expect(await repo.get(_checksKey), '["Carrot","Onion"]');
      await tester.tap(home);
      await tester.pumpAndSettle();
      expect(await repo.get(_checksKey), '["Carrot"]');
      // Simulate an older app regenerating the week without the pantry key.
      final old = _plan('lentil_soup');
      await repo.set(
        _weekKey,
        WeeklyMealPlan(
          createdAt: old.createdAt.add(const Duration(days: 7)),
          meals: old.meals,
        ).encode(),
      );
      await groceries();
      expect(tester.widget<IconButton>(home).isSelected, isFalse);
      expect(shares, hasLength(1));
      expect(await db.select(db.mealItems).get(), isEmpty);
    },
  );

  testWidgets(
    'stale pantry change rolls back and prevents sharing until readback',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await _pumpPlanner(tester, repo, size: const Size(700, 1000));
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final share = find.byKey(const Key('share-meal-plan-grocery-list'));
      final copy = find.byKey(const Key('copy-meal-plan-grocery-list'));
      final remote = jsonEncode({
        'week': await repo.get(_weekKey),
        'items': ['Carrot'],
      });
      await repo.set('mealPlanner.pantry.v1', remote);
      await tester.tap(find.byKey(const ValueKey('pantry-Onion')));
      await tester.pumpAndSettle();
      expect(await repo.get('mealPlanner.pantry.v1'), remote);
      expect(await repo.get(_checksKey), isNull);
      expect(tester.widget<OutlinedButton>(share).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(copy).onPressed, isNull);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.byKey(const ValueKey('pantry-Carrot')))
            .isSelected,
        isTrue,
      );
      expect(tester.widget<OutlinedButton>(share).onPressed, isNotNull);
    },
  );

  testWidgets(
    '320px Arabic RTL tabs scroll and long recipe sheet avoids overflow',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await _pumpPlanner(
        tester,
        repo,
        size: const Size(320, 540),
        locale: const Locale('ar'),
      );
      final bar = tester.widget<TabBar>(find.byType(TabBar));
      expect(bar.isScrollable, isTrue);
      expect(
        Directionality.of(tester.element(find.byType(TabBar))),
        TextDirection.rtl,
      );
      // The Week list may build a cached recipe before its title is tappable.
      final recipe = find.text('شوربة العدس الأحمر').hitTestable();
      final weekScroll = find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(recipe, 160, scrollable: weekScroll);
      await tester.pumpAndSettle();
      expect(recipe, findsOneWidget);
      await tester.tap(recipe);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final sheetHeader = find.byKey(
        const Key('meal-planner-recipe-pinned-header'),
      );
      expect(sheetHeader.hitTestable(), findsOneWidget);
      final headerPosition = tester.getTopLeft(sheetHeader);
      final reviewAndLog = find.text('راجع وسجّل');
      final sheetScroll = find.ancestor(
        of: reviewAndLog,
        matching: find.byType(Scrollable),
      );
      expect(sheetScroll, findsOneWidget);
      await tester.scrollUntilVisible(
        reviewAndLog.hitTestable(),
        120,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();
      expect(reviewAndLog.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(sheetHeader), headerPosition);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Review and log only navigates with hints, without writing a diary meal',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      final router = GoRouter(
        initialLocation: '/meal-planner',
        routes: [
          GoRoute(
            path: '/meal-planner',
            builder: (_, _) => const MealPlannerPage(),
          ),
          GoRoute(
            path: '/daily-log',
            builder: (_, state) => Scaffold(
              body: Text(
                'REVIEW_ONLY:${state.uri.queryParameters['action']}:'
                '${state.uri.queryParameters['query']}',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _pumpPlanner(tester, repo, router: router);
      await tester.tap(find.text('Red lentil soup'));
      await tester.pumpAndSettle();
      // Recipe details are intentionally scrollable; the consent button
      // sits below the fold and must be brought on-screen for a real tap.
      await tester.ensureVisible(find.text('Review and log'));
      await tester.pumpAndSettle();
      expect(find.text('Review and log').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Review and log'));
      await tester.pumpAndSettle();
      expect(find.text('REVIEW_ONLY:food:Red lentil soup'), findsOneWidget);
      expect(repo.attemptedMutations, 0);
      expect(await db.select(db.meals).get(), isEmpty);
      expect(await db.select(db.mealItems).get(), isEmpty);
    },
  );

  testWidgets(
    'retry reload updates visible Preferences dropdowns without stale selections',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await _pumpPlanner(tester, repo);

      // Another session changes both planner preferences and grocery checks.
      // The first grocery toggle must reject its stale snapshot, then retry
      // must update even dropdowns that were already mounted.
      await repo.set(
        'mealPlanner.preferences.v1',
        jsonEncode(
          const MealPlanPreferences(
            diet: MealPlanDiet.highProtein,
            budget: MealPlanBudget.value,
          ).toJson(),
        ),
      );
      await repo.set(_checksKey, '["Carrot"]');

      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Carrot'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not load'), findsOneWidget);

      await tester.ensureVisible(find.text('Preferences'));
      await tester.tap(find.text('Preferences'));
      await tester.pumpAndSettle();
      final dietField = find.byType(DropdownButtonFormField<MealPlanDiet>);
      final budgetField = find.byType(DropdownButtonFormField<MealPlanBudget>);
      expect(
        tester.state<FormFieldState<MealPlanDiet>>(dietField).value,
        MealPlanDiet.balanced,
      );
      expect(
        tester.state<FormFieldState<MealPlanBudget>>(budgetField).value,
        MealPlanBudget.standard,
      );

      // No spinner/remount of TabBarView when the existing week is present:
      // stale FormFieldState.value would remain visible without ValueKey.
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(
        tester.state<FormFieldState<MealPlanDiet>>(dietField).value,
        MealPlanDiet.highProtein,
      );
      expect(
        tester.state<FormFieldState<MealPlanBudget>>(budgetField).value,
        MealPlanBudget.value,
      );
      expect(repo.attemptedMutations, 1);
      expect(await repo.get(_checksKey), '["Carrot"]');
      expect(await db.select(db.meals).get(), isEmpty);
    },
  );

  testWidgets(
    'draft servings do not change saved grocery quantities before commit',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = _ControlledRepository(db);
      addTearDown(() => _dispose(tester, db));
      await _seed(repo, 'lentil_soup');
      await _pumpPlanner(tester, repo);

      String displayedAmount(String ingredient) {
        final tile = tester.widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, ingredient),
        );
        return (tile.subtitle! as Text).data!;
      }

      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final originalCarrotAmount = displayedAmount('Carrot');

      await tester.ensureVisible(find.text('Preferences'));
      await tester.tap(find.text('Preferences'));
      await tester.pumpAndSettle();
      tester.widget<Slider>(find.byType(Slider).last).onChanged!(6);
      await tester.pumpAndSettle();

      // A draft change must not silently change shopping quantities for
      // the persisted week, or write altered preferences before Generate.
      await tester.ensureVisible(find.text('Grocery list'));
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      expect(displayedAmount('Carrot'), originalCarrotAmount);
      expect(await repo.get('mealPlanner.preferences.v1'), isNull);
      expect(await repo.get(_weekKey), _plan('lentil_soup').encode());
      expect(repo.attemptedMutations, 0);

      // Explicit generation atomically establishes the new plan snapshot.
      await tester.ensureVisible(find.text('Week'));
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      final generate = find.byKey(const Key('generate-weekly-meal-plan'));
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pumpAndSettle();
      final encodedPreferences = await repo.get('mealPlanner.preferences.v1');
      expect(encodedPreferences, isNotNull);
      final committedPreferences = MealPlanPreferences.fromJson(
        jsonDecode(encodedPreferences!) as Map<String, dynamic>,
      );
      expect(committedPreferences.servings, 6);
      final committedPlan = WeeklyMealPlan.decode((await repo.get(_weekKey))!);
      final details = await _release.reopen(
        committedPlan,
        const DietaryPreferences(),
      );
      final grocery = releasedGroceries(
        committedPlan,
        committedPreferences.servings,
        details,
        'en',
      );
      expect(grocery, isNotEmpty);
      await tester.ensureVisible(find.text('Grocery list'));
      await tester.tap(find.text('Grocery list'));
      await tester.pumpAndSettle();
      final tile = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile).first,
      );
      final visibleKey = (tile.key! as ValueKey<String>).value;
      final amount = grocery.singleWhere((row) => row.key == visibleKey).amount;
      final expectedText = amount == amount.roundToDouble()
          ? '${amount.toInt()}'
          : amount.toStringAsFixed(1);
      expect((tile.subtitle as Text).data, '$expectedText g');
      expect(repo.attemptedMutations, 1);
    },
  );

  testWidgets('A to B to A delayed reads never render the other account plan', (
    tester,
  ) async {
    final dbA = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'owner-A',
    );
    final dbB = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'owner-B',
    );
    final a = _ControlledRepository(dbA);
    final b = _ControlledRepository(dbB);
    await _seed(a, 'lentil_soup');
    await _seed(b, 'yogurt_oats');
    a.readGate = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        _ownerRepositoryProvider.overrideWith((ref) => a),
        preferencesRepositoryProvider.overrideWith(
          (ref) => ref.watch(_ownerRepositoryProvider)!,
        ),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      await dbA.close();
      await dbB.close();
      await tester.binding.setSurfaceSize(null);
    });
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: MealPlannerPage()),
      ),
    );
    await tester.pump();
    container.read(_ownerRepositoryProvider.notifier).state = b;
    await tester.pumpAndSettle();
    expect(find.text('Yogurt oat bowl'), findsOneWidget);
    container.read(_ownerRepositoryProvider.notifier).state = a;
    await tester.pump();
    expect(find.text('Yogurt oat bowl'), findsNothing);
    a.readGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Red lentil soup'), findsOneWidget);
    expect(find.text('Yogurt oat bowl'), findsNothing);
    expect(a.attemptedMutations, 0);
    expect(b.attemptedMutations, 0);
  });
}
