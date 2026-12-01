import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source =
      [
            'meal_planner_page.dart',
            'meal_planner_copy.dart',
            'meal_planner_persistence.dart',
            'meal_planner_grocery_prep.dart',
          ]
          .map(
            (name) => File(
              'lib/features/meal_planner/presentation/$name',
            ).readAsStringSync(),
          )
          .join('\n');

  test('planner has one durable producer-storage-consumer path', () {
    expect(source, contains("'mealPlanner.preferences.v1'"));
    expect(source, contains("'mealPlanner.week.v1'"));
    expect(source, contains("'mealPlanner.groceryChecks.v1'"));
    expect(source, contains('MealPlanPreferences.fromJson'));
    expect(source, contains('WeeklyMealPlan.decode'));
    expect(source, contains('plan.encode()'));
    expect(source, contains('_engine.groceryList'));
    expect(source, contains('_prep(copy)'));
  });

  test('planner, prep and grocery copy is complete in five locales', () {
    final copy = File(
      'lib/features/meal_planner/presentation/meal_planner_copy.dart',
    ).readAsStringSync();
    for (final locale in const ['en', 'ar', 'fr', 'es', 'tr']) {
      expect(copy, contains("'$locale': {"), reason: locale);
    }
    for (final key in const [
      'week',
      'grocery',
      'prepMode',
      'preferences',
      'shareGrocery',
      'produce',
      'grains',
      'legumes',
      'dairy',
      'meatFish',
      'other',
      'atHome',
      'needed',
      'purchased',
      'markAtHome',
      'markNeeded',
      'diet_balanced',
      'diet_vegetarian',
      'diet_highProtein',
      'estimateNotice',
      'sourceLabel',
      'sourceBody',
      'retry',
      'loadFailed',
      'generateFailed',
      'planChanged',
      'missingRecipe',
    ]) {
      expect(RegExp("'$key':").allMatches(copy).length, 5, reason: key);
    }
  });
}
