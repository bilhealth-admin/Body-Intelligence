import 'dart:convert';

import '../../features/daily_log/domain/diary_meal_slot.dart';
import '../database/date_keys.dart';
import 'diary_meal_slots_repository.dart';
import 'preferences_repository.dart';

const nutritionGoalSchedulePreferenceKey = 'goals.nutritionSchedule.v1';
const customMealTargetsPreferenceKey = 'diary.customMealTargets.v1';

const defaultNutritionGoalPreferenceKeys = <String>[
  'goal.calories',
  'goal.carbsPercent',
  'goal.proteinPercent',
  'goal.fatPercent',
  'goal.carbsGrams',
  'goal.proteinGrams',
  'goal.fatGrams',
];

class NutritionGoalTarget {
  const NutritionGoalTarget({
    required this.calories,
    required this.carbsPercent,
    required this.proteinPercent,
    required this.fatPercent,
  });

  final double calories;
  final double carbsPercent;
  final double proteinPercent;
  final double fatPercent;

  /// Builds a target from the units shown to users in the schedule editor.
  /// Macro energy must agree with [calories] so the stored target cannot drift
  /// between the schedule, dashboard, and meal rows.
  factory NutritionGoalTarget.fromGrams({
    required double calories,
    required double carbsGrams,
    required double proteinGrams,
    required double fatGrams,
  }) {
    final values = [calories, carbsGrams, proteinGrams, fatGrams];
    if (!values.every((value) => value.isFinite && value >= 0) ||
        calories <= 0) {
      throw ArgumentError('Calories and macro grams must be valid.');
    }
    final macroCalories = carbsGrams * 4 + proteinGrams * 4 + fatGrams * 9;
    if (macroCalories <= 0 || (macroCalories - calories).abs() > 0.5) {
      throw ArgumentError(
        'Macro grams must provide the selected calorie goal.',
      );
    }
    return NutritionGoalTarget(
      calories: calories,
      carbsPercent: carbsGrams * 4 / calories * 100,
      proteinPercent: proteinGrams * 4 / calories * 100,
      fatPercent: fatGrams * 9 / calories * 100,
    );
  }

  double get carbsGrams => calories * carbsPercent / 400;
  double get proteinGrams => calories * proteinPercent / 400;
  double get fatGrams => calories * fatPercent / 900;

  Map<String, Object> toJson() => {
    'calories': calories,
    'carbsPercent': carbsPercent,
    'proteinPercent': proteinPercent,
    'fatPercent': fatPercent,
    'carbsGrams': carbsGrams,
    'proteinGrams': proteinGrams,
    'fatGrams': fatGrams,
  };

  static NutritionGoalTarget? fromJson(Object? value) {
    if (value is! Map) return null;
    double? number(String key) {
      final raw = value[key];
      if (raw is num) return raw.toDouble();
      if (raw is String) return double.tryParse(raw.trim());
      return null;
    }

    final calories = number('calories') ?? 0;
    final carbsGrams = number('carbsGrams');
    final proteinGrams = number('proteinGrams');
    final fatGrams = number('fatGrams');
    if (carbsGrams != null && proteinGrams != null && fatGrams != null) {
      try {
        final target = NutritionGoalTarget.fromGrams(
          calories: calories,
          carbsGrams: carbsGrams,
          proteinGrams: proteinGrams,
          fatGrams: fatGrams,
        );
        if (target.isValid) return target;
      } on ArgumentError {
        // Fall through to the legacy percentage representation.
      }
    }
    final target = NutritionGoalTarget(
      calories: calories,
      carbsPercent: number('carbsPercent') ?? 0,
      proteinPercent: number('proteinPercent') ?? 0,
      fatPercent: number('fatPercent') ?? 0,
    );
    return target.isValid ? target : null;
  }

  bool get isValid =>
      calories.isFinite &&
      calories > 0 &&
      carbsPercent.isFinite &&
      proteinPercent.isFinite &&
      fatPercent.isFinite &&
      carbsPercent >= 0 &&
      proteinPercent >= 0 &&
      fatPercent >= 0 &&
      (carbsPercent + proteinPercent + fatPercent - 100).abs() < 0.01;
}

/// Rebuilds the user's default target from the atomic preference snapshot.
///
/// Gram values are authoritative when all three are present and agree with
/// calories. Older installs that only persisted percentages remain supported.
NutritionGoalTarget? defaultNutritionGoalTargetFromPreferences(
  Map<String, String?> values,
) {
  double? number(String key) {
    final parsed = double.tryParse(values[key]?.trim() ?? '');
    return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
  }

  final calories = number('goal.calories');
  if (calories == null || calories <= 0) return null;

  final carbsGrams = number('goal.carbsGrams');
  final proteinGrams = number('goal.proteinGrams');
  final fatGrams = number('goal.fatGrams');
  if (carbsGrams != null && proteinGrams != null && fatGrams != null) {
    try {
      return NutritionGoalTarget.fromGrams(
        calories: calories,
        carbsGrams: carbsGrams,
        proteinGrams: proteinGrams,
        fatGrams: fatGrams,
      );
    } on ArgumentError {
      // A stale or partially migrated gram snapshot must not hide a valid
      // legacy percentage target below.
    }
  }

  final target = NutritionGoalTarget(
    calories: calories,
    carbsPercent: number('goal.carbsPercent') ?? double.nan,
    proteinPercent: number('goal.proteinPercent') ?? double.nan,
    fatPercent: number('goal.fatPercent') ?? double.nan,
  );
  return target.isValid ? target : null;
}

class NutritionGoalSchedule {
  const NutritionGoalSchedule({
    this.dayTargets = const {},
    this.mealTargets = const {},
    this.customMealTargets = const {},
  });

  final Map<int, NutritionGoalTarget> dayTargets;
  final Map<String, NutritionGoalTarget> mealTargets;
  final Map<String, Map<String, NutritionGoalTarget?>> customMealTargets;

  /// Resolves a weekly target for the caller's local civil day.
  ///
  /// Callers intentionally pass the local day used by their UI rather than a
  /// UTC instant. This keeps Sunday/Monday and daylight-saving boundaries
  /// deterministic without storing a device time-zone assumption in the
  /// schedule itself.
  NutritionGoalTarget? targetFor(DateTime localDay) =>
      dayTargets[localDay.weekday];

  NutritionGoalTarget? mealTargetFor(String slot, DateTime localDay) {
    if (!isCustomDiaryMealSlotId(slot)) return mealTargets[slot];
    final changes = customMealTargets[slot];
    if (changes == null) return null;
    final selected = dayKeyFor(localDay);
    String? closest;
    NutritionGoalTarget? target;
    for (final entry in changes.entries) {
      if (entry.key.compareTo(selected) <= 0 &&
          (closest == null || entry.key.compareTo(closest) > 0)) {
        closest = entry.key;
        target = entry.value;
      }
    }
    return target;
  }

  Map<String, NutritionGoalTarget> customMealTargetsFor(DateTime localDay) => {
    for (final slot in customMealTargets.keys)
      slot: ?mealTargetFor(slot, localDay),
  };

  Map<String, Object> toJson() => {
    'days': dayTargets.map((key, value) => MapEntry('$key', value.toJson())),
    'meals': mealTargets.map((key, value) => MapEntry(key, value.toJson())),
  };

  static NutritionGoalSchedule decode(String? source) {
    if (source == null || source.trim().isEmpty) {
      return const NutritionGoalSchedule();
    }
    try {
      final root = jsonDecode(source);
      if (root is! Map) return const NutritionGoalSchedule();
      final days = <int, NutritionGoalTarget>{};
      final rawDays = root['days'];
      if (rawDays is Map) {
        for (final entry in rawDays.entries) {
          final day = int.tryParse('${entry.key}');
          final target = NutritionGoalTarget.fromJson(entry.value);
          if (day != null && day >= 1 && day <= 7 && target != null) {
            days[day] = target;
          }
        }
      }
      final meals = <String, NutritionGoalTarget>{};
      final rawMeals = root['meals'];
      if (rawMeals is Map) {
        for (final entry in rawMeals.entries) {
          final key = '${entry.key}';
          final target = NutritionGoalTarget.fromJson(entry.value);
          if (_mealTypes.contains(key) && target != null) meals[key] = target;
        }
      }
      return NutritionGoalSchedule(dayTargets: days, mealTargets: meals);
    } on FormatException {
      return const NutritionGoalSchedule();
    }
  }
}

NutritionGoalTarget? resolveDailyNutritionGoal({
  required NutritionGoalSchedule schedule,
  required DateTime date,
  required NutritionGoalTarget? defaultGoal,
}) => schedule.targetFor(date) ?? defaultGoal;

const _mealTypes = {'breakfast', 'lunch', 'dinner', 'snack'};

class NutritionGoalScheduleRepository {
  NutritionGoalScheduleRepository(
    this._preferences, {
    bool Function()? canEditCustomMealTargets,
  }) : _canEditCustomMealTargets = canEditCustomMealTargets ?? _denyCustomEdit;

  final PreferencesRepository _preferences;
  final bool Function() _canEditCustomMealTargets;

  static bool _denyCustomEdit() => false;

  static const _scheduleKeys = [
    nutritionGoalSchedulePreferenceKey,
    customMealTargetsPreferenceKey,
  ];

  Future<NutritionGoalSchedule> read() async {
    final values = await Future.wait(_scheduleKeys.map(_preferences.get));
    return _readSchedule(values[0], values[1]);
  }

  Stream<NutritionGoalSchedule> watch() => _preferences
      .watchSnapshot(_scheduleKeys)
      .distinct(
        (before, after) =>
            _scheduleKeys.every((key) => before[key] == after[key]),
      )
      .map(
        (snapshot) => _readSchedule(
          snapshot[nutritionGoalSchedulePreferenceKey],
          snapshot[customMealTargetsPreferenceKey],
        ),
      );

  static NutritionGoalSchedule _readSchedule(String? shared, String? local) {
    final schedule = NutritionGoalSchedule.decode(shared);
    try {
      return NutritionGoalSchedule(
        dayTargets: schedule.dayTargets,
        mealTargets: schedule.mealTargets,
        customMealTargets: _decodeCustomMealTargets(local),
      );
    } on FormatException {
      return schedule;
    }
  }

  static Map<String, Map<String, NutritionGoalTarget?>>
  _decodeCustomMealTargets(String? source) {
    if (source == null) return {};
    final raw = jsonDecode(source);
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('Invalid custom meal target schedule.');
    }
    return {
      for (final entry in raw.entries)
        if (isCustomDiaryMealSlotId(entry.key) &&
            entry.value is Map<String, dynamic>)
          entry.key: {
            for (final change in (entry.value as Map<String, dynamic>).entries)
              if (_mealGoalDate(change.key) != null)
                if (change.value == null)
                  change.key: null
                else
                  change.key: ?NutritionGoalTarget.fromJson(change.value),
          },
    };
  }

  static DateTime? _mealGoalDate(String key) {
    if (key.length != 10) return null;
    final value = DateTime.tryParse(key);
    return value != null && value.year >= 1 && dayKeyFor(value) == key
        ? value
        : null;
  }

  /// Local-only custom slots use effective-day changes. Both setting a goal
  /// and explicitly removing it leave earlier diary dates intact.
  Future<void> saveCustomMeal(
    String slot,
    DateTime effectiveDate,
    NutritionGoalTarget? target, {
    required bool Function() isCurrent,
  }) async {
    final day = dayKeyFor(effectiveDate);
    if (!isCustomDiaryMealSlotId(slot) ||
        _mealGoalDate(day) == null ||
        (target != null && !target.isValid)) {
      throw ArgumentError('Invalid custom meal goal.');
    }
    bool permitted() => isCurrent() && _canEditCustomMealTargets();
    if (!permitted()) throw StateError('Custom meal goal is unavailable.');

    final slotPreferences = await DiaryMealSlotsRepository(
      _preferences,
    ).expectedWritableSlotPreferences(slot);
    if (slotPreferences == null || !permitted()) {
      throw StateError('Custom meal slot is unavailable.');
    }
    final previous = await _preferences.get(customMealTargetsPreferenceKey);
    final schedule = _decodeCustomMealTargets(previous);
    final revisions = schedule.putIfAbsent(slot, () => {});
    revisions[day] = target;
    final committed = await _preferences.mutateIfUnchanged(
      expected: {...slotPreferences, customMealTargetsPreferenceKey: previous},
      set: {
        customMealTargetsPreferenceKey: jsonEncode({
          for (final entry in schedule.entries)
            entry.key: {
              for (final change in entry.value.entries)
                change.key: change.value?.toJson(),
            },
        }),
      },
      isCurrent: permitted,
    );
    if (!committed) throw StateError('Custom meal goal changed.');
  }

  Future<void> saveDay(
    int weekday,
    NutritionGoalTarget? target, {
    bool Function()? isCurrent,
  }) async {
    if (weekday < 1 || weekday > 7) throw ArgumentError.value(weekday);
    if (target != null && !target.isValid) throw ArgumentError.value(target);
    await _mutate((current) {
      final days = Map<int, NutritionGoalTarget>.of(current.dayTargets);
      target == null ? days.remove(weekday) : days[weekday] = target;
      return NutritionGoalSchedule(
        dayTargets: days,
        mealTargets: current.mealTargets,
      );
    }, isCurrent: isCurrent);
  }

  Future<void> saveMeal(
    String mealType,
    NutritionGoalTarget? target, {
    bool Function()? isCurrent,
  }) async {
    if (!_mealTypes.contains(mealType)) throw ArgumentError.value(mealType);
    if (target != null && !target.isValid) throw ArgumentError.value(target);
    await _mutate((current) {
      final meals = Map<String, NutritionGoalTarget>.of(current.mealTargets);
      target == null ? meals.remove(mealType) : meals[mealType] = target;
      return NutritionGoalSchedule(
        dayTargets: current.dayTargets,
        mealTargets: meals,
      );
    }, isCurrent: isCurrent);
  }

  Future<void> replaceDayTargets(Map<int, NutritionGoalTarget> targets) async {
    if (targets.keys.any((day) => day < 1 || day > 7) ||
        targets.values.any((target) => !target.isValid)) {
      throw ArgumentError.value(targets);
    }
    await _mutate(
      (current) => NutritionGoalSchedule(
        dayTargets: Map<int, NutritionGoalTarget>.of(targets),
        mealTargets: current.mealTargets,
      ),
    );
  }

  Future<void> _mutate(
    NutritionGoalSchedule Function(NutritionGoalSchedule current) derive, {
    bool Function()? isCurrent,
  }) async {
    await _preferences.update(nutritionGoalSchedulePreferenceKey, (source) {
      final next = derive(NutritionGoalSchedule.decode(source));
      return jsonEncode(next.toJson());
    }, isCurrent: isCurrent);
  }
}
