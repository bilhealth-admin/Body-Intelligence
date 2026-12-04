import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart'
    show mealRepositoryProvider;
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meal_copy_page.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_meal_slot.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_meals_list.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';
import '../nutrition/food_basis_fixtures.dart';
import 'daily_log_nutrition_fixtures.dart';

void main() {
  for (final locale in ['ar', 'en']) {
    for (final brightness in Brightness.values) {
      for (final width in [320.0, 390.0, 430.0]) {
        for (final scale in [1.0, 2.0]) {
          testWidgets(
            'compact meal rows $locale ${brightness.name} $width $scale',
            (tester) async {
              final opened = <String>[];
              final added = <String>[];
              final semantics = tester.ensureSemantics();
              try {
                await tester.runAsync(loadVisualEvidenceFont);
                final meal = diaryMeal([modernDiaryItem()]);
                final list = DailyMealsList(
                  arabic: locale == 'ar',
                  compactRows: true,
                  meals: AsyncData([meal]),
                  onAdd: opened.add,
                  onQuickAdd: added.add,
                  onEdit: (_, _) async {},
                  onActions: (_, _) async {},
                );
                await pumpDiaryEvidence(
                  tester,
                  list,
                  language: locale,
                  brightness: brightness,
                  width: width,
                  scale: scale,
                  repaintKey: GlobalKey(),
                  mealSlots: diaryEvidenceLegacySlots,
                  theme: visualEvidenceTheme(
                    brightness == Brightness.light
                        ? BilFlagshipTheme.light(isArabic: locale == 'ar')
                        : BilFlagshipTheme.dark(isArabic: locale == 'ar'),
                    fontFamily: 'NotoArabicEvidence',
                  ),
                );
                expect(
                  find.text(locale == 'ar' ? 'افتح الوجبة' : 'Open meal'),
                  findsNothing,
                );
                expect(find.byType(FilledButton), findsNothing);
                expect(
                  find.byKey(const Key('daily-meal-preview-breakfast')),
                  findsOneWidget,
                );
                expect(
                  find.byKey(const Key('daily-meal-preview-dinner')),
                  findsNothing,
                );
                expect(
                  diaryText(tester, 'daily-meal-totals-breakfast'),
                  locale == 'ar' ? '123 سعرة' : '123 cal',
                );
                expect(
                  find.byKey(const Key('daily-meal-totals-dinner')),
                  findsNothing,
                );
                final mealSurface = tester.widget<Material>(
                  find.byKey(const Key('daily-meal-surface-dinner')),
                );
                expect(mealSurface.elevation, 0);
                expect(
                  mealSurface.color,
                  Theme.of(
                    tester.element(
                      find.byKey(const Key('daily-meal-log-dinner')),
                    ),
                  ).colorScheme.surface,
                );
                for (final type in ['breakfast', 'lunch', 'dinner', 'snack']) {
                  final row = find.byKey(Key('daily-meal-log-$type'));
                  await tester.ensureVisible(row);
                  final node = tester.getSemantics(
                    find.byKey(Key('daily-meal-access-$type')),
                  );
                  expect(
                    node.getSemanticsData().hasAction(SemanticsAction.tap),
                    isTrue,
                  );
                  expect(
                    node.getSemanticsData().flagsCollection.isButton,
                    isTrue,
                  );
                  expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
                  if (scale == 1) {
                    expect(tester.getSize(row).height, lessThan(100));
                  }
                  expect(
                    find.descendant(
                      of: row,
                      matching: find.byType(BilCrystalArrow),
                    ),
                    findsNothing,
                  );
                  await tester.tap(find.byKey(Key('daily-meal-title-$type')));
                  await tester.pump();
                  final add = find.byKey(Key('daily-meal-quick-add-$type'));
                  expect(
                    find.byKey(Key('daily-meal-more-$type')),
                    findsOneWidget,
                  );
                  await tester.ensureVisible(add);
                  await tester.tap(add);
                  await tester.pump();
                }
                expect(opened, ['breakfast', 'lunch', 'dinner', 'snack']);
                expect(added, ['breakfast', 'lunch', 'dinner', 'snack']);
                expect(tester.takeException(), isNull);
                if (width == 390 && scale == 1 || width == 320 && scale == 2) {
                  await captureClosureSurface(
                    tester,
                    find.byType(DailyMealsList),
                    'today-meals-$locale-${brightness.name}-${width.round()}-${scale.round()}x',
                  );
                }
              } finally {
                semantics.dispose();
              }
            },
          );
        }
      }
    }
  }

  for (final locale in ['en', 'ar']) {
    testWidgets(
      'previous meal opens review without copying ($locale)',
      (tester) async {
        final database = AppDatabase.forTesting(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        final repository = MealRepository(database);
        final date = DateTime(2026, 10, 5);
        final previousDate = DateTime(2026, 10, 3);
        Future<List<Meal>> selectedMeals() async => [
          for (final meal in await database.select(database.meals).get())
            if (DateUtils.isSameDay(meal.date, date) && meal.deletedAt == null)
              meal,
        ];
        Future<int> addEntry(DateTime day, String meal) =>
            repository.addQuickMacroEntry(
              date: day,
              mealType: meal,
              calories: 125,
              protein: 3,
              carbohydrates: 20,
              fat: 4,
              caloriesKnown: true,
              proteinKnown: true,
              carbohydratesKnown: true,
              fatKnown: true,
            );
        try {
          final current = await tester.runAsync(() async {
            final yesterday = DateTime(2026, 10, 4);
            await addEntry(yesterday, 'breakfast');
            await addEntry(previousDate, 'lunch');
            await addEntry(DateTime(2026, 10, 2), 'lunch');
            await repository.createMeal(
              date: yesterday,
              name: 'Empty lunch',
              type: 'lunch',
            );
            await addEntry(previousDate, 'dinner');
            await addEntry(date, 'dinner');
            await addEntry(DateTime(2026, 10, 6), 'snack');
            await addEntry(DateTime(2026, 7, 1), 'snack');
            return [
              for (final meal in await selectedMeals())
                MealWithItems(
                  meal: meal,
                  items: await repository.getMealItems(meal.id),
                ),
            ];
          });
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(database),
                mealRepositoryProvider.overrideWithValue(repository),
                selectedLogDateProvider.overrideWith((ref) => date),
                diaryMealNamesProvider.overrideWithValue(
                  const AsyncData([null, null, null, null]),
                ),
              ],
              child: MaterialApp(
                locale: Locale(locale),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: DailyMealsList(
                      arabic: locale == 'ar',
                      compactRows: true,
                      previousMealCopyDate: date,
                      meals: AsyncData(current!),
                      onAdd: (_) {},
                      onQuickAdd: (_) {},
                      onEdit: (_, _) async {},
                      onActions: (_, _) async {},
                    ),
                  ),
                ),
              ),
            ),
          );
          final review = find.byKey(
            const Key('daily-meal-review-previous-lunch'),
          );
          for (
            var frame = 0;
            frame < 50 && review.evaluate().isEmpty;
            frame++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(review, findsOneWidget);
          expect(
            find.byKey(const Key('daily-meal-review-previous-breakfast')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('daily-meal-review-previous-dinner')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('daily-meal-review-previous-snack')),
            findsNothing,
          );
          final localDate = MaterialLocalizations.of(
            tester.element(review),
          ).formatShortDate(previousDate);
          expect(
            find.descendant(
              of: review,
              matching: find.textContaining(localDate),
            ),
            findsOneWidget,
          );
          if (locale == 'ar') {
            expect(
              find.descendant(
                of: review,
                matching: find.text('مراجعة الوجبة السابقة'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(of: review, matching: find.text('إضافة سريعة')),
              findsOneWidget,
            );
            await tester.fling(review, const Offset(-120, 0), 600);
          } else {
            await tester.tap(review);
          }
          await tester.pumpAndSettle();
          final copy = tester.widget<MealCopyPage>(find.byType(MealCopyPage));
          expect(copy.source.meal.type, 'lunch');
          expect(DateUtils.dateOnly(copy.source.meal.date), previousDate);
          expect(copy.source.items.single.calories, 125);
          expect(copy.initialDate, date);
          expect(
            find.byKey(const Key('confirm-copy-selected-meal')),
            findsOneWidget,
          );
          final rows = (await tester.runAsync(selectedMeals))!;
          expect(rows.map((row) => row.id), current.map((row) => row.meal.id));
          expect(rows.map((row) => row.type), ['dinner']);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await tester.runAsync(database.close);
        }
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  }

  testWidgets('compact meal unknown stays unknown and zero remains zero', (
    tester,
  ) async {
    for (final calories in <double?>[null, 0]) {
      final meal = diaryMeal([
        modernDiaryItem(
          values: {...basisNutrients, FoodNutrient.calories: calories},
        ),
      ]);
      await pumpDiaryEvidence(
        tester,
        DailyMealsList(
          arabic: false,
          compactRows: true,
          meals: AsyncData([meal]),
          onAdd: (_) {},
          onEdit: (_, _) async {},
          onActions: (_, _) async {},
        ),
        mealSlots: diaryEvidenceLegacySlots,
      );
      expect(
        diaryText(tester, 'daily-meal-totals-breakfast'),
        calories == null ? '— cal' : '0 cal',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('compact row keyboard opens the same meal once', (tester) async {
    final opened = <String>[];
    await pumpDiaryEvidence(
      tester,
      DailyMealsList(
        arabic: false,
        compactRows: true,
        meals: const AsyncData([]),
        onAdd: opened.add,
        onEdit: (_, _) async {},
        onActions: (_, _) async {},
      ),
      mealSlots: diaryEvidenceLegacySlots,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, ['breakfast']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long Arabic meal name remains reachable at 320 and 2x', (
    tester,
  ) async {
    var opened = false;
    const title = 'إفطار عربي طويل يحتاج أكثر من سطر دون تصغير الخط';
    await pumpDiaryEvidence(
      tester,
      DailyMealsList(
        arabic: true,
        compactRows: true,
        meals: const AsyncData([]),
        onAdd: (_) => opened = true,
        onEdit: (_, _) async {},
        onActions: (_, _) async {},
      ),
      mealSlots: [
        const DiaryMealSlot(id: 'breakfast', name: title),
        ...diaryEvidenceLegacySlots.skip(1),
      ],
      language: 'ar',
      width: 320,
      scale: 2,
    );
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.byKey(const Key('daily-meal-log-breakfast')));
    await tester.pump();
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });
}
