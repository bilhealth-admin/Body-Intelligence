import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Food basket repairs a damaged row after reopening and preserves Undo',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'bil-food-basket-reopen-',
      );
      final file = File(
        '${directory.path}${Platform.pathSeparator}diary.sqlite',
      );
      addTearDown(() {
        for (final suffix in ['', '-journal', '-wal', '-shm']) {
          final ownedFile = File(file.path + suffix);
          if (ownedFile.existsSync()) ownedFile.deleteSync();
        }
        directory.deleteSync();
      });
      AppDatabase openA() => AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: 'basket-owner-a',
      );

      var a = openA();
      final b = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'basket-owner-b',
      );
      final day = DateTime(2026, 11, 15);
      final nextDay = DateTime(2026, 11, 16);
      final foods = FoodRepository(a);
      Future<Food> seed(String name) async {
        final id = await foods.addFood(
          name: name,
          category: 'test',
          calories: 20,
          protein: 1,
          carbs: 3,
          fats: 1,
          servingSize: 100,
          servingUnit: 'g',
        );
        return (await foods.findActiveFoodById(id))!;
      }

      final first = await seed('Test rice');
      final second = await seed('Test beans');
      final earlier = await MealRepository(a).addReviewedFoodAtomically(
        date: day,
        mealType: 'lunch',
        foodId: first.id,
        quantity: 25,
        quantityInGrams: false,
      );
      await PreferencesRepository(a).mutate(
        set: {
          'diary.multiAddByDefault': 'true',
          'diary.mealName.1': 'Training lunch',
          'experience.first_food_commit.v1': 'done',
        },
      );
      final owner = StateProvider<AppDatabase>((ref) => a);
      ProviderContainer openProviders() => ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => ref.watch(owner)),
          selectedLogDateProvider.overrideWith((ref) => day),
          foodLogPopularFoodsProvider.overrideWith(
            (ref) async => identical(ref.watch(databaseProvider), a)
                ? [first, second]
                : <Food>[],
          ),
        ],
      );
      var container = openProviders();
      Future<void> show({
        String meal = 'lunch',
        bool open = true,
        String language = 'en',
      }) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: open
                  ? FoodLogPage(initialMealType: meal)
                  : const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder key(String value) => find.byKey(Key(value));
      Future<void> tap(String value) async {
        final target = key(value);
        if (value.startsWith('food-log-add-') && target.evaluate().isEmpty) {
          final foodList = find
              .descendant(
                of: key('food-log-reference-page'),
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.down,
                ),
              )
              .first;
          await tester.scrollUntilVisible(target, 160, scrollable: foodList);
        }
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<List<MealItem>> active(AppDatabase db) =>
          (db.select(db.mealItems)..where((r) => r.deletedAt.isNull())).get();
      Future<void> restartA() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
        await a.close();
        a = openA();
        container = openProviders();
      }

      try {
        await show();
        expect(find.text('Training lunch'), findsOneWidget);
        await tap('food-log-add-${first.id}');
        await tap('food-log-add-${second.id}');
        expect(find.text('Food basket (2)'), findsOneWidget);
        expect((await active(a)).single.id, earlier.id);
        await tap('food-log-basket-summary');
        await tap('food-log-basket-row-0');
        await tester.enterText(key('food-log-basket-quantity'), '125');
        await tap('food-log-basket-quantity-save');
        await tap('food-log-basket-remove-1');
        expect(find.text('Food basket (1)'), findsOneWidget);
        final oldSave = tester
            .widget<TextButton>(key('food-log-basket-checkout'))
            .onPressed!;
        container.read(owner.notifier).state = b;
        await tester.pumpAndSettle();
        expect(key('food-log-basket-summary'), findsNothing);
        oldSave();
        await tester.pumpAndSettle();
        expect(await active(b), isEmpty);
        expect((await active(a)).single.id, earlier.id);
        container.read(owner.notifier).state = a;
        await tester.pumpAndSettle();
        container.read(selectedLogDateProvider.notifier).state = nextDay;
        await tester.pumpAndSettle();
        expect(find.text('Food basket (0)'), findsOneWidget);
        container.read(selectedLogDateProvider.notifier).state = day;
        await show(meal: 'dinner');
        expect(find.text('Food basket (0)'), findsOneWidget);
        await show(open: false);
        await show(language: 'ar');
        expect(find.textContaining('سلة الطعام'), findsWidgets);
        expect(find.text('Training lunch'), findsOneWidget);
        await show();
        expect(find.text('Food basket (1)'), findsOneWidget);
        await restartA();
        final preferences = PreferencesRepository(a);
        final ownerKey = LocalDatabaseScope.keyForOwner(a.localOwnerId);
        final draftKey = 'foodBasketDraftV1.$ownerKey.2026-11-15.lunch';
        final original =
            jsonDecode((await preferences.get(draftKey))!)
                as Map<String, dynamic>;
        final originalRows = original['rows'] as List<dynamic>;
        final damaged = jsonEncode({
          ...original,
          'rows': [
            ...originalRows,
            {'food': 'damaged'},
          ],
        });
        await preferences.set(draftKey, damaged);
        await show();
        expect(find.text('Food basket (1)'), findsOneWidget);
        expect(find.textContaining('Unavailable (1)'), findsOneWidget);
        expect(key('food-log-basket-checkout'), findsNothing);
        await tap('food-log-basket-summary');
        expect(find.text('125 g'), findsOneWidget);
        expect(await preferences.get(draftKey), damaged);
        expect((await active(a)).single.id, earlier.id);
        await tap('food-log-basket-remove-unavailable');
        expect(find.textContaining('Draft · Saved'), findsOneWidget);
        expect(jsonDecode((await preferences.get(draftKey))!), original);
        expect((await active(a)).single.id, earlier.id);
        await tap('food-log-add-${second.id}');
        final save = tester
            .widget<TextButton>(key('food-log-basket-checkout'))
            .onPressed!;
        save();
        save();
        await tester.pumpAndSettle();
        final saved = await active(a);
        expect(saved, hasLength(3));
        expect(
          saved.where((row) => row.id != earlier.id).map((r) => r.quantity),
          unorderedEquals([125.0, 100.0]),
        );
        expect(saved.every((r) => r.mealId == earlier.mealId), isTrue);
        await restartA();
        await show();
        expect(find.text('Food basket (0)'), findsOneWidget);
        expect(
          (await active(a)).map((row) => row.id),
          unorderedEquals(saved.map((row) => row.id)),
        );
        await tap('food-log-basket-undo');
        await restartA();
        await show();
        expect(key('food-log-basket-undo'), findsNothing);
        expect(find.text('Food basket (0)'), findsOneWidget);
        expect((await active(a)).single.id, earlier.id);
        expect(await active(b), isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
        await a.close();
        await b.close();
      }
    },
  );
}
