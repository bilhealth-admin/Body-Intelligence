import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/meal_planner/domain/planner_recipe_display.dart';
import '../../support/bil_waiting_indicators.dart';
import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/meal_planner/domain/meal_plan.dart';
import 'package:body_intelligence_log/features/meal_planner/services/meal_plan_engine.dart';
import 'package:body_intelligence_log/features/meal_planner/services/released_meal_plan.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/meal_planner/presentation/meal_planner_page.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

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
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesRepositoryProvider.overrideWithValue(repository),
        releasedMealPlanCatalogProvider.overrideWithValue(_release),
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
    'old purchased items, pantry and quantities survive reopening; native share gets labelled sections only on request',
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
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'share');
        shares.add(call.arguments as Map);
        return '';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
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
