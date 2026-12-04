/// Estimates the fraction of energy supplied by each of three macronutrients.
({double carbs, double fat, double protein})? macroEnergyShares({
  required double? carbs,
  required double? fat,
  required double? protein,
}) {
  if (carbs == null ||
      fat == null ||
      protein == null ||
      carbs < 0 ||
      fat < 0 ||
      protein < 0) {
    return null;
  }
  final carbEnergy = carbs * 4;
  final fatEnergy = fat * 9;
  final proteinEnergy = protein * 4;
  final total = carbEnergy + fatEnergy + proteinEnergy;
  if (!total.isFinite || total <= 0) return null;
  return (
    carbs: carbEnergy / total,
    fat: fatEnergy / total,
    protein: proteinEnergy / total,
  );
}
