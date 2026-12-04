import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/diary_meal_slot_copy.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/diary_meal_slots_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_meal_slot.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_meal_slots_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/settings/reference_preferences_pages.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

AppDatabase databaseFor(String id) => AppDatabase.forTesting(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
  localOwnerId: id,
);

Future<int> addFood(AppDatabase database) => FoodRepository(database).addFood(
  name: 'Training test rice',
  category: 'test',
  calories: 110,
  protein: 5,
  carbs: 20,
  fats: 1,
  servingSize: 100,
  servingUnit: 'g',
);

void main() {
  final day = DateTime(2026, 12, 3);

  test('meal-slot controls have labels for all app locales', () {
    final english = diaryMealSlotCopy(const Locale('en'));
    final arabic = diaryMealSlotCopy(const Locale('ar'));
    expect(arabic.title, 'خانات الوجبات');
    expect(arabic.archive, 'أرشفة');
    expect(arabic.archived, 'الوجبات المؤرشفة');
    for (final tag in BilLocalePolicy.productionTags) {
      final copy = diaryMealSlotCopy(BilLocalePolicy.localeFromTag(tag));
      expect(copy.title.trim(), isNotEmpty, reason: tag);
      expect(copy.archive.trim(), isNotEmpty, reason: tag);
      expect(copy.archived.trim(), isNotEmpty, reason: tag);
      if (tag != 'en') expect(copy, isNot(english), reason: tag);
    }
  });

  test(
    'slot identity survives rename, reorder, archive, and account switch',
    () async {
      final a = databaseFor('slot-owner-one');
      final b = databaseFor('slot-owner-two');
      addTearDown(a.close);
      addTearDown(b.close);
      final preferences = PreferencesRepository(a);
      await preferences.set('diary.mealName.2', 'Family dinner');
      final slots = DiaryMealSlotsRepository(preferences);
      expect(
        (await slots.get()).map((slot) => slot.id),
        legacyDiaryMealSlotIds,
      );
      expect((await slots.get())[2].displayName, 'Family dinner');
      expect(await slots.add('Training', isCurrent: () => true), isTrue);
      final id = (await slots.get()).last.id;
      expect(isCustomDiaryMealSlotId(id), isTrue);
      final food = await addFood(a);
      final repository = MealRepository(a);
      Future<ReviewedMealBatchReceipt> save(String operation) =>
          repository.checkoutReviewedMealBatch(
            operationId: operation,
            date: day,
            mealType: id,
            items: [
              (
                foodId: food,
                quantity: 125,
                quantityInGrams: true,
                documentedCount: null,
              ),
            ],
            isCurrent: () => true,
          );
      final saved = await save('custom-slot-first');
      expect((await a.select(a.meals).getSingle()).name, 'Training');
      expect(await slots.move(id, -1, isCurrent: () => true), isTrue);
      expect(
        await slots.rename(id, 'Late training', isCurrent: () => true),
        isTrue,
      );
      final reloaded = DiaryMealSlotsRepository(PreferencesRepository(a));
      expect((await reloaded.get()).map((slot) => slot.id), [
        'breakfast',
        'lunch',
        'dinner',
        id,
        'snack',
      ]);
      expect((await reloaded.get())[3].name, 'Late training');
      expect(
        await reloaded.setArchived(id, true, isCurrent: () => true),
        isTrue,
      );
      expect(await reloaded.findWritableSlot(id), isNull);
      await expectLater(save('custom-slot-archived'), throwsArgumentError);
      expect((await save('custom-slot-first')).itemIds, saved.itemIds);
      expect(
        (await repository.watchMealsForDate(day).first).single.meal.type,
        id,
      );
      expect((await a.select(a.mealItems).getSingle()).quantity, 125);

      final other = DiaryMealSlotsRepository(PreferencesRepository(b));
      expect(
        (await other.get()).map((slot) => slot.id),
        legacyDiaryMealSlotIds,
      );
      final otherFood = await addFood(b);
      await expectLater(
        MealRepository(b).addReviewedFoodAtomically(
          date: day,
          mealType: id,
          foodId: otherFood,
          quantity: 50,
          quantityInGrams: true,
        ),
        throwsArgumentError,
      );
      expect(await b.select(b.mealItems).get(), isEmpty);
      expect(
        await reloaded.setArchived(id, false, isCurrent: () => true),
        isTrue,
      );
      expect(
        await reloaded.rename(id, 'Stale name', isCurrent: () => false),
        isFalse,
      );
      expect((await reloaded.findWritableSlot(id))?.name, 'Late training');
    },
  );

  test(
    'copy and duplicate protect archived slots without changing the source',
    () async {
      final database = databaseFor('archived-slot-copy');
      addTearDown(database.close);
      final repository = MealRepository(database);
      final slots = DiaryMealSlotsRepository(PreferencesRepository(database));
      final foodId = await addFood(database);
      await slots.add('Training', isCurrent: () => true);
      final id = (await slots.get())
          .singleWhere((slot) => slot.name == 'Training')
          .id;
      await repository.addReviewedFoodAtomically(
        date: day,
        mealType: 'breakfast',
        foodId: foodId,
        quantity: 100,
        quantityInGrams: true,
      );
      final original = await repository.addReviewedFoodAtomically(
        date: day,
        mealType: id,
        foodId: foodId,
        quantity: 125,
        quantityInGrams: true,
      );
      final tomorrow = DateTime(2026, 12, 4);
      final following = DateTime(2026, 12, 5);
      await slots.setArchived(id, true, isCurrent: () => true);

      await expectLater(
        repository.duplicateMealItem(original.id),
        throwsA(isA<UnavailableDiaryMealSlot>()),
      );
      await expectLater(
        repository.copyDay(sourceDate: day, destinationDate: tomorrow),
        throwsA(isA<UnavailableDiaryMealSlot>()),
      );
      await expectLater(
        repository.copyDayToDates(
          sourceDate: day,
          destinationDates: [tomorrow, following],
        ),
        throwsA(isA<UnavailableDiaryMealSlot>()),
      );
      expect(await repository.watchMealsForDate(tomorrow).first, isEmpty);
      expect(await repository.watchMealsForDate(following).first, isEmpty);
      expect(await repository.getMealItem(original.id), original);
      expect(await database.select(database.mealItems).get(), hasLength(2));

      await slots.setArchived(id, false, isCurrent: () => true);
      final counts = await repository.copyDayToDates(
        sourceDate: day,
        destinationDates: [tomorrow, following],
      );
      expect(counts, {tomorrow: 2, following: 2});
      final copied = (await repository.watchMealsForDate(tomorrow).first)
          .singleWhere((bucket) => bucket.meal.type == id)
          .items
          .single;
      expect(copied.quantity, 125);
      expect(copied.foodEvidenceJson, original.foodEvidenceJson);
      final duplicate = await repository.getMealItem(
        await repository.duplicateMealItem(original.id),
      );
      expect(duplicate.quantity, original.quantity);
      expect(duplicate.foodEvidenceJson, original.foodEvidenceJson);
    },
  );

  testWidgets('meal settings adds an ordinary Food Log destination', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final database = databaseFor('slot-mounted-owner');
    final food = (await tester.runAsync(() async {
      final id = await addFood(database);
      return FoodRepository(database).findActiveFoodById(id);
    }))!;
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        selectedLogDateProvider.overrideWith((ref) => day),
        foodLogPopularFoodsProvider.overrideWithValue(AsyncData([food])),
      ],
    );
    Future<void> show(Widget home) => tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: home,
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    try {
      await show(const ReferenceMealNamesPage());
      await tester.pumpAndSettle();
      await tap(find.byKey(const Key('open-diary-meal-slots')));
      await tap(find.byKey(const Key('diary-meal-slots-add')));
      await tester.enterText(
        find.byKey(const Key('diary-meal-slot-name')),
        'After training',
      );
      await tester.pump();
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      await tap(save);
      final managedSlot = find.widgetWithText(ListTile, 'After training');
      for (
        var attempt = 0;
        attempt < 30 && managedSlot.evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 15));
      }
      expect(managedSlot, findsOneWidget);
      final slots = DiaryMealSlotsRepository(PreferencesRepository(database));
      final id = (await slots.get())
          .singleWhere((slot) => slot.name == 'After training')
          .id;
      expect(isCustomDiaryMealSlotId(id), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await show(const FoodLogPage(initialMealType: 'lunch'));
      await tester.pumpAndSettle();
      for (
        var attempt = 0;
        attempt < 30 && container.read(diaryMealSlotsProvider).isLoading;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 15));
      }
      expect(
        container.read(diaryMealSlotsProvider).asData?.value.last.id,
        id,
        reason:
            'The account slot stream should be ready before opening its menu.',
      );
      await tester.pumpAndSettle();
      final selector = find.byKey(const Key('food-log-select-meal'));
      final item = tester
          .widget<DropdownButton<String>>(selector)
          .items!
          .singleWhere((item) => item.value == id);
      expect((item.child as Text).data, 'After training');
      await tap(selector);
      final option = find
          .byKey(ValueKey('food-log-meal-option-$id'))
          .hitTestable();
      expect(option, findsOneWidget);
      await tap(option);
      final add = find.byKey(Key('food-log-add-${food.id}'));
      await tester.scrollUntilVisible(
        add,
        100,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('food-log-reference-page')),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              ),
            )
            .first,
      );
      await tap(add);
      final recorded = (await MealRepository(
        database,
      ).watchMealsForDate(day).first).single;
      expect(recorded.meal.type, id);
      expect(recorded.meal.name, 'After training');
      expect(recorded.items.single.quantity, 100);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
      await database.close();
    }
  });

  for (final language in ['en', 'ar']) {
    testWidgets(
      'inline diary protects the chosen slot and portion in $language',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final database = databaseFor('inline-slot-$language');
        final preferences = PreferencesRepository(database);
        final slotRepository = DiaryMealSlotsRepository(preferences);
        final (
          firstId,
          secondId,
          archivedId,
          foodId,
        ) = (await tester.runAsync(() async {
          await preferences.set('diary.mealName.2', 'Family dinner');
          await slotRepository.add('After training', isCurrent: () => true);
          await slotRepository.add('On the way', isCurrent: () => true);
          await slotRepository.add(
            'Archived destination',
            isCurrent: () => true,
          );
          final slots = await slotRepository.get();
          final first = slots.singleWhere(
            (slot) => slot.name == 'After training',
          );
          final second = slots.singleWhere((slot) => slot.name == 'On the way');
          final archived = slots.singleWhere(
            (slot) => slot.name == 'Archived destination',
          );
          await slotRepository.move(second.id, -1, isCurrent: () => true);
          await slotRepository.setArchived(
            archived.id,
            true,
            isCurrent: () => true,
          );
          return (first.id, second.id, archived.id, await addFood(database));
        }))!;
        final router = GoRouter(
          initialLocation: '/daily-log',
          routes: [
            GoRoute(
              path: '/daily-log',
              builder: (_, _) =>
                  DailyLogPage(initialMealType: firstId, initialAction: 'food'),
            ),
          ],
        );
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            seedCatalogProvider.overrideWith((_) async {}),
            selectedLogDateProvider.overrideWith((_) => day),
            foodRuntimeSearchAuthorityProvider.overrideWith(
              (ref) => FoodRuntimeSearchAuthority(
                ref.watch(foodRepositoryProvider),
                catalogResolver: () async => null,
              ),
            ),
          ],
        );
        Finder keyed(String key) => find.byKey(Key(key));
        final selector = keyed('daily-log-meal-type-field');
        final save = keyed('daily-log-save-meal-action');
        final amount = keyed('daily-log-serving-amount-field');
        Future<void> settle() => tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 8),
        );
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await settle();
          await tester.tap(finder);
          await settle();
        }

        try {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                routerConfig: router,
                locale: Locale(language),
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
          await settle();
          await tester.enterText(
            find.byType(SearchBar).last,
            'Training test rice',
          );
          await settle();
          final result = find.descendant(
            of: keyed('daily-meal-search-results'),
            matching: keyed('daily-search-add-food-action'),
          );
          expect(result, findsOneWidget);
          await tap(result);
          DropdownButtonFormField<String> field() => tester.widget(selector);
          List<String?> options() => tester
              .widget<DropdownButton<String>>(
                find.descendant(
                  of: selector,
                  matching: find.byType(DropdownButton<String>),
                ),
              )
              .items!
              .map((item) => item.value)
              .toList();
          expect(tester.takeException(), isNull);
          expect(field().initialValue, firstId);
          expect(options(), [...legacyDiaryMealSlotIds, secondId, firstId]);
          expect(options(), isNot(contains(archivedId)));
          expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
          await tester.ensureVisible(amount);
          await tester.enterText(amount, '125');
          await settle();
          await tap(selector);
          expect(find.text('Family dinner').hitTestable(), findsOneWidget);

          expect(
            await slotRepository.setArchived(
              firstId,
              true,
              isCurrent: () => true,
            ),
            isTrue,
          );
          expect(
            await slotRepository.rename(
              secondId,
              'Trip meal',
              isCurrent: () => true,
            ),
            isTrue,
          );
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.pump(const Duration(milliseconds: 25));
            final slots = container.read(diaryMealSlotsProvider).asData?.value;
            if (slots?.any((slot) => slot.id == firstId && slot.archived) ==
                    true &&
                slots?.any(
                      (slot) => slot.id == secondId && slot.name == 'Trip meal',
                    ) ==
                    true) {
              break;
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 3)),
            );
          }
          // Dismiss an old popup if it is still animating after its field changed.
          await settle();
          expect(field().initialValue, isNull);
          expect(options(), [...legacyDiaryMealSlotIds, secondId]);
          expect(tester.widget<FilledButton>(save).onPressed, isNull);
          expect(
            find.descendant(
              of: selector,
              matching: find.text(
                language == 'ar' ? 'غير متاح' : 'Unavailable',
              ),
            ),
            findsOneWidget,
          );
          expect(tester.widget<TextFormField>(amount).controller?.text, '125');
          expect(await database.select(database.mealItems).get(), isEmpty);

          await tap(selector);
          await tap(find.text('Trip meal').hitTestable().last);
          expect(field().initialValue, secondId);
          expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
          await tap(save);
          final recorded = (await MealRepository(
            database,
          ).watchMealsForDate(day).first).single;
          expect(recorded.meal.type, secondId);
          expect(recorded.meal.name, 'Trip meal');
          expect(recorded.meal.dayKey, '2026-12-03');
          expect(recorded.items.single.foodId, foodId);
          expect(recorded.items.single.quantity, 125);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          container.dispose();
          router.dispose();
          await tester.pump();
          await database.close();
        }
      },
    );
  }
}
