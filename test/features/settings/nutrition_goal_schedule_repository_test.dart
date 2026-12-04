import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/diary_meal_slots_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;
  late NutritionGoalScheduleRepository repository;

  const weekday = NutritionGoalTarget(
    calories: 2200,
    carbsPercent: 45,
    proteinPercent: 30,
    fatPercent: 25,
  );
  const breakfast = NutritionGoalTarget(
    calories: 500,
    carbsPercent: 40,
    proteinPercent: 35,
    fatPercent: 25,
  );

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    repository = NutritionGoalScheduleRepository(
      PreferencesRepository(database),
    );
  });

  tearDown(() => database.close());

  test('persists and resolves weekday and meal targets', () async {
    await repository.saveDay(DateTime.monday, weekday);
    await repository.saveMeal('breakfast', breakfast);

    final value = await repository.read();
    expect(value.targetFor(DateTime(2026, 8, 10))?.calories, 2200);
    expect(value.mealTargets['breakfast']?.proteinPercent, 35);
  });

  test('concurrent day and meal saves retain both updates', () async {
    await Future.wait([
      repository.saveDay(DateTime.monday, weekday),
      repository.saveMeal('breakfast', breakfast),
    ]);

    final value = await repository.read();
    expect(value.dayTargets[DateTime.monday]?.calories, 2200);
    expect(value.mealTargets['breakfast']?.calories, 500);
  });

  test('removes overrides and rejects invalid macro totals', () async {
    await repository.saveDay(DateTime.monday, weekday);
    await repository.saveDay(DateTime.monday, null);
    expect((await repository.read()).dayTargets, isEmpty);

    const invalid = NutritionGoalTarget(
      calories: 2000,
      carbsPercent: 50,
      proteinPercent: 50,
      fatPercent: 20,
    );
    expect(() => repository.saveMeal('lunch', invalid), throwsArgumentError);
  });

  test('corrupt storage safely decodes as an empty schedule', () {
    expect(NutritionGoalSchedule.decode('{bad').dayTargets, isEmpty);
    expect(NutritionGoalSchedule.decode('[]').mealTargets, isEmpty);
  });

  test(
    'local custom targets use effective days and retain archived history',
    () async {
      final preferences = PreferencesRepository(database);
      final slots = DiaryMealSlotsRepository(preferences);
      await slots.add('After training', isCurrent: () => true);
      final id = (await slots.get()).last.id;
      await repository.saveDay(DateTime.monday, weekday);
      await repository.saveMeal('breakfast', breakfast);
      final legacy = await preferences.get(nutritionGoalSchedulePreferenceKey);
      var entitled = true;
      final custom = NutritionGoalScheduleRepository(
        preferences,
        canEditCustomMealTargets: () => entitled,
      );
      final first = DateTime(2026, 12, 3);
      final later = DateTime(2026, 12, 9);
      final retired = DateTime(2026, 12, 12);
      await custom.saveCustomMeal(id, first, breakfast, isCurrent: () => true);
      await custom.saveCustomMeal(id, later, weekday, isCurrent: () => true);
      await custom.saveCustomMeal(id, retired, null, isCurrent: () => true);
      await slots.rename(id, 'Recovery', isCurrent: () => true);
      await slots.move(id, -1, isCurrent: () => true);
      final reopened = NutritionGoalScheduleRepository(preferences);
      final timeline = await reopened.watch().first;
      expect(timeline.mealTargetFor(id, DateTime(2026, 12, 2)), isNull);
      expect(timeline.mealTargetFor(id, DateTime(2026, 12, 8))?.calories, 500);
      expect(timeline.mealTargetFor(id, later)?.calories, 2200);
      expect(timeline.mealTargetFor(id, retired), isNull);
      expect(timeline.mealTargetFor('breakfast', retired)?.calories, 500);
      expect(await preferences.get(nutritionGoalSchedulePreferenceKey), legacy);
      expect(timeline.toJson().toString(), isNot(contains(id)));

      entitled = false;
      await expectLater(
        custom.saveCustomMeal(id, later, null, isCurrent: () => true),
        throwsStateError,
      );
      entitled = true;
      await expectLater(
        custom.saveCustomMeal(id, later, null, isCurrent: () => false),
        throwsStateError,
      );
      await slots.setArchived(id, true, isCurrent: () => true);
      await expectLater(
        custom.saveCustomMeal(id, later, null, isCurrent: () => true),
        throwsStateError,
      );
      expect((await reopened.read()).mealTargetFor(id, later)?.calories, 2200);

      final other = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'different-custom-goal-owner',
      );
      addTearDown(other.close);
      final otherGoals = NutritionGoalScheduleRepository(
        PreferencesRepository(other),
        canEditCustomMealTargets: () => true,
      );
      await expectLater(
        otherGoals.saveCustomMeal(id, first, breakfast, isCurrent: () => true),
        throwsStateError,
      );
      expect((await otherGoals.read()).mealTargetFor(id, later), isNull);
    },
  );

  test('fromGrams derives percentages only when energy agrees', () {
    final target = NutritionGoalTarget.fromGrams(
      calories: 950,
      carbsGrams: 71.25,
      proteinGrams: 95,
      fatGrams: 31.6666667,
    );
    expect(target.carbsPercent, closeTo(30, .0001));
    expect(target.proteinPercent, closeTo(40, .0001));
    expect(target.fatPercent, closeTo(30, .0001));

    expect(
      () => NutritionGoalTarget.fromGrams(
        calories: 950,
        carbsGrams: 71.25,
        proteinGrams: 95,
        fatGrams: 20,
      ),
      throwsArgumentError,
    );
  });
}
