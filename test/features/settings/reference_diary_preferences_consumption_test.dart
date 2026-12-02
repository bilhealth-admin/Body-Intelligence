import 'dart:io';

import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/features/settings/reference_preferences_pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  test('meal names are stored atomically and consumed by diary rows', () {
    final settings = File(
      'lib/features/settings/reference_preferences_pages.dart',
    ).readAsStringSync();
    final providers = File(
      'lib/features/daily_log/providers/daily_log_provider.dart',
    ).readAsStringSync();
    final meals = File(
      'lib/features/daily_log/presentation/daily_log_meals_list.dart',
    ).readAsStringSync();
    expect(settings, contains('.mutateIfUnchanged('));
    expect(settings, contains('canPop: !saving'));
    expect(providers, contains('diaryMealNamesProvider'));
    expect(meals, contains('_resolvedMealName('));
    expect(meals, contains('mealNames'));
  });

  test('default search selection controls real nutrition landing tab', () {
    final source = File(
      'lib/features/nutrition/presentation/meals_recipes_foods_page.dart',
    ).readAsStringSync();
    expect(source, contains("get('diary.defaultSearchTab')"));
    expect(source, contains("'meals' => 0"));
    expect(source, contains("'recipes' => 1"));
    expect(source, contains("'my_foods' || _ => 2"));
    expect(source, contains('initialIndex: initialIndex'));
  });

  test('diary fallback copy used by defaults exists across 25 locales', () {
    for (final locale in RuntimeCopy.supported) {
      for (final key in const [
        'Breakfast',
        'Lunch',
        'Dinner',
        'Snack',
        'Unavailable',
        'Restore default meal name',
      ]) {
        final value = RuntimeCopy.resolve(key, locale);
        expect(value, isNotNull, reason: '$locale: $key');
        expect(value!.trim(), isNotEmpty, reason: '$locale: $key');
      }
    }
  });

  testWidgets('meal editor preserves localized defaults and explicit labels', (
    tester,
  ) async {
    final repository = _MemoryMealPreferences({
      'diary.mealName.1': 'Lunch',
      'diary.mealName.3': '',
    });
    final owners = NotifierProvider<_MealNameOwner, PreferencesRepository>(
      () => _MealNameOwner(repository),
    );
    final scope = ProviderContainer(
      overrides: [
        preferencesRepositoryProvider.overrideWith((ref) => ref.watch(owners)),
      ],
    );
    addTearDown(scope.dispose);

    await _pumpMealNames(tester, scope, const Locale('en'));
    await tester.enterText(
      find.byKey(const ValueKey('meal-name-field-2')),
      'Supper',
    );
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repository.values, {
      'diary.mealName.1': 'Lunch',
      'diary.mealName.2': 'Supper',
      'diary.mealName.3': '',
    });
    await _pumpMealNames(tester, scope, const Locale('ar'));
    final breakfast = tester.widget<TextField>(
      find.byKey(const ValueKey('meal-name-field-0')),
    );
    final lunch = tester.widget<TextField>(
      find.byKey(const ValueKey('meal-name-field-1')),
    );
    expect(breakfast.controller!.text, matches(RegExp(r'[\u0600-\u06FF]')));
    expect(lunch.controller!.text, 'Lunch');
    expect(repository.values.containsKey('diary.mealName.0'), isFalse);

    await _pumpMealNames(tester, scope, const Locale('en'));
    final resetSnack = find.byKey(const ValueKey('meal-name-reset-3'));
    await tester.ensureVisible(resetSnack);
    await tester.tap(resetSnack);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repository.values.containsKey('diary.mealName.3'), isFalse);
    expect(repository.values['diary.mealName.1'], 'Lunch');
  });

  testWidgets('a switched owner cannot inherit unsaved meal names', (
    tester,
  ) async {
    final first = _MemoryMealPreferences({'diary.mealName.0': 'Morning'});
    final second = _MemoryMealPreferences({});
    final owners = NotifierProvider<_MealNameOwner, PreferencesRepository>(
      () => _MealNameOwner(first),
    );
    final scope = ProviderContainer(
      overrides: [
        preferencesRepositoryProvider.overrideWith((ref) => ref.watch(owners)),
      ],
    );
    addTearDown(scope.dispose);

    await _pumpMealNames(tester, scope, const Locale('en'));
    final field = find.byKey(const ValueKey('meal-name-field-0'));
    await tester.enterText(field, 'Uncommitted');
    scope.read(owners.notifier).use(second);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'Breakfast');
    expect(second.values, isEmpty);
    expect(first.values['diary.mealName.0'], 'Morning');
  });

  test('macro grams derive only from a complete valid personal goal', () {
    final grams = deriveMacroGrams(const ['2000', '50', '25', '25']);
    expect(grams, isNotNull);
    expect(grams![0], 250);
    expect(grams[1], 125);
    expect(grams[2], closeTo(55.555, 0.001));
    expect(deriveMacroGrams(const [null, '50', '25', '25']), isNull);
    expect(deriveMacroGrams(const ['2000', '50', '25', '20']), isNull);
    expect(deriveMacroGrams(const ['NaN', '50', '25', '25']), isNull);
  });

  test('stored nutrition goals reject every corrupt domain', () {
    expect(validStoredNutritionGoal('goal.calories', '', '2000'), isTrue);
    expect(validStoredNutritionGoal('goal.calories', '', 'NaN'), isFalse);
    expect(validStoredNutritionGoal('goal.calories', '', '-5'), isFalse);
    expect(validStoredNutritionGoal('goal.carbsPercent', '%', '150'), isFalse);
    expect(validStoredNutritionGoal('goal.sodium', 'mg', '1000001'), isFalse);
    expect(validStoredNutritionGoal('goal.fiber', 'g', '1000001'), isFalse);
  });
}

Future<void> _pumpMealNames(
  WidgetTester tester,
  ProviderContainer scope,
  Locale locale,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const ReferenceMealNamesPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _MealNameOwner extends Notifier<PreferencesRepository> {
  _MealNameOwner(this.initial);

  final PreferencesRepository initial;

  @override
  PreferencesRepository build() => initial;

  void use(PreferencesRepository repository) => state = repository;
}

class _MemoryMealPreferences implements PreferencesRepository {
  _MemoryMealPreferences(Map<String, String> initial)
    : values = Map.of(initial);

  final Map<String, String> values;

  @override
  Future<String?> get(String key) async => values[key];

  @override
  Future<bool> mutateIfUnchanged({
    required Map<String, String?> expected,
    Map<String, String> set = const {},
    Iterable<String> remove = const [],
    bool Function()? isCurrent,
  }) async {
    if (isCurrent?.call() == false) throw StateError('owner changed');
    for (final entry in expected.entries) {
      if (values[entry.key] != entry.value) return false;
    }
    for (final key in remove) {
      values.remove(key);
    }
    values.addAll(set);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
