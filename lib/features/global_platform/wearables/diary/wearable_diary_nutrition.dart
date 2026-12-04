import '../../../../data/repositories/daily_log_repository.dart';
import '../../../commerce/domain/commerce_plan.dart';
import '../../../commerce/domain/subscription_lifecycle.dart';
import '../../../commerce/domain/subscription_state.dart';
import '../../../daily_log/domain/diary_day_policy.dart';
import '../../../daily_log/domain/diary_nutrition_display.dart';

Map<String, Object>? wearableNutritionSnapshot({
  required DateTime now,
  required DiaryDayAssignment day,
  required AuthoritativeDailyLedger ledger,
  required double? calorieGoal,
  required SubscriptionState? subscription,
}) {
  final term = subscription == null
      ? null
      : verifiedSubscriptionPeriodAt(subscription, now);
  final cutoff = term == null ? null : verifiedSubscriptionPriorBoundary(term);
  final showMacros =
      term != null &&
      term.authority == EntitlementAuthority.verifiedServer &&
      term.plan != CommercePlan.free &&
      term.lifecycle.mayGrantPaidAccess &&
      !(term.startedAt?.isAfter(now) ?? false) &&
      cutoff != null &&
      cutoff.isAfter(now);
  final nutrition = projectDiaryNutrition(
    ledger: ledger,
    isDiaryEmpty: !ledger.hasMealEntries,
    calorieGoal: calorieGoal,
    showMacros: showMacros,
  );
  final values = <String, Object>{
    'remainingKcal': ?nutrition.remainingKcal,
    'carbsGrams': ?nutrition.carbsGrams,
    'proteinGrams': ?nutrition.proteinGrams,
    'fatGrams': ?nutrition.fatGrams,
  };
  if (values.isEmpty) return null;

  var expires = now.add(const Duration(minutes: 2));
  if (day.nextBoundaryInstant.isBefore(expires)) {
    expires = day.nextBoundaryInstant;
  }
  if (showMacros && cutoff.isBefore(expires)) expires = cutoff;
  if (!expires.isAfter(now)) return null;
  return {'expiresAtMs': expires.millisecondsSinceEpoch, ...values};
}
