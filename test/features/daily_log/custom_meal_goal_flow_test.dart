import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/diary_meal_slots_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/features/settings/nutrition_goal_schedule_page.dart';
import 'package:body_intelligence_log/shared/widgets/bil_pearl_material.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 80 && !ready(); attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue);
}

void main() {
  testWidgets(
    'selected diary day edits a custom meal goal and Free cannot change it',
    (tester) async {
      tester.view.physicalSize = const Size(420, 980);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final database = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
        localOwnerId: 'custom-meal-goal-widget',
      );
      final earlier = DateTime(2026, 12, 2);
      final selected = DateTime(2026, 12, 10);
      final preferences = PreferencesRepository(database);
      final goals = NutritionGoalScheduleRepository(
        preferences,
        canEditCustomMealTargets: () => true,
      );
      final id = (await tester.runAsync(() async {
        final slots = DiaryMealSlotsRepository(preferences);
        await slots.add('Recovery meal', isCurrent: () => true);
        final id = (await slots.get()).last.id;
        await goals.saveCustomMeal(
          id,
          earlier,
          const NutritionGoalTarget(
            calories: 500,
            carbsPercent: 40,
            proteinPercent: 30,
            fatPercent: 30,
          ),
          isCurrent: () => true,
        );
        return id;
      }))!;

      SubscriptionState access(CommercePlan plan) => SubscriptionState(
        plan: plan,
        entitlements: const {CommerceEntitlement.advancedIntelligence},
        authority: EntitlementAuthority.verifiedServer,
        isPurchasable: false,
        canRestorePurchases: true,
        currentPeriodEndsAt: DateTime.utc(2030),
      );
      final plan = StateProvider<CommercePlan>((_) => CommercePlan.premium);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          selectedLogDateProvider.overrideWith((_) => selected),
          verifiedSubscriptionAccessProvider.overrideWith(
            (ref) => AsyncData(access(ref.watch(plan))),
          ),
        ],
      );
      Map<String, String>? query;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                DailyLogPage(initialMealType: id, focusMealEntry: true),
          ),
          GoRoute(
            path: '/settings/nutrition-goal-schedule',
            builder: (_, state) {
              query = state.uri.queryParameters;
              return NutritionGoalSchedulePage(
                initialMeal: query?['meal'],
                initialDate: DateTime.tryParse(query?['date'] ?? ''),
              );
            },
          ),
        ],
      );

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target.hitTestable());
        await tester.pump();
      }

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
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
        final calories = find.byKey(const Key('daily-meal-goal-calories'));
        final edit = find.byKey(const Key('daily-meal-edit-goal'));
        await _waitFor(
          tester,
          () =>
              calories.evaluate().isNotEmpty &&
              (tester.widget<Text>(calories).data ?? '').contains('500'),
        );
        await tap(edit);
        final slot = find.byKey(Key('nutrition-meal-goal-$id'));
        await _waitFor(tester, () => slot.evaluate().isNotEmpty);
        expect(query, {'meal': id, 'date': '2026-12-10'});
        expect(tester.widget<ListTile>(slot).selected, isTrue);
        expect(
          find.descendant(of: slot, matching: find.textContaining('Dec 10')),
          findsOneWidget,
        );
        await tap(slot);
        await _waitFor(
          tester,
          () => find.byKey(const Key('schedule-grams')).evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 350));
        final modal = find.byType(BilPearlMaterialAlertDialog);
        final inputs = find.descendant(
          of: modal,
          matching: find.byType(TextField),
        );
        expect(inputs, findsNWidgets(4));
        for (final (index, value) in ['600', '60', '45', '20'].indexed) {
          await tester.enterText(inputs.at(index), value);
        }
        await tester.pump();
        expect(
          tester
              .widgetList<TextField>(inputs)
              .map((field) => field.controller!.text),
          ['600', '60', '45', '20'],
        );
        final save = find.descendant(
          of: modal,
          matching: find.widgetWithText(FilledButton, 'Save'),
        );
        expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
        await tap(save);
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          modal,
          findsNothing,
          reason: tester
              .widgetList<Text>(
                find.descendant(of: modal, matching: find.byType(Text)),
              )
              .map((text) => text.data)
              .whereType<String>()
              .join(' | '),
        );
        await _waitFor(tester, () {
          final schedule = container
              .read(nutritionGoalScheduleProvider)
              .asData
              ?.value;
          return schedule?.mealTargetFor(id, selected)?.calories == 600;
        });
        expect((await goals.read()).mealTargetFor(id, earlier)?.calories, 500);
        router.pop();
        await _waitFor(
          tester,
          () =>
              calories.evaluate().isNotEmpty &&
              (tester.widget<Text>(calories).data ?? '').contains('600'),
        );
        expect(container.read(selectedLogDateProvider), selected);

        container.read(plan.notifier).state = CommercePlan.free;
        await _waitFor(
          tester,
          () => tester.widget<IconButton>(edit).onPressed == null,
        );
        expect(tester.widget<Text>(calories).data, isNot(contains('600')));
        router.push(
          '/settings/nutrition-goal-schedule?meal=$id&date=2026-12-10',
        );
        await _waitFor(tester, () => slot.evaluate().isNotEmpty);
        expect(tester.widget<ListTile>(slot).onTap, isNull);
        expect(
          find.descendant(of: slot, matching: find.text('Premium')),
          findsOneWidget,
        );
        final live = container.read(nutritionGoalScheduleRepositoryProvider);
        await expectLater(
          live.saveCustomMeal(id, selected, null, isCurrent: () => true),
          throwsStateError,
        );
        expect((await goals.read()).mealTargetFor(id, selected)?.calories, 600);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        container.dispose();
        await tester.pump();
        await database.close();
      }
    },
  );
}
