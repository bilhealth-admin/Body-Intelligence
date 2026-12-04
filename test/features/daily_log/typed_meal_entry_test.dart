import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_food_picker.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/food_translation_attribution.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _dateKey = '2026-08-24';
const _typeFoodLog = Key('food-log-type-meal');
const _typeToday = Key('daily-meal-type-phrase');
const _typedText = Key('typed-meal-phrase');
const _reviewMeal = Key('typed-meal-review');
const _original = Key('voice-meal-original-transcript');
const _save = Key('voice-meal-save');
const _closeReview = Key('voice-meal-cancel');

class _FixtureSearch extends FoodRuntimeSearchAuthority {
  _FixtureSearch(super.repository, this.foods)
    : super(catalogResolver: () async => null);

  final List<Food> foods;
  final queries = <String>[];

  @override
  Stream<FoodRuntimeSearchResult> searchResultsProgressively(
    String query, {
    int limit = 50,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) async* {
    queries.add(query);
    yield FoodRuntimeSearchResult(
      foods: foods
          .where(
            (food) =>
                food.name.toLowerCase().contains(query.toLowerCase()) ||
                (food.arabicName?.contains(query) ?? false),
          )
          .take(limit)
          .toList(),
      source: FoodRuntimeSearchSource.localOnly,
    );
  }
}

Future<({AppDatabase database, int beet, int oats, List<String> queries})>
_pump(
  WidgetTester tester, {
  required Widget page,
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final database = AppDatabase.forTesting(NativeDatabase.memory());
  final repository = FoodRepository(database);
  final beet = await repository.addFood(
    name: 'Beetroot',
    arabicName: 'شمندر',
    category: 'vegetables',
    calories: 70,
    protein: 1,
    carbs: 12,
    fats: 0,
    servingSize: 100,
    servingUnit: 'g',
  );
  final oats = await repository.addFood(
    name: 'Oat porridge',
    arabicName: 'شوفان',
    category: 'grains',
    calories: 200,
    protein: 3,
    carbs: 39,
    fats: 3,
    servingSize: 1,
    servingUnit: 'cup',
  );
  final foods = await repository.getFoods();
  final authority = _FixtureSearch(repository, foods);
  addTearDown(() async {
    await _unmount(tester);
    await tester.runAsync(database.close);
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        seedCatalogProvider.overrideWith((ref) async {}),
        foodsProvider.overrideWithValue(AsyncData(foods)),
        foodLogPopularFoodsProvider.overrideWithValue(AsyncData(foods)),
        foodRepositoryProvider.overrideWithValue(repository),
        foodRuntimeSearchAuthorityProvider.overrideWithValue(authority),
        mealRepositoryProvider.overrideWithValue(MealRepository(database)),
        dailyWaterProvider.overrideWithValue(const AsyncData(<WaterEntry>[])),
        selectedLogDateProvider.overrideWith((ref) => DateTime(2026, 8, 24)),
        selectedDailyLogProvider.overrideWithValue(const AsyncData(null)),
        diaryMealNamesProvider.overrideWithValue(
          const AsyncData(<String?>[null, null, null, null]),
        ),
        dailyLogPreferenceProvider(
          'diary.showAllMeals',
        ).overrideWithValue(const AsyncData(true)),
        nutritionGoalScheduleProvider.overrideWithValue(
          const AsyncData(NutritionGoalSchedule()),
        ),
        userProfileProvider.overrideWithValue(const AsyncData(null)),
      ],
      child: MaterialApp(
        locale: locale,
        theme: ThemeData(splashFactory: InkRipple.splashFactory),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    database: database,
    beet: beet,
    oats: oats,
    queries: authority.queries,
  );
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
  await tester.idle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.pump();
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, int index, String name) async {
  await _tap(tester, find.byKey(ValueKey('voice-meal-pick-$index')));
  final chosen = find.descendant(
    of: find.byType(NutritionFoodPicker),
    matching: find.byWidgetPredicate(
      (widget) => widget is GoogleFoodNameText && widget.name == name,
    ),
  );
  expect(chosen, findsOneWidget);
  await _tap(tester, chosen);
}

void main() {
  testWidgets(
    'Food Log keeps a bare amount out of search and saves grams explicitly',
    (tester) async {
      final fixture = await _pump(
        tester,
        page: const FoodLogPage(initialMealType: 'lunch'),
      );
      final database = fixture.database;
      final ordinary = find.byKey(const Key('food-log-search'));
      await tester.enterText(ordinary, '0.5 kg');
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pumpAndSettle();
      expect(fixture.queries, isNot(contains('0.5 kg')));
      expect(find.text('Review amount'), findsOneWidget);

      await _tap(tester, find.byKey(_typeFoodLog));
      expect(
        tester.widget<TextField>(find.byKey(_typedText)).controller!.text,
        '0.5 kg',
      );
      await _tap(tester, find.byKey(_reviewMeal));
      expect(tester.widget<Text>(find.byKey(_original)).data, '0.5 kg');
      final amount = find.byKey(const Key('voice-meal-quantity-0'));
      expect(tester.widget<TextField>(amount).controller!.text, '0.5');
      await _tap(tester, find.byKey(const Key('voice-meal-pick-0')));
      final picker = find.byType(NutritionFoodPicker);
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)),
        'Beetroot',
      );
      await tester.pumpAndSettle();
      final choice = find.descendant(
        of: picker,
        matching: find.byWidgetPredicate(
          (widget) => widget is GoogleFoodNameText && widget.name == 'Beetroot',
        ),
      );
      await _tap(tester, choice);

      expect(fixture.queries, contains('Beetroot'));
      expect(fixture.queries, isNot(contains('0.5 kg')));
      expect(await database.select(database.mealItems).get(), isEmpty);
      await _tap(tester, find.byKey(_save));
      final meal = (await database.select(database.meals).get()).single;
      final item = (await database.select(database.mealItems).get()).single;
      expect(meal.dayKey, _dateKey);
      expect(meal.type, 'lunch');
      expect(item.foodId, fixture.beet);
      expect(item.quantity, 500);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets('Food Log keeps catalog search and shares editable meal review', (
    tester,
  ) async {
    final fixture = await _pump(
      tester,
      page: const FoodLogPage(initialMealType: 'lunch'),
      locale: const Locale('ar'),
    );
    final database = fixture.database;
    final ordinary = find.byKey(const Key('food-log-search'));
    await tester.enterText(ordinary, 'شمندر');
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expect(find.text('شمندر'), findsWidgets);
    expect(find.byKey(_typedText), findsNothing);
    expect(await database.select(database.mealItems).get(), isEmpty);

    await _tap(tester, find.byKey(_typeFoodLog));
    expect(
      tester.widget<TextField>(find.byKey(_typedText)).controller!.text,
      'شمندر',
    );
    const raw = '٧٥٫٥ غرام شمندر و1/4 كوب شوفان';
    await tester.enterText(find.byKey(_typedText), raw);
    await _tap(tester, find.byKey(_reviewMeal));
    expect(tester.widget<Text>(find.byKey(_original)).data, raw);
    await _tap(tester, find.byKey(_closeReview));
    expect(
      tester.widget<TextField>(find.byKey(_typedText)).controller!.text,
      raw,
    );
    expect(await database.select(database.mealItems).get(), isEmpty);

    await _tap(tester, find.byKey(_reviewMeal));
    await _pick(tester, 0, 'Beetroot');
    await _pick(tester, 1, 'Oat porridge');
    final amount = find.byKey(const Key('voice-meal-quantity-0'));
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '٦٠');
    expect(await database.select(database.mealItems).get(), isEmpty);
    await _tap(tester, find.byKey(_save));

    expect(find.byKey(_typedText), findsNothing);
    final meal = (await database.select(database.meals).get()).single;
    final items = await database.select(database.mealItems).get();
    expect(meal.dayKey, _dateKey);
    expect(meal.type, 'lunch');
    expect(items.length, 2);
    expect(
      items.singleWhere((item) => item.foodId == fixture.beet).quantity,
      60,
    );
    expect(
      items.singleWhere((item) => item.foodId == fixture.oats).quantity,
      .25,
    );
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('Today Add food exposes typed review for the selected meal', (
    tester,
  ) async {
    final fixture = await _pump(
      tester,
      page: const DailyLogPage(initialMealType: 'breakfast'),
    );
    await _tap(tester, find.byKey(const Key('daily-meal-log-breakfast')));
    await _tap(tester, find.byKey(const Key('daily-meal-empty-add-food')));
    await _tap(tester, find.byKey(_typeToday));
    await tester.enterText(find.byKey(_typedText), '80 g Beetroot');
    await _tap(tester, find.byKey(_reviewMeal));
    expect(tester.widget<Text>(find.byKey(_original)).data, '80 g Beetroot');
    await _pick(tester, 0, 'Beetroot');
    await _tap(tester, find.byKey(_save));
    expect(find.byKey(_typeToday), findsNothing);
    final meal =
        (await fixture.database.select(fixture.database.meals).get()).single;
    expect(meal.dayKey, _dateKey);
    expect(meal.type, 'breakfast');
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  for (final scenario in [
    (
      name: 'native unavailable shows Arabic message and route to typing',
      available: false,
      locales: <String>[],
      emitPartial: false,
      message: 'لا تتوفر خدمة تعرف صوتي على هذا الجهاز.',
    ),
    (
      name: 'authorized microphone with no on-device Arabic offers typing',
      available: true,
      locales: ['en-US'],
      emitPartial: false,
      message:
          'التعرّف على الكلام داخل الجهاز غير متاح لهذه اللغة. يمكنك كتابة الوجبة.',
    ),
    (
      name: 'failed native session transfers the partial editor into typing',
      available: true,
      locales: ['ar-JO'],
      emitPartial: true,
      message: 'توقف التعرف على الكلام بشكل غير متوقع.',
    ),
  ]) {
    testWidgets(scenario.name, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final messenger = tester.binding.defaultBinaryMessenger;
      var started = false;
      final handlers = <MethodChannel, Object? Function(MethodCall)>{
        const MethodChannel('bil/speech'): (call) {
          if (call.method == 'available') return scenario.available;
          if (call.method == 'locales') return scenario.locales;
          if (call.method == 'listen') started = true;
          return null;
        },
        const MethodChannel('bil/speech/events'): (_) => null,
        const MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        ): (call) =>
            call.method == 'checkPermissionStatus' ? 1 : null,
      };
      for (final entry in handlers.entries) {
        messenger.setMockMethodCallHandler(
          entry.key,
          (call) async => entry.value(call),
        );
        addTearDown(() => messenger.setMockMethodCallHandler(entry.key, null));
      }
      final fixture = await _pump(
        tester,
        page: const FoodLogPage(),
        locale: const Locale('ar'),
      );
      final open = find.byKey(const Key('food-log-action-Voice log'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      if (scenario.emitPartial) {
        for (var index = 0; index < 30 && !started; index++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(started, isTrue);
        for (final payload in [
          {'type': 'result', 'words': '٨٣ غرام شمندر', 'final': false},
          {'type': 'error', 'code': 'recognizer_error'},
        ]) {
          await messenger.handlePlatformMessage(
            'bil/speech/events',
            const StandardMethodCodec().encodeSuccessEnvelope(payload),
            (_) {},
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
      }
      await tester.pumpAndSettle();
      expect(started, scenario.emitPartial);
      expect(find.text(scenario.message), findsOneWidget);
      await _tap(tester, find.byKey(const Key('type-voice-food-candidate')));
      final phrase = find.byKey(_typedText);
      for (var index = 0; index < 40 && phrase.evaluate().isEmpty; index++) {
        // EventChannel disposal uses the platform message queue. Drain it
        // while the Flutter test's simulated frame clock is paused.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(phrase, findsOneWidget);
      expect(
        tester.widget<TextField>(phrase).controller!.text,
        scenario.emitPartial ? '٨٣ غرام شمندر' : '',
      );
      expect(
        await fixture.database.select(fixture.database.mealItems).get(),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
