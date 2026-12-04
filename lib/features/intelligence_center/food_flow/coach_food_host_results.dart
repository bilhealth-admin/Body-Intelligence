part of 'coach_food_host.dart';

enum CoachFoodDraftKind { logFoods, replaceMealItem }

sealed class CoachFoodHostResult {
  const CoachFoodHostResult();
}

final class CoachFoodHostIgnored extends CoachFoodHostResult {
  const CoachFoodHostIgnored();
}

final class CoachFoodHostClarification extends CoachFoodHostResult {
  const CoachFoodHostClarification(this.code, this.message);
  final String code;
  final String message;
}

final class CoachFoodPersonalRuleSaved extends CoachFoodHostResult {
  const CoachFoodPersonalRuleSaved(this.rule);
  final CoachPersonalFoodRule rule;
}

final class CoachFoodPersonalRecipeRuleSaved extends CoachFoodHostResult {
  const CoachFoodPersonalRecipeRuleSaved(this.rule);
  final CoachPersonalRecipeRule rule;
}

/// A fully frozen app-owned write proposal. The shared Coach host only maps
/// this value to IntelligenceAction and presentation. It must not re-resolve
/// food identity or quantity after the review is shown.
final class CoachFoodActionDraft extends CoachFoodHostResult {
  const CoachFoodActionDraft({
    required this.kind,
    required this.operationId,
    required this.day,
    required this.mealType,
    required this.payload,
    required this.review,
    this.diaryDay,
  });

  final CoachFoodDraftKind kind;
  final String operationId;
  final DateTime day;
  final String mealType;
  final Map<String, Object?> payload;
  final CoachFoodReview review;
  final DiaryDayAssignment? diaryDay;
}
