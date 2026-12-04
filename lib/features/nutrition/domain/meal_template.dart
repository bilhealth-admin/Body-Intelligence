class MealTemplate {
  final String id;
  final String name;
  final String mealType;
  final List<MealTemplateItem> items;
  final DateTime createdAt;
  final String? sourceMealUuid;
  final String? ownerKey;

  const MealTemplate({
    required this.id,
    required this.name,
    required this.mealType,
    required this.items,
    required this.createdAt,
    this.sourceMealUuid,
    this.ownerKey,
  });

  double get totalCalories =>
      items.fold(0, (total, item) => total + item.calories);

  bool get isEmpty => items.isEmpty;
}

class MealTemplateItem {
  final int foodId;
  final double quantityGrams;
  final int position;
  final double calories;
  final double protein;
  final double carbohydrates;
  final double fat;
  final double fiber;
  final double sodium;
  final double potassium;
  final double calcium;
  final double magnesium;
  final double phosphorus;
  final double sugar;
  final int nutrientEvidenceMask;
  final String? foodEvidenceJson;
  final String? printedLabelNutritionJson;
  final String foodSourceSnapshot;
  final bool foodVerifiedSnapshot;
  final double servingSizeSnapshot;
  final String servingUnitSnapshot;

  const MealTemplateItem({
    required this.foodId,
    required this.quantityGrams,
    required this.position,
    required this.calories,
    required this.protein,
    required this.carbohydrates,
    required this.fat,
    required this.fiber,
    required this.sodium,
    required this.potassium,
    required this.calcium,
    required this.magnesium,
    this.phosphorus = 0,
    required this.sugar,
    required this.nutrientEvidenceMask,
    this.foodEvidenceJson,
    this.printedLabelNutritionJson,
    this.foodSourceSnapshot = 'local',
    this.foodVerifiedSnapshot = false,
    this.servingSizeSnapshot = 100,
    this.servingUnitSnapshot = 'g',
  });
}
