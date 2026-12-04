import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_meals_list.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart'
    show nutritionGoalScheduleProvider;
import 'package:body_intelligence_log/features/settings/premium_meal_features_page.dart'
    show mealCalorieGoalsProvider;
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'daily_log_nutrition_fixtures.dart';

void main() {
  for (final (meal, expected) in [
    ('breakfast', '650 kcal'),
    ('lunch', '480 kcal'),
  ]) {
    testWidgets('focused $meal uses its own goal before the day total', (
      tester,
    ) async {
      final database = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
        localOwnerId: 'focused-meal-goal-widget',
      );
      final selected = DateTime(2026, 12, 7);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                DailyLogPage(initialMealType: meal, focusMealEntry: true),
          ),
        ],
      );
      try {
        final initialMeals = await tester.runAsync(
          () => database.select(database.meals).get(),
        );
        expect(initialMeals, isEmpty);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              selectedLogDateProvider.overrideWith((_) => selected),
              nutritionGoalScheduleProvider.overrideWithValue(
                const AsyncData(
                  NutritionGoalSchedule(
                    dayTargets: {
                      DateTime.monday: NutritionGoalTarget(
                        calories: 2400,
                        carbsPercent: 40,
                        proteinPercent: 30,
                        fatPercent: 30,
                      ),
                    },
                    mealTargets: {
                      'breakfast': NutritionGoalTarget(
                        calories: 650,
                        carbsPercent: 40,
                        proteinPercent: 30,
                        fatPercent: 30,
                      ),
                    },
                  ),
                ),
              ),
              mealCalorieGoalsProvider.overrideWithValue(
                const AsyncData({'breakfast': 390.0, 'lunch': 480.0}),
              ),
              verifiedSubscriptionAccessProvider.overrideWithValue(
                AsyncData(
                  SubscriptionState(
                    plan: CommercePlan.premium,
                    entitlements: const {
                      CommerceEntitlement.advancedIntelligence,
                    },
                    authority: EntitlementAuthority.verifiedServer,
                    isPurchasable: false,
                    canRestorePurchases: true,
                    currentPeriodEndsAt: DateTime.utc(2030),
                  ),
                ),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
            ),
          ),
        );
        final calories = find.byKey(const Key('daily-meal-goal-calories'));
        for (
          var frame = 0;
          frame < 60 && calories.evaluate().isEmpty;
          frame++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(calories, findsOneWidget);
        expect(tester.widget<Text>(calories).data, expected);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        await tester.pump();
        await tester.runAsync(database.close);
      }
    });
  }

  testWidgets('an empty Today meal card stays free of goal summaries', (
    tester,
  ) async {
    await pumpDiaryEvidence(
      tester,
      DailyMealsList(
        arabic: false,
        meals: const AsyncData(<MealWithItems>[]),
        onAdd: (_) {},
        onEdit: (_, _) async {},
        onActions: (_, _) async {},
      ),
      mealSlots: diaryEvidenceLegacySlots,
    );

    expect(
      find.byKey(const Key('daily-meal-macro-goal-breakfast')),
      findsNothing,
    );
    expect(find.text('Open meal'), findsNWidgets(4));
    expect(find.textContaining('%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
