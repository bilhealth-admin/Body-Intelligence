import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meal_copy_page.dart';
import 'package:body_intelligence_log/shared/widgets/calendar/bil_crystal_date_picker.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../daily_log/daily_log_nutrition_fixtures.dart';

void main() {
  testWidgets(
    'editing and leaving writes nothing, and double confirm copies once',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = MealRepository(database);
      final sourceDate = DateTime(2026, 11, 18);
      final first = DateTime(2026, 11, 20);
      final second = DateTime(2026, 11, 23);
      final navigator = GlobalKey<NavigatorState>();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final source = (await tester.runAsync(() async {
        await repository.addQuickMacroEntry(
          date: sourceDate,
          mealType: 'breakfast',
          calories: 120,
          protein: 13,
          carbohydrates: 8,
          fat: 4,
          caloriesKnown: true,
          proteinKnown: true,
          carbohydratesKnown: true,
          fatKnown: true,
        );
        return (await repository.watchMealsForDate(sourceDate).first).single;
      }))!;
      Finder keyed(String key) => find.byKey(Key(key));

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<List<MealItem>> items() async => (await tester.runAsync(
        () => database.select(database.mealItems).get(),
      ))!;
      Future<List<Meal>> meals() async =>
          (await tester.runAsync(() => database.select(database.meals).get()))!;

      Future<void> openEditedCopy() async {
        unawaited(
          navigator.currentState!.push<void>(
            MaterialPageRoute<void>(
              builder: (_) => MealCopyPage(source: source, initialDate: first),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(keyed('add-meal-copy-date'));
        final calendar = find.byType(BilCrystalDatePickerDialog);
        await tap(find.descendant(of: calendar, matching: find.text('23')));
        await tap(find.text('Add date'));
        expect(find.byKey(ValueKey(('meal-copy-date', first))), findsOneWidget);
        expect(
          find.byKey(ValueKey(('meal-copy-date', second))),
          findsOneWidget,
        );
      }

      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [mealRepositoryProvider.overrideWithValue(repository)],
            child: MaterialApp(
              navigatorKey: navigator,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const Scaffold(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await openEditedCopy();
        await tap(find.byTooltip('Back'));
        expect(find.byType(MealCopyPage), findsNothing);
        expect(await items(), [source.items.single]);
        expect(await meals(), [source.meal]);

        await openEditedCopy();
        final confirm = keyed('confirm-copy-selected-meal');
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.text('Meal copied.'), findsOneWidget);
        final written = await items();
        expect(written.length, 3);
        final writtenMeals = await meals();
        expect(writtenMeals, hasLength(3));
        expect(
          writtenMeals.map((meal) => DateUtils.dateOnly(meal.date)).toSet(),
          {sourceDate, first, second},
        );
        expect(
          writtenMeals.singleWhere((meal) => meal.id == source.meal.id),
          source.meal,
        );

        await tap(keyed('undo-meal-copy'));
        expect(find.text('Copy undone.'), findsOneWidget);
        expect(
          (await items()).where((item) => item.deletedAt == null).toList(),
          [source.items.single],
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(database.close);
      }
    },
  );

  for (final language in ['en', 'ar']) {
    testWidgets('copy preview preserves saved portion units in $language', (
      tester,
    ) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final source = diaryMeal([
        modernDiaryItem(
          id: 1,
        ).copyWith(quantity: 2, servingUnitSnapshot: 'piece'),
        modernDiaryItem(
          id: 2,
        ).copyWith(quantity: 150, servingUnitSnapshot: 'g'),
        modernDiaryItem(
          id: 3,
        ).copyWith(quantity: 250, servingUnitSnapshot: 'ml'),
        modernDiaryItem(
          id: 4,
        ).copyWith(quantity: 1.5, servingUnitSnapshot: 'serving'),
      ]);
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mealRepositoryProvider.overrideWithValue(
                MealRepository(database),
              ),
            ],
            child: MaterialApp(
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: MealCopyPage(
                source: source,
                initialDate: DateTime(2026, 11, 20),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(language == 'ar' ? '2 قطعة' : '2 piece'),
          findsOneWidget,
        );
        expect(
          find.text(language == 'ar' ? '150 غم' : '150 g'),
          findsOneWidget,
        );
        expect(
          find.text(language == 'ar' ? '250 مل' : '250 ml'),
          findsOneWidget,
        );
        expect(
          find.text(language == 'ar' ? '1.5 حصة' : '1.5 serving'),
          findsOneWidget,
        );
        expect(find.textContaining('2.0 g'), findsNothing);
        expect(tester.takeException(), isNull);
        // Merely reviewing a copy must never write to the diary.
        expect(await database.select(database.meals).get(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await database.close();
      }
    });
  }
}
