part of '../coach_page_lifecycle_regression_test.dart';

final class _TodayRecipeProviderFailures extends ProviderObserver {
  final errors = <String>[];

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    errors.add(
      '$error\n${stackTrace.toString().split('\n').take(5).join('\n')}',
    );
  }
}

void registerCoachTodayRecipeCases() {
  testWidgets(
    'Coach today recipes open the reviewed recipe civil day locally',
    (tester) async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'audit-owner',
      );
      final gateway = _HeldGateway();
      final failures = _TodayRecipeProviderFailures();
      var now = DateTime(2026, 9, 9, 12);
      var planTier = CommercePlan.premiumAiCoach;
      try {
        final router = await _mount(
          tester,
          database: database,
          gateway: gateway,
          observers: [failures],
          subscriptionLoader: () async => SubscriptionState(
            plan: planTier,
            entitlements: {},
            authority: EntitlementAuthority.verifiedServer,
            currentPeriodEndsAt: DateTime(2030),
            isPurchasable: false,
            canRestorePurchases: false,
          ),
          diaryPolicy: const DiaryDayPolicy.calendar(),
          conversationClock: () => now,
          contextLoader: () async => CoachContextSnapshot(
            generatedAt: now,
            diaryDayKey: '2026-09-09',
            profile: const {},
            weights: const [],
            nutritionDays: const [
              CoachNutritionDay(
                day: '2026-09-09',
                meals: [],
                calories: 400,
                protein: 25,
                carbs: 45,
                fat: 12,
                sodium: 400,
              ),
            ],
            waterHistory: const [],
            computedHealth: const {
              'dailyTargets': {
                'caloriesKcal': 1050,
                'proteinG': 70,
                'carbsG': 105,
                'fatG': 34,
              },
            },
          ),
        );

        Future<void> openResults() async {
          await tester.tap(find.byKey(const Key('ai-coach-quick-prompts')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('ai-coach-prompt-1')), findsOneWidget);
          await tester.tap(find.byKey(const Key('ai-coach-today-recipes')));
          await tester.pump(const Duration(milliseconds: 400));
          final timer = Stopwatch()..start();
          while (find.text('View recipe').evaluate().isEmpty &&
              timer.elapsed < const Duration(seconds: 8)) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
            await tester.pump(const Duration(milliseconds: 25));
          }
          await tester.pumpAndSettle();
          expect(
            find.text('View recipe'),
            findsNWidgets(3),
            reason: failures.errors.join('\n'),
          );
        }

        await openResults();
        final macros = find.byKey(const Key('coach-today-recipe-macros'));
        expect(macros, findsNWidgets(3));
        await tester.tap(find.text('View recipe').first);
        await tester.pumpAndSettle();
        final recipeDestination = find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.data?.startsWith('/wellness/recipes?') == true,
        );
        final location = Uri.parse(
          tester.widget<Text>(recipeDestination).data!,
        );
        expect(location.path, '/wellness/recipes');
        expect(location.queryParameters['recipe'], isNotEmpty);
        expect(location.queryParameters['date'], '2026-09-09');

        router.pop();
        await tester.pumpAndSettle();
        await openResults();
        await tester.tap(find.text('Plan this recipe').first);
        await tester.pumpAndSettle();
        final planDestination = find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.data?.startsWith('/meal-planner?') == true,
        );
        final plan = Uri.parse(tester.widget<Text>(planDestination).data!);
        expect(
          plan.queryParameters['recipeId'],
          location.queryParameters['recipe'],
        );
        expect(plan.queryParameters['date'], '2026-09-09');
        expect(
          await tester.runAsync(
            () => PreferencesRepository(database).get('mealPlanner.week.v1'),
          ),
          isNull,
        );

        router.pop();
        await tester.pumpAndSettle();
        await openResults();
        final container = ProviderScope.containerOf(
          tester.element(
            find.byKey(const Key('coach-today-recipe-macros')).first,
          ),
          listen: false,
        );
        planTier = CommercePlan.free;
        container.invalidate(verifiedSubscriptionStateProvider);
        final freeRefresh = Stopwatch()..start();
        while ((macros.evaluate().isNotEmpty ||
                find.text('View recipe').evaluate().isEmpty) &&
            freeRefresh.elapsed < const Duration(seconds: 8)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        await tester.pumpAndSettle();
        expect(macros, findsNothing);
        expect(find.text('View recipe'), findsNWidgets(3));
        expect(
          find.byKey(const Key('coach-today-recipe-kcal')),
          findsNWidgets(3),
        );
        now = DateTime(2026, 9, 10, 12);
        await tester.tap(find.text('View recipe').first);
        await tester.pumpAndSettle();
        expect(
          router.routeInformationProvider.value.uri.path,
          '/intelligence-center',
        );
        expect(recipeDestination, findsNothing);
        expect(find.text('View recipe'), findsNothing);
        expect(gateway.calls, 0);
        expect(
          await tester.runAsync(
            () => database.select(database.mealItems).get(),
          ),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await _unmount(tester);
        await tester.pump(Duration.zero);
        await tester.runAsync(database.close);
        await tester.pump(Duration.zero);
      }
    },
  );
}
