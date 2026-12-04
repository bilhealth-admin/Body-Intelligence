import 'dart:convert';

enum MealPlanDiet { balanced, vegetarian, highProtein }

enum MealPlanBudget { value, standard }

class MealPlanPreferences {
  const MealPlanPreferences({
    this.diet = MealPlanDiet.balanced,
    this.budget = MealPlanBudget.standard,
    this.maxMinutes = 30,
    this.servings = 2,
  });

  final MealPlanDiet diet;
  final MealPlanBudget budget;
  final int maxMinutes;
  final int servings;

  Map<String, Object> toJson() => {
    'diet': diet.name,
    'budget': budget.name,
    'maxMinutes': maxMinutes,
    'servings': servings,
  };

  factory MealPlanPreferences.fromJson(Map<String, dynamic> json) {
    return MealPlanPreferences(
      diet: MealPlanDiet.values.firstWhere(
        (value) => value.name == json['diet'],
        orElse: () => MealPlanDiet.balanced,
      ),
      budget: MealPlanBudget.values.firstWhere(
        (value) => value.name == json['budget'],
        orElse: () => MealPlanBudget.standard,
      ),
      maxMinutes: (json['maxMinutes'] as num?)?.toInt().clamp(10, 60) ?? 30,
      servings: (json['servings'] as num?)?.toInt().clamp(1, 8) ?? 2,
    );
  }
}

class PlannerRecipe {
  const PlannerRecipe({
    required this.id,
    required this.title,
    required this.meal,
    required this.minutes,
    required this.cost,
    required this.vegetarian,
    required this.highProtein,
    required this.ingredients,
    this.dietTags = const <String>{},
    this.allergens = const <String>{},
  });

  final String id;
  final String title;
  final String meal;
  final int minutes;
  final MealPlanBudget cost;
  final bool vegetarian;
  final bool highProtein;
  final Map<String, double> ingredients;
  final Set<String> dietTags;
  final Set<String> allergens;
}

class PlannedMeal {
  const PlannedMeal({
    required this.day,
    required this.recipeId,
    this.releaseFingerprint,
  });
  final int day;
  final String recipeId;
  final String? releaseFingerprint;
  Map<String, Object> toJson() => {
    'day': day,
    'recipeId': recipeId,
    'releaseFingerprint': ?releaseFingerprint,
  };
  factory PlannedMeal.fromJson(Map<String, dynamic> json) => PlannedMeal(
    day: (json['day'] as num).toInt(),
    recipeId: json['recipeId'] as String,
    releaseFingerprint: json['releaseFingerprint'] as String?,
  );
}

final class MealPlanSchedule {
  MealPlanSchedule({
    required DateTime start,
    required DateTime end,
    required Set<int> selectedDays,
  }) : start = DateTime(start.year, start.month, start.day),
       end = DateTime(end.year, end.month, end.day),
       selectedDays = Set.unmodifiable(selectedDays) {
    if (duration < 1 ||
        duration > maxDays ||
        this.selectedDays.isEmpty ||
        this.selectedDays.any((day) => day < 0 || day >= duration)) {
      throw ArgumentError('Invalid meal plan dates');
    }
  }

  static const maxDays = 31;
  final DateTime start;
  final DateTime end;
  final Set<int> selectedDays;

  int get duration => _civilOffset(start, end) + 1;

  List<int> get orderedDays => selectedDays.toList()..sort();

  Map<String, Object> toJson() => {
    'end': end.toIso8601String(),
    'days': orderedDays,
  };

  factory MealPlanSchedule.fromJson(
    DateTime start,
    Map<String, dynamic> json,
  ) => MealPlanSchedule(
    start: start,
    end: DateTime.parse(json['end'] as String),
    selectedDays: (json['days'] as List).cast<int>().toSet(),
  );
}

int _civilOffset(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

class WeeklyMealPlan {
  const WeeklyMealPlan({
    required this.createdAt,
    required this.meals,
    this.schedule,
  });
  final DateTime createdAt;
  final List<PlannedMeal> meals;
  final MealPlanSchedule? schedule;

  DateTime dateFor(PlannedMeal meal) =>
      DateTime(createdAt.year, createdAt.month, createdAt.day + meal.day);

  int offsetFor(DateTime date) => _civilOffset(createdAt, date);

  String encode() => jsonEncode({
    'createdAt': createdAt.toIso8601String(),
    'meals': meals.map((meal) => meal.toJson()).toList(),
    if (schedule != null) 'schedule': schedule!.toJson(),
  });

  factory WeeklyMealPlan.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final start = DateTime.parse(json['createdAt'] as String);
    return WeeklyMealPlan(
      createdAt: start,
      meals: (json['meals'] as List)
          .cast<Map<String, dynamic>>()
          .map(PlannedMeal.fromJson)
          .toList(growable: false),
      schedule: json['schedule'] is Map<String, dynamic>
          ? MealPlanSchedule.fromJson(
              start,
              json['schedule'] as Map<String, dynamic>,
            )
          : null,
    );
  }
}
