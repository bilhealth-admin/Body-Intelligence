import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/wellness/presentation/wellness_tools_pages.dart';
import 'package:body_intelligence_log/shared/widgets/calendar/bil_crystal_date_picker.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show CachingAssetBundle, StandardMessageCodec, rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _drainSleepDiary(WidgetTester tester) async {
  for (var frame = 0; frame < 12; frame++) {
    await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final locale in ['en', 'ar']) {
    testWidgets(
      'Sleep reviews the selected local diary date in $locale',
      (tester) async {
        tester.view.physicalSize = const Size(430, 930);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        try {
          final today = DateTime(2026, 11, 28, 8);
          final earlier = DateTime(2026, 11, 27);
          final oldDiarySelection = DateTime(2026, 11, 23);
          final ar = locale == 'ar';
          final todayFood = ar ? 'شوفان تجريبي' : 'Breakfast oats fixture';
          final earlierFood = ar ? 'أرز تجريبي' : 'Lunch rice fixture';
          final meals = MealRepository(database);
          final foods = FoodRepository(database);

          Future<void> seed({
            required DateTime day,
            required String name,
            required String type,
            required double quantity,
          }) async {
            final food = await foods.addFood(
              name: name,
              category: 'grains',
              calories: 120,
              protein: 4,
              carbs: 24,
              fats: 0,
              fatsKnown: false,
              servingSize: 100,
              servingUnit: 'g',
            );
            final meal = await meals.createMeal(
              date: day,
              name: type,
              type: type,
            );
            await meals.addMealItem(
              mealId: meal,
              foodId: food,
              quantity: quantity,
              quantityInGrams: true,
            );
          }

          await tester.runAsync(() async {
            await seed(
              day: today,
              name: todayFood,
              type: 'breakfast',
              quantity: 50,
            );
            await seed(
              day: earlier,
              name: earlierFood,
              type: 'lunch',
              quantity: 125,
            );
          });

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(database),
                sleepNowProvider.overrideWithValue(() => today),
                seedCatalogProvider.overrideWith((_) async {}),
                selectedLogDateProvider.overrideWith((_) => oldDiarySelection),
              ],
              child: MaterialApp(
                locale: Locale(locale),
                theme: ThemeData(splashFactory: InkRipple.splashFactory),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: DefaultAssetBundle(
                  bundle: _SleepHeroBundle(),
                  child: const SleepTrackerPage(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text(ar ? 'الرؤى' : 'Insights'));
          await tester.pumpAndSettle();
          expect(find.text('N/A'), findsOneWidget);
          final insights = find.byKey(const Key('sleep-insights-tab'));
          final scrollable = find.descendant(
            of: insights,
            matching: find.byType(Scrollable),
          );
          final card = find.byKey(const Key('sleep-food-diary'));
          await tester.scrollUntilVisible(card, 180, scrollable: scrollable);
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: card,
              matching: find.text(ar ? 'الأطعمة المسجّلة' : 'Foods logged'),
            ),
            findsOneWidget,
          );
          expect(find.text(todayFood), findsOneWidget);
          expect(find.text(ar ? 'الإفطار' : 'Breakfast'), findsOneWidget);
          if (!ar) {
            expect(find.text('50 g'), findsOneWidget);
            expect(find.text('Protein 2 g'), findsOneWidget);
          }
          expect(find.text(earlierFood), findsNothing);
          expect(find.text(ar ? 'دهون —' : 'Fat —'), findsOneWidget);

          final dateButton = find.byKey(const Key('sleep-food-diary-date'));
          await tester.ensureVisible(dateButton);
          await tester.tap(dateButton);
          await tester.pumpAndSettle();
          final picker = find.byType(BilCrystalDatePickerDialog);
          final strings = MaterialLocalizations.of(tester.element(picker));
          final day = find.descendant(
            of: picker,
            matching: find.text(strings.formatDecimal(earlier.day)),
          );
          await tester.tap(day);
          await tester.tap(find.text(strings.okButtonLabel));
          await tester.pumpAndSettle();

          expect(find.text(todayFood), findsNothing);
          expect(find.text(earlierFood), findsOneWidget);
          expect(find.text(ar ? 'الغداء' : 'Lunch'), findsOneWidget);
          if (!ar) expect(find.text('125 g'), findsOneWidget);

          final container = ProviderScope.containerOf(tester.element(card));
          expect(container.read(selectedLogDateProvider), oldDiarySelection);
          final add = find.byKey(const Key('sleep-food-diary-add'));
          await tester.ensureVisible(add);
          await tester.tap(add);
          await tester.pumpAndSettle();
          final foodLog = find.byType(FoodLogPage);
          expect(foodLog, findsOneWidget);
          final foodLogScope = ProviderScope.containerOf(
            tester.element(foodLog),
            listen: false,
          );
          expect(foodLogScope.read(selectedLogDateProvider), earlier);
          expect(container.read(selectedLogDateProvider), oldDiarySelection);
          await tester.tap(find.byKey(const Key('food-log-close')));
          await tester.pumpAndSettle();
          expect(find.byType(FoodLogPage), findsNothing);
          expect(find.text(earlierFood), findsOneWidget);
          expect(container.read(selectedLogDateProvider), oldDiarySelection);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await _drainSleepDiary(tester);

          await tester.runAsync(database.close);
          await tester.pump();
        }
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  }
}

// Read the actual hero PNG in this focused fixture without rebuilding the
// application's large asset bundle. Other assets use the normal root bundle.
class _SleepHeroBundle extends CachingAssetBundle {
  static const _hero =
      'assets/images/brand/generated/sleep_hero_photoreal_v1.png';
  final ByteData _heroBytes = ByteData.sublistView(
    File(_hero).readAsBytesSync(),
  );

  @override
  Future<ByteData> load(String key) async {
    if (key == _hero) return _heroBytes;
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage(<String, Object?>{})!;
    }
    return rootBundle.load(key);
  }
}
