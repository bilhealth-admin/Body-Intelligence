/// BIL's serving-level diary hints. The inputs belong to one saved item.
enum SavedServingNutritionBadge {
  highProtein,
  lowSaturatedFat;

  static SavedServingNutritionBadge? choose({
    required double? calories,
    required double? protein,
    required double? saturatedFat,
    required double? fat,
  }) {
    if (calories == null || !calories.isFinite || calories <= 0) return null;
    // At least 10 g and 20% of serving energy. Protein takes precedence.
    if (protein != null && protein.isFinite && protein >= 10) {
      final proteinEnergy = protein * 4;
      if (proteinEnergy <= calories && proteinEnergy >= calories * .20) {
        return highProtein;
      }
    }
    // Measured zero qualifies. Missing saturated fat and contradictory
    // measurements stay unclassified.
    if (saturatedFat != null &&
        saturatedFat.isFinite &&
        saturatedFat >= 0 &&
        saturatedFat <= 1 &&
        saturatedFat * 9 <= calories * .10 &&
        (fat == null || (fat.isFinite && saturatedFat <= fat))) {
      return lowSaturatedFat;
    }
    return null;
  }
}
