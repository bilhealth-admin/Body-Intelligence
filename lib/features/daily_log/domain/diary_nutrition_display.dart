import '../../../data/repositories/daily_log_repository.dart';

typedef DiaryNutritionDisplay = ({
  int? remainingKcal,
  double? carbsGrams,
  double? proteinGrams,
  double? fatGrams,
});

DiaryNutritionDisplay projectDiaryNutrition({
  required AuthoritativeDailyLedger ledger,
  required bool isDiaryEmpty,
  required double? calorieGoal,
  required bool showMacros,
}) {
  final emptyAndOpen = isDiaryEmpty && ledger.state != DayLifecycleState.closed;
  double? known(double? value) {
    if (value == null) return emptyAndOpen ? 0 : null;
    return value.isFinite && value >= 0 ? value : null;
  }

  final consumed = known(ledger.calories);
  final remaining = calorieGoal == null || consumed == null
      ? null
      : calorieGoal - consumed;
  return (
    remainingKcal: remaining != null && remaining.abs() <= 2147483647
        ? remaining.round()
        : null,
    carbsGrams: showMacros ? known(ledger.carbohydrates) : null,
    proteinGrams: showMacros ? known(ledger.protein) : null,
    fatGrams: showMacros ? known(ledger.fat) : null,
  );
}
