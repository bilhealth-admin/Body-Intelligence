import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/diary_proposal_day.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meal_builder_page.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meals_recipes_foods_page.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  testWidgets('standalone Meals freezes the policy day at proposal', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 10, 7, 3, 59);
    final changes = StateProvider<AsyncValue<DiaryDayPolicy>>(
      (_) => const AsyncLoading(),
    );
    final scope = ProviderContainer(
      overrides: [
        mealRepositoryProvider.overrideWithValue(_Meals()),
        myMealHistoryProvider.overrideWith((_) => Stream.value(const [])),
        preferencesRepositoryProvider.overrideWithValue(_Preferences()),
        dailyLogCalendarClockProvider.overrideWithValue(() => now),
        selectedLogDateProvider.overrideWith((_) => DateTime(2026, 1, 1)),
        diaryDayPolicyProvider.overrideWith((ref) => ref.watch(changes)),
      ],
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(_library(scope));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create meal'));
    await tester.pump();
    expect(find.byType(MealBuilderPage), findsNothing);
    now = DateTime.utc(2026, 10, 7, 4, 1);
    scope.read(changes.notifier).state = AsyncData(
      DiaryDayPolicy.custom(
        zoneId: 'Etc/UTC',
        cutoffMinutes: 240,
        locationForId: (_) => tz.UTC,
      ),
    );
    await tester.pumpAndSettle();
    final review = find.byType(MealBuilderPage);
    expect(
      tester.widget<MealBuilderPage>(review).initialDate,
      DateTime(2026, 10, 6),
    );

    scope.read(changes.notifier).state = const AsyncData(
      DiaryDayPolicy.calendar(),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<MealBuilderPage>(review).initialDate,
      DateTime(2026, 10, 6),
    );
  });

  testWidgets('embedded diary Meals keeps the explicit selected day', (
    tester,
  ) async {
    final selected = DateTime(2026, 7, 4);
    var policyReads = 0;
    final scope = ProviderContainer(
      overrides: [
        mealRepositoryProvider.overrideWithValue(_Meals()),
        myMealHistoryProvider.overrideWith((_) => Stream.value(const [])),
        selectedLogDateProvider.overrideWith((_) => selected),
        diaryDayPolicyProvider.overrideWith((_) {
          policyReads++;
          return const AsyncLoading();
        }),
      ],
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(_library(scope, mealType: 'lunch'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create meal'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MealBuilderPage>(find.byType(MealBuilderPage)).initialDate,
      selected,
    );
    expect(policyReads, 0);
  });

  testWidgets('a replacement preferences owner retires a pending proposal', (
    tester,
  ) async {
    final owner = StateProvider<PreferencesRepository>((_) => _Preferences());
    final scope = ProviderContainer(
      overrides: [
        preferencesRepositoryProvider.overrideWith((ref) => ref.watch(owner)),
        diaryDayPolicyProvider.overrideWithValue(const AsyncLoading()),
      ],
    );
    addTearDown(scope.dispose);
    late Future<DateTime?> result;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => result = captureDiaryProposalDay(context),
                child: const Text('Capture'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Capture'));
    await tester.pump();
    scope.read(owner.notifier).state = _Preferences();
    await tester.pump();
    expect(await result, isNull);
    expect(find.byType(SnackBar), findsNothing);
  });
}

Widget _library(ProviderContainer container, {String? mealType}) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: SavedNutritionLibraryContent(
            tab: SavedNutritionLibraryTab.meals,
            diaryMealType: mealType,
          ),
        ),
      ),
    );

final class _Preferences implements PreferencesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Meals implements MealRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
