import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/food_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnavailableBasketPreference extends PreferencesRepository {
  _UnavailableBasketPreference(AppDatabase database) : super(database);

  @override
  Future<String?> get(String key) {
    if (key == 'diary.multiAddByDefault') {
      return Future.error(StateError('Basket preference unavailable'));
    }
    return super.get(key);
  }
}

void main() {
  testWidgets('Today can search when the basket preference cannot be read', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        preferencesRepositoryProvider.overrideWithValue(
          _UnavailableBasketPreference(database),
        ),
      ],
    );
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DailyLogPage(
              focusMealEntry: true,
              initialMealType: 'lunch',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('daily-meal-food-search-bar'));
      await tester.ensureVisible(search);
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('daily-meal-search-landing')),
        findsOneWidget,
      );
      expect(find.byType(FoodLogPage), findsNothing);
      expect(await database.select(database.mealItems).get(), isEmpty);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(milliseconds: 50));
      await database.close();
    }
  });
  testWidgets(
    'Today meal search opens the enabled basket and retires its route on day change',
    (tester) async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'basket-entry',
      );
      await PreferencesRepository(
        database,
      ).set('diary.multiAddByDefault', 'true');
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          selectedLogDateProvider.overrideWith((ref) => DateTime(2026, 11, 12)),
        ],
      );
      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: const DailyLogPage(
                focusMealEntry: true,
                initialMealType: 'lunch',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final search = find.byKey(const Key('daily-meal-food-search-bar'));
        await tester.ensureVisible(search);
        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(find.byType(FoodLogPage), findsOneWidget);
        expect(
          tester
              .widget<DropdownButton<String>>(
                find.byKey(const Key('food-log-select-meal')),
              )
              .value,
          'lunch',
        );
        expect(
          find.byKey(const Key('food-log-basket-summary')),
          findsOneWidget,
        );
        container.read(selectedLogDateProvider.notifier).state = DateTime(
          2026,
          11,
          13,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FoodLogPage), findsNothing);
        expect(search, findsOneWidget);
        expect(await database.select(database.mealItems).get(), isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
        await database.close();
      }
    },
  );
}
