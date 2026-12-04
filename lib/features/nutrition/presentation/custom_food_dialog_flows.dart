part of 'custom_food_dialog.dart';

Future<PrintedNutritionLabelDraft?> _choosePrintedLabelColumn(
  BuildContext context,
  PrintedNutritionLabelDraft draft,
  MealVisionReviewLifetime? lifetime,
) async {
  final columns = draft.selectableColumns.toList();
  if (columns.isEmpty) return draft;
  return showDialog<PrintedNutritionLabelDraft>(
    context: context,
    builder: (dialog) {
      String text(String en, String ar) => nutritionText(dialog, en, ar);
      return guardMealVisionReview(
        lifetime: lifetime,
        child: BilPearlMaterialAlertDialog(
          scrollable: true,
          title: Text(text('Choose a label column', 'اختر عمودًا من الملصق')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final column in columns)
                ListTile(
                  title: Text(column.heading),
                  subtitle: Text(
                    '${text('Image', 'الصورة')} ${column.imageIndex + 1}',
                  ),
                  onTap: () =>
                      Navigator.of(dialog).pop(draft.selectColumn(column)),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(draft),
              child: Text(text('Enter manually', 'أدخل يدويًا')),
            ),
          ],
        ),
      );
    },
  );
}

Future<Food?> showCreateCustomFoodDialog(
  BuildContext context, {
  required FoodRepository repository,
  required bool Function() isCurrent,
  String? initialBarcode,
  bool lockBarcode = false,
  bool reviewProductLabel = false,
  PrintedNutritionLabelDraft? initialLabelDraft,
  Widget? labelPreview,
  MealVisionReviewLifetime? labelLifetime,
  bool reviewPrintedLabelNutrition = false,
}) async {
  bool current() => context.mounted && isCurrent();
  if (!current()) return null;

  final draft = initialLabelDraft;
  final labelDraft = draft != null &&
          draft.selectedColumn == null &&
          draft.hasMultipleColumns
      ? await _choosePrintedLabelColumn(context, draft, labelLifetime)
      : draft;
  if (!context.mounted || !isCurrent() || (draft != null && labelDraft == null)) {
    return null;
  }

  int? createdId;
  final accepted = await showDialog<_FoodDraft>(
    context: context,
    barrierDismissible: false,
    builder: (_) => guardMealVisionReview(
      lifetime: labelLifetime,
      child: _CustomFoodDialog(
        initialBarcode: initialBarcode,
        reviewProductLabel:
            reviewProductLabel ||
            initialBarcode != null ||
            initialLabelDraft != null ||
            reviewPrintedLabelNutrition,
        reviewPrintedLabelNutrition: reviewPrintedLabelNutrition,
        initialLabelDraft: labelDraft,
        labelPreview: labelPreview,
        lockBarcode: lockBarcode,
        onSave: (draft) async {
          if (!current()) throw StateError('Food edit owner changed.');
          createdId = await repository.addFood(
            name: draft.name,
            arabicName: draft.arabicName,
            barcode: lockBarcode ? initialBarcode : draft.barcode,
            category: 'custom',
            servingSize: draft.servingSize,
            servingUnit: draft.servingUnit,
            calories: draft.calories,
            protein: draft.protein,
            carbs: draft.carbs,
            fats: draft.fats,
            caloriesKnown: draft.caloriesKnown,
            proteinKnown: draft.proteinKnown,
            carbsKnown: draft.carbsKnown,
            fatsKnown: draft.fatsKnown,
            fiber: draft.fiber,
            sodium: draft.sodium,
            potassium: draft.potassium,
            calcium: draft.calcium,
            magnesium: draft.magnesium,
            sugar: draft.sugar,
            source: draft.source,
            phosphorus: draft.phosphorus,
            iron: draft.iron,
            vitaminC: draft.vitaminC,
            additionalNutrients: draft.additionalNutrients,
            printedLabelNutrition: draft.printedLabelNutrition,
            isCurrent: current,
          );
          if (!current()) throw StateError('Food edit owner changed.');
        },
      ),
    ),
  );
  final id = createdId;
  if (accepted == null || id == null || !current()) return null;
  try {
    final food = await repository.findActiveFoodById(id);
    return current() ? food : null;
  } on Object {
    if (!current()) return null;
    rethrow;
  }
}

Future<bool> showEditCustomFoodDialog(
  BuildContext context, {
  required FoodRepository repository,
  required Food food,
  required bool Function() isCurrent,
  ConfirmedPrintedLabelNutrition? initialPrintedLabelNutrition,
  bool reviewPrintedLabelNutrition = false,
}) async {
  bool current() => context.mounted && isCurrent();
  if (!current()) return false;
  final printedLabelNutrition =
      initialPrintedLabelNutrition ??
      StoredPrintedLabelNutrition.readFood(food);

  final draft = await showDialog<_FoodDraft>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CustomFoodDialog(
      food: food,
      reviewProductLabel:
          printedLabelNutrition != null || reviewPrintedLabelNutrition,
      initialPrintedLabelNutrition: printedLabelNutrition,
      reviewPrintedLabelNutrition: reviewPrintedLabelNutrition,
      onSave: (draft) async {
        if (!current()) throw StateError('Food edit owner changed.');
        await repository.updateCustomFood(
          id: food.id,
          name: draft.name,
          arabicName: draft.arabicName,
          barcode: draft.barcode,
          category: 'custom',
          servingSize: draft.servingSize,
          servingUnit: draft.servingUnit,
          calories: draft.calories,
          protein: draft.protein,
          carbs: draft.carbs,
          fats: draft.fats,
          caloriesKnown: draft.caloriesKnown,
          proteinKnown: draft.proteinKnown,
          carbsKnown: draft.carbsKnown,
          fatsKnown: draft.fatsKnown,
          fiber: draft.fiber,
          sodium: draft.sodium,
          potassium: draft.potassium,
          calcium: draft.calcium,
          magnesium: draft.magnesium,
          sugar: draft.sugar,
          source: draft.source,
          phosphorus: draft.phosphorus,
          iron: draft.iron,
          vitaminC: draft.vitaminC,
          additionalNutrients: draft.additionalNutrients,
          printedLabelNutrition: draft.reviewedPrintedLabelNutrition
              ? Value(draft.printedLabelNutrition)
              : const Value.absent(),
          isCurrent: current,
        );
        if (!current()) throw StateError('Food edit owner changed.');
      },
    ),
  );
  return draft != null && current();
}

class _FoodDraft {
  const _FoodDraft({
    this.printedLabelNutrition,
    this.reviewedPrintedLabelNutrition = false,
    required this.name,
    required this.arabicName,
    required this.barcode,
    required this.servingSize,
    required this.servingUnit,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
    required this.fiber,
    required this.sodium,
    required this.potassium,
    required this.calcium,
    required this.magnesium,
    required this.sugar,
    required this.caloriesKnown,
    required this.proteinKnown,
    required this.carbsKnown,
    required this.fatsKnown,
    required this.source,
    required this.phosphorus,
    required this.iron,
    required this.vitaminC,
    required this.additionalNutrients,
  });
  final String name;
  final ConfirmedPrintedLabelNutrition? printedLabelNutrition;
  final bool reviewedPrintedLabelNutrition;
  final String? arabicName;
  final String? barcode;
  final double servingSize;
  final String servingUnit;
  final double calories;
  final double protein;
  final double carbs;
  final double fats;
  final double? fiber;
  final double? sodium;
  final double? potassium;
  final double? calcium;
  final double? magnesium;
  final double? sugar;
  final String source;
  final double? phosphorus, iron, vitaminC;
  final Map<FoodNutrient, double?> additionalNutrients;
  final bool caloriesKnown;
  final bool proteinKnown;
  final bool carbsKnown;
  final bool fatsKnown;
}
