import '../../support/bil_waiting_indicators.dart';
import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_log_page.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_entitlement.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_meals_list.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_summary_widgets.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_today_sections.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final mode in ['paid', 'free', 'unknown']) {
    testWidgets('Today meal Quick Add respects $mode access', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final date = DateTime(2026, 11, 26);
      final repository = DailyLogRepository(database);
      await repository.startDay(date);
      final subscription = switch (mode) {
        'paid' => SubscriptionState(
          plan: CommercePlan.premium,
          entitlements: const {CommerceEntitlement.advancedIntelligence},
          authority: EntitlementAuthority.verifiedServer,
          isPurchasable: false,
          canRestorePurchases: false,
        ),
        'free' => SubscriptionState(
          plan: CommercePlan.free,
          entitlements: FreePlan.entitlements,
          authority: EntitlementAuthority.verifiedServer,
          isPurchasable: false,
          canRestorePurchases: false,
        ),
        _ => FreePlan.createState(),
      };
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              dailyLogRepositoryProvider.overrideWithValue(repository),
              selectedLogDateProvider.overrideWith((ref) => date),
              seedCatalogProvider.overrideWith((ref) async {}),
              foodsProvider.overrideWithValue(const AsyncData([])),
              userProfileProvider.overrideWithValue(const AsyncData(null)),
              verifiedSubscriptionAccessProvider.overrideWithValue(
                AsyncData(subscription),
              ),
              verifiedSubscriptionStateProvider.overrideWithValue(
                AsyncData(subscription),
              ),
              dailyMealsProvider.overrideWithValue(const AsyncData([])),
              dailyWaterProvider.overrideWithValue(const AsyncData([])),
              diaryMealNamesProvider.overrideWithValue(
                const AsyncData([null, null, null, null]),
              ),
            ],
            child: const MaterialApp(
              home: DailyLogPage(initialMealType: 'dinner'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        final menu = find.byKey(const Key('daily-meal-more-breakfast'));
        final scroll = find
            .descendant(
              of: find.byKey(const Key('daily-log-today-scroll')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(menu, 250, scrollable: scroll);
        await tester.pumpAndSettle();
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('daily-meal-quick-macros-breakfast')),
        );
        await tester.pumpAndSettle();

        final dialog = find.byKey(const Key('quick-macro-dialog'));
        expect(await database.select(database.mealItems).get(), isEmpty);
        if (mode == 'paid') {
          expect(dialog, findsOneWidget);
          expect(
            find.descendant(of: dialog, matching: find.text('Breakfast')),
            findsOneWidget,
          );
          final confirm = find.byKey(const Key('quick-macro-confirm'));
          expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
          await tester.enterText(
            find.byKey(const Key('quick-macro-field-0')),
            '9',
          );
          await tester.pump();
          await tester.ensureVisible(confirm);
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
          final meal = await database.select(database.meals).getSingle();
          final item = await database.select(database.mealItems).getSingle();
          expect(meal.type, 'breakfast');
          expect(meal.dayKey, '2026-11-26');
          expect(item.mealId, meal.id);
          final evidence = MealFoodEvidence.read(item);
          expect(evidence.value(TrackedNutrient.calories), 9);
          expect(evidence.value(TrackedNutrient.fat), isNull);
          expect(evidence.value(TrackedNutrient.carbohydrates), isNull);
          expect(evidence.value(TrackedNutrient.protein), isNull);
        } else {
          expect(dialog, findsNothing);
          expect(
            find.text(
              mode == 'free'
                  ? 'This feature needs access'
                  : 'Access check unavailable',
            ),
            findsOneWidget,
          );
          expect(
            find.text('View plans'),
            mode == 'free' ? findsOneWidget : findsNothing,
          );
          await tester.tap(find.text('Continue'));
          await tester.pumpAndSettle();
          expect(await database.select(database.mealItems).get(), isEmpty);
        }
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(database.close);
      }
    });
  }

  for (final locale in ['en', 'ar']) {
    testWidgets('diary completion offers optional Progress in $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final date = DateTime(2026, 11, 26);
      final repository = DailyLogRepository(database);
      await repository.startDay(date);
      Uri? progressLocation;
      final router = GoRouter(
        initialLocation: '/daily-log',
        routes: [
          GoRoute(path: '/daily-log', builder: (_, _) => const DailyLogPage()),
          GoRoute(
            path: '/history',
            builder: (_, state) {
              progressLocation = state.uri;
              return Scaffold(
                body: Text(
                  'History view: ${state.uri.queryParameters['view']}',
                ),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            dailyLogRepositoryProvider.overrideWithValue(repository),
            selectedLogDateProvider.overrideWith((ref) => date),
            seedCatalogProvider.overrideWith((ref) async {}),
            foodsProvider.overrideWithValue(const AsyncData([])),
            userProfileProvider.overrideWithValue(const AsyncData(null)),
            verifiedSubscriptionAccessProvider.overrideWithValue(
              AsyncData(FreePlan.createState()),
            ),
            verifiedSubscriptionStateProvider.overrideWithValue(
              AsyncData(FreePlan.createState()),
            ),
            dailyMealsProvider.overrideWithValue(const AsyncData([])),
            dailyWaterProvider.overrideWithValue(const AsyncData([])),
            diaryMealNamesProvider.overrideWithValue(
              const AsyncData([null, null, null, null]),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: Locale(locale),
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
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DailyLogPage)),
      );
      final openLedger = await container.read(
        selectedDailyLedgerProvider.future,
      );
      expect(openLedger.state, DayLifecycleState.open);
      final todayScroll = find
          .descendant(
            of: find.byKey(const Key('daily-log-today-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<void> showOnScreen(Finder target) async {
        await tester.scrollUntilVisible(target, 250, scrollable: todayScroll);
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(target), alignment: .45);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
      }

      final progress = find.byKey(const Key('daily-log-progress'));
      await showOnScreen(progress);
      await tester.tap(progress.hitTestable());
      await tester.pumpAndSettle();
      expect(progressLocation?.queryParameters, {
        'view': 'overview',
        'date': '2026-11-26',
      });
      router.pop();
      await tester.pumpAndSettle();
      expect(container.read(selectedLogDateProvider), date);
      expect((await repository.readLedger(date)).state, DayLifecycleState.open);
      progressLocation = null;

      final complete = find.byKey(const Key('daily-log-complete-day'));
      final action = find.byKey(const Key('daily-log-completed-progress'));
      expect(action, findsNothing);
      await showOnScreen(complete);
      await tester.tap(complete.hitTestable(), warnIfMissed: true);
      await tester.pumpAndSettle();

      expect(
        (await repository.readLedger(date)).state,
        DayLifecycleState.closed,
      );
      final completedDiary = await repository.getForDay(date);
      expect(completedDiary?.closedAt, isNotNull);
      expect(find.byType(DailyLogPage), findsOneWidget);
      expect(find.text('History view: overview'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(
            locale == 'ar' ? 'اكتملت اليوميات' : 'Diary completed',
          ),
        ),
        findsOneWidget,
      );
      final actionLabel = locale == 'ar' ? 'التقدم' : 'Progress';
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(
          find.descendant(
            of: action,
            matching: find.bySemanticsLabel(actionLabel),
          ),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
      expect(action.hitTestable(), findsOneWidget);
      await tester.tap(action.hitTestable(), warnIfMissed: true);
      await tester.pumpAndSettle();
      expect(find.text('History view: overview'), findsOneWidget);
      expect(progressLocation?.queryParameters, {
        'view': 'overview',
        'date': '2026-11-26',
      });
      router.pop();
      await tester.pumpAndSettle();
      final reopen = find.byKey(const Key('daily-log-reopen-day'));
      await showOnScreen(reopen);
      expect(await repository.getForDay(date), completedDiary);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  for (final locale in ['en', 'ar']) {
    for (final width in [320.0, 430.0]) {
      testWidgets('Today shell at $width with large text in $locale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              verifiedSubscriptionAccessProvider.overrideWithValue(
                AsyncData(FreePlan.createState()),
              ),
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
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    DiaryDateNavigator(
                      date: DateTime(2026, 9, 20),
                      arabic: locale == 'ar',
                      onPrevious: () {},
                      onNext: () {},
                      onPick: () {},
                    ),
                    DailyLogSnapshot(
                      arabic: locale == 'ar',
                      meals: const [],
                      water: const [],
                      calorieGoal: 2000,
                    ),
                    DailyMealsList(
                      arabic: locale == 'ar',
                      meals: const AsyncData([]),
                      onAdd: (_) {},
                      onEdit: (_, _) async {},
                      onActions: (_, _) async {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      });
    }
  }
  testWidgets('rapid date taps retain shell and reject a late old-day result', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final initialDate = DateTime(2026, 8, 14);
    final requests = <DateTime, StreamController<List<MealWithItems>>>{};
    addTearDown(() async {
      for (final controller in requests.values) {
        await controller.close();
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          seedCatalogProvider.overrideWith((ref) async {}),
          foodsProvider.overrideWithValue(const AsyncData([])),
          userProfileProvider.overrideWithValue(const AsyncData(null)),
          verifiedSubscriptionAccessProvider.overrideWithValue(
            AsyncData(FreePlan.createState()),
          ),
          verifiedSubscriptionStateProvider.overrideWithValue(
            AsyncData(FreePlan.createState()),
          ),
          selectedLogDateProvider.overrideWith((ref) => initialDate),
          dailyMealsProvider.overrideWith((ref) {
            final date = ref.watch(selectedLogDateProvider);
            final controller = StreamController<List<MealWithItems>>();
            requests[date] = controller;
            return controller.stream;
          }),
          dailyWaterProvider.overrideWithValue(const AsyncData([])),
          selectedDailyLogProvider.overrideWithValue(const AsyncData(null)),
          diaryMealNamesProvider.overrideWithValue(
            const AsyncData([null, null, null, null]),
          ),
        ],
        child: _localizedApp(const DailyLogPage()),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DailyLogPage)),
    );
    requests[initialDate]!.add([]);
    await tester.pumpAndSettle();
    final pageState = tester.state(find.byType(DailyLogPage));
    Finder weekDay(DateTime date) =>
        find.byKey(ValueKey('daily-log-week-${date.toIso8601String()}'));
    final intermediate = DateUtils.addDaysToDate(initialDate, -1);
    await tester.tap(weekDay(intermediate));
    await tester.pump();
    final oldRequest = requests[intermediate]!;
    final finalDate = DateUtils.addDaysToDate(initialDate, -3);
    // Two concrete calendar days are selected without an intervening frame.
    await tester.tap(weekDay(DateUtils.addDaysToDate(initialDate, -2)));
    await tester.tap(weekDay(finalDate));
    await tester.pumpAndSettle();
    expect(container.read(selectedLogDateProvider), finalDate);
    expect(
      identical(pageState, tester.state(find.byType(DailyLogPage))),
      isTrue,
    );
    expect(find.byType(DiaryDateNavigator), findsOneWidget);
    final summary = tester.widget<DailyLogSnapshot>(
      find.byKey(const Key('daily-log-today-summary')),
    );
    expect(summary.loading, isFalse);
    expect(
      summary.meals,
      isEmpty,
      reason: 'Never label old totals as new date',
    );
    expect(
      find.byKey(const Key('daily-summary-calories-loading')),
      findsNothing,
      reason: 'Date arrows must not flash the calorie loading placeholder.',
    );
    expect(
      find.byKey(const Key('daily-meal-loading-skeleton')),
      findsNothing,
      reason: 'Date arrows must keep the real meal-card shell mounted.',
    );
    for (final type in const ['breakfast', 'lunch', 'dinner', 'snack']) {
      expect(find.byKey(Key('daily-meal-card-$type')), findsOneWidget);
    }
    expect(bilWaitingIndicators(), findsNothing);
    requests[finalDate]!.add([]);
    await tester.pumpAndSettle();
    oldRequest.addError(StateError('late abandoned date'));
    await tester.pumpAndSettle();
    expect(container.read(selectedLogDateProvider), finalDate);
    expect(container.read(dailyMealsProvider).hasError, isFalse);
    expect(container.read(dailyMealsProvider).isLoading, isFalse);
    expect(find.byKey(const Key('daily-meal-card-breakfast')), findsOneWidget);
    final headerTop = tester.getTopLeft(find.byType(DiaryDateNavigator));
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(DiaryDateNavigator)),
      headerTop,
      reason: 'The reference date header stays visible while Today scrolls',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  test('meal planner remains a contextual action on each meal card', () {
    final source = File(
      'lib/features/daily_log/presentation/daily_log_meals_list.dart',
    ).readAsStringSync();
    expect(source, contains("Key('daily-meal-planner-\$type')"));
    expect(source, contains("context.push('/meal-planner')"));
  });

  testWidgets('previous and next keep date truth in LTR and RTL', (
    tester,
  ) async {
    var selected = DateTime(2026, 9, 20);

    Future<void> pumpNavigator(TextDirection direction) async {
      await tester.pumpWidget(
        _localizedApp(
          Directionality(
            textDirection: direction,
            child: Scaffold(
              body: DiaryDateNavigator(
                date: selected,
                arabic: direction == TextDirection.rtl,
                onPrevious: () =>
                    selected = selected.subtract(const Duration(days: 1)),
                onNext: () => selected = selected.add(const Duration(days: 1)),
                onPick: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pumpNavigator(TextDirection.ltr);
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('daily-log-previous')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.chevron_left_rounded,
    );
    await tester.tap(find.byKey(const Key('daily-log-previous')));
    expect(selected, DateTime(2026, 9, 19));
    await tester.tap(find.byKey(const Key('daily-log-next')));
    expect(selected, DateTime(2026, 9, 20));

    await pumpNavigator(TextDirection.rtl);
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('daily-log-previous')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.chevron_left_rounded,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('daily-log-next')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.chevron_right_rounded,
      reason: 'Material mirrors both glyphs once for RTL',
    );
    await tester.tap(find.byKey(const Key('daily-log-previous')));
    expect(selected, DateTime(2026, 9, 19));
    await tester.tap(find.byKey(const Key('daily-log-next')));
    expect(selected, DateTime(2026, 9, 20));
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      'compact date controls keep 48dp targets at 320dp (${locale.languageCode})',
      (tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final calls = <String>[];
        for (final scale in [1.0, 2.0]) {
          await tester.pumpWidget(
            _localizedApp(
              locale: locale,
              Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    body: DiaryDateNavigator(
                      date: DateTime(2026, 9, 20),
                      today: DateTime(2026, 9, 21),
                      arabic: locale.languageCode == 'ar',
                      todayHeader: true,
                      onBack: () => calls.add('back'),
                      onPrevious: () => calls.add('previous'),
                      onNext: () => calls.add('next'),
                      onPick: () => calls.add('date-picker'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final action in ['back', 'previous', 'next', 'date-picker']) {
            final button = find.byKey(Key('daily-log-$action'));
            expect(button.hitTestable(), findsOneWidget);
            final rect = tester.getRect(button);
            expect(rect.width, greaterThanOrEqualTo(48));
            expect(rect.height, greaterThanOrEqualTo(48));
            final bubble = find.descendant(
              of: button,
              matching: find.byKey(const Key('bil-crystal-arrow-bubble')),
            );
            expect(
              tester.getSize(bubble),
              Size.square(action == 'back' ? 40 : 32),
            );
            await tester.tapAt(Offset(rect.center.dx, rect.top + 3));
            await tester.pumpAndSettle();
            expect(calls.last, action);
          }
          final previous = find.byKey(const Key('daily-log-previous'));
          final next = find.byKey(const Key('daily-log-next'));
          final previousX = tester.getCenter(previous).dx;
          final nextX = tester.getCenter(next).dx;
          expect(previousX < nextX, locale.languageCode == 'en');
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  testWidgets('Today overview presents date and profile at 320dp in RTL', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    await tester.pumpWidget(
      _localizedApp(
        locale: const Locale('ar'),
        Scaffold(
          body: DiaryDateNavigator(
            date: DateTime(2026, 9, 20),
            today: DateTime(2026, 9, 21),
            arabic: true,
            todayHeader: true,
            onBack: () => calls.add('back'),
            onPrevious: () => calls.add('previous'),
            onNext: () => calls.add('next'),
            onPick: () => calls.add('date'),
            onProfile: () => calls.add('profile'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final date = find.byKey(const Key('daily-log-date-picker'));
    final profile = find.byKey(const Key('daily-log-profile'));
    expect(
      find.descendant(of: date, matching: find.text('٢٠/٩/٢٠٢٦')),
      findsOneWidget,
    );
    expect(tester.widget<IconButton>(profile).tooltip, 'الملف الشخصي');
    expect(tester.getCenter(profile).dx, lessThan(tester.getCenter(date).dx));
    expect(tester.getSize(profile), const Size.square(48));
    expect(find.byKey(const Key('daily-log-previous')), findsNothing);
    expect(find.byKey(const Key('daily-log-next')), findsNothing);
    await tester.tap(date);
    await tester.tap(profile);
    expect(calls, ['date', 'profile']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('date labels never move the previous and next controls', (
    tester,
  ) async {
    var date = DateTime(2026, 9, 9);

    Widget navigator() => _localizedApp(
      StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: DiaryDateNavigator(
            date: date,
            arabic: false,
            todayHeader: true,
            onBack: () {},
            onPrevious: () => setState(() => date = DateTime(2026, 12, 28)),
            onNext: () => setState(() => date = DateTime(2026, 1, 1)),
            onPick: () {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(navigator());
    await tester.pumpAndSettle();
    final previous = find.byKey(const Key('daily-log-previous'));
    final next = find.byKey(const Key('daily-log-next'));
    final previousCenter = tester.getCenter(previous);
    final nextCenter = tester.getCenter(next);

    await tester.tap(previous);
    await tester.pump();
    expect(tester.getCenter(previous), previousCenter);
    expect(tester.getCenter(next), nextCenter);

    await tester.tap(next);
    await tester.pump();
    expect(tester.getCenter(previous), previousCenter);
    expect(tester.getCenter(next), nextCenter);
  });

  testWidgets('date loading keeps a stable summary and meal shell', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          verifiedSubscriptionAccessProvider.overrideWithValue(
            AsyncData(FreePlan.createState()),
          ),
          diaryMealNamesProvider.overrideWithValue(
            const AsyncData(<String?>[null, null, null, null]),
          ),
        ],
        child: _localizedApp(
          Scaffold(
            body: ListView(
              children: [
                const DailyLogSnapshot(
                  arabic: false,
                  meals: [],
                  water: [],
                  loading: true,
                  calorieGoal: 2000,
                ),
                DailyMealsList(
                  arabic: false,
                  meals: const AsyncLoading(),
                  onAdd: (_) {},
                  onEdit: (_, _) async {},
                  onActions: (_, _) async {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('daily-summary-calories-loading')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('daily-meal-loading-skeleton')),
      findsOneWidget,
    );
    expect(bilWaitingIndicators(), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('week strip exposes the full date of every compact marker', (
    tester,
  ) async {
    final selected = DateTime(2026, 10, 14);
    await tester.pumpWidget(
      _localizedApp(
        Scaffold(
          body: DailyLogWeekStrip(
            date: selected,
            firstDate: DateTime(2000),
            lastDate: DateTime(2027),
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    // The selected date now remains centred rather than moving with weekday.
    const offset = 3;
    for (var index = 0; index < 7; index++) {
      final day = DateTime(
        selected.year,
        selected.month,
        selected.day - offset + index,
      );
      final button = find.byKey(
        ValueKey('daily-log-week-${day.toIso8601String()}'),
      );
      final dateLabel = MaterialLocalizations.of(
        tester.element(button),
      ).formatFullDate(day);
      expect(
        find.ancestor(
          of: button,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                (widget.properties.label?.startsWith(dateLabel) ?? false),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: button, matching: find.text('${day.day}')),
        findsNothing,
      );
    }
  });

  testWidgets('empty day still exposes all four meal entry points', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diaryMealNamesProvider.overrideWithValue(
            const AsyncData(<String?>[null, null, null, null]),
          ),
        ],
        child: _localizedApp(
          Scaffold(
            body: DailyMealsList(
              arabic: false,
              meals: const AsyncData([]),
              onAdd: (_) {},
              onEdit: (_, _) async {},
              onActions: (_, _) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    for (final type in const ['breakfast', 'lunch', 'dinner', 'snack']) {
      expect(find.byKey(Key('daily-meal-card-$type')), findsOneWidget);
      expect(find.byKey(Key('daily-meal-log-$type')), findsOneWidget);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}

MaterialApp _localizedApp(Widget home, {Locale locale = const Locale('en')}) =>
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );
