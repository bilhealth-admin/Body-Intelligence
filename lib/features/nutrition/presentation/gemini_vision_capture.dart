import 'package:flutter/material.dart';
import '../../../data/database/app_database.dart';
import '../../../data/repositories/meal_repository.dart';
import '../domain/gemini_vision_estimate.dart';
import '../services/meal_image_gateway_contract.dart';
import '../services/meal_vision_estimate_visit.dart';
import 'gemini_vision_estimate_review.dart';
import 'gemini_vision_copy.dart';
import 'meal_vision_premium_review.dart';

export '../domain/gemini_vision_estimate.dart';
export '../services/meal_vision_estimate_visit.dart';
export 'gemini_vision_estimate_review.dart';
export 'gemini_vision_copy.dart';
export 'meal_vision_estimate_consent.dart';

/// Used by the two diary contexts. The visible Save action is the only entry
/// to this owner-bound transaction; schema2 never queries a food catalog.
Future<bool> reviewGeminiVisionForDiary(
  BuildContext context, {
  required MealImageAnalysis analysis,
  required MealVisionEstimateVisit visit,
  required DateTime day,
  required String mealType,
  DateTime? occurredAt,
  String? imagePath,
  Future<bool> Function()? beforeSave,
  void Function(
    List<ReviewedGeminiVisionEstimate> items,
    List<MealItem> committedRows,
  )?
  onSaved,
}) async {
  if (!visit.current || !context.mounted) return false;
  final repository = MealRepository(visit.database);
  int? committedMealId;
  List<ReviewedGeminiVisionEstimate>? committedItems;
  await showGeminiVisionEstimateReview(
    context,
    analysis: analysis,
    isCurrent: () => visit.current,
    lifetime: visit.lifetime,
    imagePath: imagePath,
    savesToDiary: true,
    destinationLabel:
        '${geminiVisionText(context, switch (mealType) {
          'breakfast' => 'Breakfast',
          'lunch' => 'Lunch',
          'dinner' => 'Dinner',
          _ => 'Snack',
        })} · ${MaterialLocalizations.of(context).formatMediumDate(day)}',
    onConfirm: (items) async {
      if (!visit.current) return const MealVisionReviewDecision.retired();
      if (beforeSave != null && !await beforeSave()) {
        return const MealVisionReviewDecision.cancelled();
      }
      if (!visit.current) return const MealVisionReviewDecision.retired();
      committedMealId = await repository.addGeminiVisionMealAtomically(
        date: day,
        occurredAt: occurredAt,
        mealType: mealType,
        ownerId: visit.ownerId,
        requestId: analysis.requestId,
        items: items,
        isCurrentOwner: () => visit.current,
      );
      if (!visit.current) return const MealVisionReviewDecision.retired();
      committedItems = List<ReviewedGeminiVisionEstimate>.unmodifiable(items);
      return const MealVisionReviewDecision.accepted();
    },
  );
  final mealId = committedMealId;
  final items = committedItems;
  if (mealId == null || items == null || !visit.current) return false;
  if (onSaved != null) {
    var rows = const <MealItem>[];
    try {
      rows = await repository.getMealItems(mealId);
    } on Object {
      // A read-back problem cannot make the committed meal a failure.
    }
    if (visit.current) {
      try {
        onSaved(items, rows);
      } on Object {
        // A receipt is presentation-only; it cannot change a committed meal.
      }
    }
  }
  return visit.current;
}
