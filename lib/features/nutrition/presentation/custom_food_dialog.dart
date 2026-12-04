import 'package:flutter/material.dart';
import 'package:drift/drift.dart' show Value;

import '../../../app/localization/app_localizations.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/food_basis_evidence.dart';
import '../../../data/database/stored_printed_label_nutrition.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/food_repository.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../domain/product_label_basis.dart';
import '../domain/printed_nutrition_label_draft.dart';
import '../domain/confirmed_printed_label_nutrition.dart';
import '../domain/unified_food.dart';
import 'printed_carbohydrate_review_copy.dart';
import 'nutrition_copy.dart';
import 'nutrition_entry_fields.dart';
import 'meal_vision_premium_review.dart'
    show MealVisionReviewLifetime, guardMealVisionReview;

part 'custom_food_locale_copy.dart';
part 'custom_food_dialog_flows.dart';
part 'custom_food_printed_label_fields.dart';

class _CustomFoodDialog extends StatefulWidget {
  const _CustomFoodDialog({
    this.initialBarcode,
    this.food,
    this.onSave,
    this.reviewProductLabel = false,
    this.lockBarcode = false,
    this.initialLabelDraft,
    this.labelPreview,
    this.initialPrintedLabelNutrition,
    this.reviewPrintedLabelNutrition = false,
  });

  final String? initialBarcode;
  final Food? food;
  final Future<void> Function(_FoodDraft draft)? onSave;
  final bool reviewProductLabel;
  final bool lockBarcode;
  final PrintedNutritionLabelDraft? initialLabelDraft;
  final Widget? labelPreview;
  final ConfirmedPrintedLabelNutrition? initialPrintedLabelNutrition;
  final bool reviewPrintedLabelNutrition;

  @override
  State<_CustomFoodDialog> createState() => _CustomFoodDialogState();
}

class _CustomFoodDialogState extends State<_CustomFoodDialog> {
  final formKey = GlobalKey<FormState>();
  final controllers = List.generate(25, (_) => TextEditingController());
  final packageServings = TextEditingController();
  final printedServingWeight = TextEditingController();
  final printedPreparation = TextEditingController();
  final printedNetCarbohydrates = TextEditingController();
  final printedPolyols = TextEditingController();
  final printedMarketDeclaration = TextEditingController();
  PrintedCarbohydrateBasis? printedCarbohydrateBasis;
  String? _initialCarbohydrateText;
  ProductLabelBasis? labelBasis;
  ProductLabelEnergyUnit? labelEnergyUnit = ProductLabelEnergyUnit.kilocalories;
  ProductLabelSodiumUnit? labelSodiumUnit;
  bool saving = false;
  String? saveError;
  bool get labelNutritionReview =>
      widget.initialLabelDraft != null ||
      widget.initialPrintedLabelNutrition != null ||
      widget.reviewPrintedLabelNutrition;

  bool get _usesPrintedCarbohydrateDeclaration =>
      labelNutritionReview &&
      (widget.food == null ||
          widget.initialPrintedLabelNutrition?.declaredCarbohydratesGrams !=
              null ||
          printedCarbohydrateBasis != null ||
          controllers[7].text != _initialCarbohydrateText);

  void _updatePrintedLabelFields(VoidCallback update) {
    setState(update);
  }

  @override
  void initState() {
    super.initState();
    final food = widget.food;
    if (food == null) {
      controllers[2].text = widget.initialBarcode ?? '';
      _prefillPrintedLabel();
      return;
    }
    final basis = FoodBasisEvidence.read(food);
    String nutrient(FoodNutrient n) => basis.value(n)?.toString() ?? '';
    final values = <String>[
      food.name,
      food.arabicName ?? '',
      food.barcode ?? '',
      food.servingSize.toString(),
      food.servingUnit,
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.calories,
          )
          ? food.calories.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.protein,
          )
          ? food.protein.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.carbohydrates,
          )
          ? food.carbs.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.fat,
          )
          ? food.fats.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.fiber,
          )
          ? food.fiber.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.sodium,
          )
          ? food.sodium.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.potassium,
          )
          ? food.potassium.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.calcium,
          )
          ? food.calcium.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.magnesium,
          )
          ? food.magnesium.toString()
          : '',
      NutrientEvidenceMask.contains(
            food.nutrientEvidenceMask,
            TrackedNutrient.sugar,
          )
          ? food.sugar.toString()
          : '',
      food.source,
      nutrient(FoodNutrient.phosphorus),
      nutrient(FoodNutrient.iron),
      nutrient(FoodNutrient.vitaminC),
      nutrient(FoodNutrient.saturatedFat),
      nutrient(FoodNutrient.polyunsaturatedFat),
      nutrient(FoodNutrient.monounsaturatedFat),
      nutrient(FoodNutrient.transFat),
      nutrient(FoodNutrient.cholesterol),
      nutrient(FoodNutrient.vitaminA),
    ];
    for (var index = 0; index < values.length; index++) {
      controllers[index].text = values[index];
    }
    final confirmed = widget.initialPrintedLabelNutrition;
    if (confirmed != null) {
      labelBasis = confirmed.printedBasis;
      labelSodiumUnit = ProductLabelSodiumUnit.milligrams;
      printedServingWeight.text =
          confirmed.printedServingGrams?.toString() ?? '';
      printedNetCarbohydrates.text =
          confirmed.netCarbohydratesGrams?.toString() ?? '';
      printedCarbohydrateBasis = confirmed.carbohydrateBasis;
      if (confirmed.declaredCarbohydratesGrams case final amount?) {
        controllers[7].text = amount.toString();
      }
      printedPolyols.text = confirmed.polyolsGrams?.toString() ?? '';
      printedMarketDeclaration.text = confirmed.marketDeclaration ?? '';
      printedPreparation.text = confirmed.preparationState ?? '';
      final suffix = ' (${confirmed.preparationState})';
      if (confirmed.preparationState != null) {
        for (final index in [0, 1]) {
          final name = controllers[index].text;
          if (name.toLowerCase().endsWith(suffix.toLowerCase())) {
            controllers[index].text = name.substring(
              0,
              name.length - suffix.length,
            );
          }
        }
      }
    }
    _initialCarbohydrateText = controllers[7].text;
  }

  @override
  void dispose() {
    for (final controller in controllers) {
      controller.dispose();
    }
    packageServings.dispose();
    printedServingWeight.dispose();
    printedPreparation.dispose();
    printedNetCarbohydrates.dispose();
    printedPolyols.dispose();
    printedMarketDeclaration.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => customFoodText(context, key);
    String labelText(String en, String ar) => nutritionText(context, en, ar);
    final carbCopy = PrintedCarbohydrateReviewCopy.of(context);
    final labelReview = widget.reviewProductLabel;
    const labels = <String>[
      'English name',
      'Arabic name',
      'Barcode',
      'Serving size',
      'Serving unit',
      'Calories',
      'Protein',
      'Carbohydrates',
      'Fat',
      'Fiber',
      'Sodium',
      'Potassium',
      'Calcium',
      'Magnesium',
      'Sugar',
      'Source',
      'Phosphorus',
      'Iron',
      'Vitamin C',
      'Saturated fat',
      'Polyunsaturated fat',
      'Monounsaturated fat',
      'Trans fat',
      'Cholesterol',
      'Vitamin A (mcg RAE)',
    ];
    const printedUnits = {
      6: 'g',
      7: 'g',
      8: 'g',
      9: 'g',
      11: 'mg',
      12: 'mg',
      13: 'mg',
      14: 'g',
      16: 'mg',
      17: 'mg',
      18: 'mg',
      19: 'g',
      20: 'g',
      21: 'g',
      22: 'g',
      23: 'mg',
    };

    double? caloriesInKcal(double? value) =>
        labelReview ? labelEnergyUnit?.toKilocalories(value) : value;

    Widget foodField(int index) {
      final label = switch ((labelReview, index)) {
        (true, 0) => labelText('Product name', 'اسم المنتج'),
        (true, 5) when labelEnergyUnit == ProductLabelEnergyUnit.kilojoules =>
          labelText('Energy', 'الطاقة'),
        _ => t(labels[index]),
      };
      final printedUnit = !labelReview
          ? null
          : switch (index) {
              5 => labelEnergyUnit?.label,
              10 => labelSodiumUnit?.label,
              _ => printedUnits[index],
            };
      return TextFormField(
        key: !labelNutritionReview
            ? null
            : ValueKey('printed-label-value-$index'),
        controller: controllers[index],
        enabled: !saving,
        readOnly: index == 2 && widget.lockBarcode,
        decoration: InputDecoration(
          labelText: printedUnit == null ? label : '$label ($printedUnit)',
        ),
        keyboardType: index >= 3 && index != 4 && index != 15
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        validator: (value) {
          if (index == 0 && (value == null || value.trim().isEmpty)) {
            return t('Required');
          }
          if ((index == 3 || index == 4) &&
              (value == null || value.trim().isEmpty)) {
            return t('Required');
          }
          if (index == 2 && value?.trim().isNotEmpty == true) {
            if (!RegExp(r'^\d{8,14}$').hasMatch(value!.trim())) {
              return t('Enter a valid 8 to 14 digit barcode');
            }
          }
          if (index >= 3 && index != 4 && index != 15) {
            if (index >= 5 && (value == null || value.trim().isEmpty)) {
              return null;
            }
            final number = parseNutritionNumber(value ?? '');
            if (labelReview &&
                index == 5 &&
                number != null &&
                labelEnergyUnit == null) {
              return labelText(
                'Choose the printed energy unit.',
                'اختر وحدة الطاقة المطبوعة.',
              );
            }
            if (number == null ||
                !number.isFinite ||
                number < 0 ||
                (index == 3 && number <= 0) ||
                (index == 3 && number > 100000) ||
                (index == 5 && caloriesInKcal(number)! > 10000) ||
                (index >= 6 && index <= 9 && number > 2000) ||
                (index == 14 && number > 2000) ||
                (index >= 10 && index <= 13 && number > 1000000)) {
              return t('Enter a non-negative number');
            }
            if (labelReview && index == 10 && labelSodiumUnit != null) {
              try {
                labelSodiumUnit!.toMilligrams(number);
              } on FormatException {
                return labelText(
                  'Check the printed sodium amount and unit.',
                  'راجع كمية الصوديوم ووحدتها على الملصق.',
                );
              }
            }
            if (index == 7 && _usesPrintedCarbohydrateDeclaration) {
              final fiber = parseNutritionNumber(controllers[9].text);
              if (fiber != null &&
                  (printedCarbohydrateBasis ==
                              PrintedCarbohydrateBasis.includesFiber &&
                          fiber > number ||
                      printedCarbohydrateBasis ==
                              PrintedCarbohydrateBasis.excludesFiber &&
                          fiber + number > 2000)) {
                return carbCopy.invalidAmounts;
              }
            }
          }
          return null;
        },
      );
    }

    return PopScope(
      canPop: !saving,
      child: BilPearlMaterialAlertDialog(
        title: Text(
          labelReview
              ? labelText('Enter label values', 'أدخل قيم الملصق')
              : t(
                  widget.food == null
                      ? 'Create custom food'
                      : 'Edit custom food',
                ),
        ),
        content: SizedBox(
          width: 420,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.labelPreview != null) widget.labelPreview!,
                  if (widget.initialLabelDraft != null)
                    _printedLabelEvidence(context, labels),
                  if (labelNutritionReview)
                    TextFormField(
                      key: const Key('printed-label-preparation-state'),
                      controller: printedPreparation,
                      enabled: !saving,
                      maxLength: 120,
                      validator: (value) =>
                          value != null &&
                              (value.trim().length > 120 ||
                                  value.codeUnits.any(
                                    (code) => code < 32 || code == 127,
                                  ))
                          ? labelText(
                              'Check the printed preparation state.',
                              'راجع حالة التحضير المطبوعة.',
                            )
                          : null,
                      decoration: InputDecoration(
                        labelText: labelText(
                          'Preparation state printed on label (optional)',
                          'حالة التحضير المطبوعة على الملصق (اختياري)',
                        ),
                        helperText: labelText(
                          'The confirmed state is included in the saved product name. Leave blank when unknown.',
                          'تُضاف الحالة المؤكدة إلى اسم المنتج المحفوظ. اتركها فارغة إن كانت مجهولة.',
                        ),
                        helperMaxLines: 3,
                      ),
                    ),
                  if (labelNutritionReview)
                    TextFormField(
                      key: const Key('printed-label-net-carbohydrates'),
                      controller: printedNetCarbohydrates,
                      enabled: !saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: '${carbCopy.printedNet} (g)',
                        helperText: labelText(
                          'Use only an explicitly printed value on the selected label basis. It does not replace total carbohydrates or calculate them from fiber.',
                          'أدخل قيمة مطبوعة صراحةً على أساس الملصق المحدد فقط. لا تحل محل إجمالي الكربوهيدرات ولا تحسبه من الألياف.',
                        ),
                        helperMaxLines: 3,
                      ),
                      validator: (value) {
                        if (value?.trim().isEmpty != false) return null;
                        final number = parseNutritionNumber(value!);
                        return number == null || number < 0 || number > 2000
                            ? labelText(
                                'Check the printed net carbohydrate value.',
                                'راجع قيمة صافي الكربوهيدرات المطبوعة.',
                              )
                            : null;
                      },
                    ),
                  if (labelReview) ..._labelBasisFields(context),
                  for (var index = 0; index < labels.length; index++) ...[
                    if (labelReview && index == 5) _labelEnergyField(context),
                    if (labelReview && index == 10) _labelSodiumField(context),
                    if (!labelReview || !const {3, 4, 15}.contains(index))
                      foodField(index),
                    if (labelNutritionReview && index == 7)
                      ..._printedCarbohydrateReviewFields(carbCopy),
                  ],
                  if (widget.initialLabelDraft != null)
                    FormField<bool>(
                      initialValue: false,
                      validator: (value) => value == true
                          ? null
                          : labelText(
                              'Review and confirm the printed fields before saving.',
                              'راجع القيم المطبوعة وأكدها قبل الحفظ.',
                            ),
                      builder: (field) => Column(
                        children: [
                          CheckboxListTile(
                            key: const Key('printed-label-review-confirmation'),
                            contentPadding: EdgeInsets.zero,
                            value: field.value ?? false,
                            onChanged: saving ? null : field.didChange,
                            title: Text(
                              labelText(
                                'I checked the label, corrected uncertain readings, and left unknown values blank.',
                                'راجعت الملصق وصححت القيم غير المؤكدة وتركت القيم المجهولة فارغة.',
                              ),
                            ),
                          ),
                          if (field.errorText != null)
                            Text(
                              field.errorText!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: Text(t('Cancel')),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;
                    double number(int index) =>
                        parseNutritionNumber(controllers[index].text)!;
                    double? optionalNumber(int index) =>
                        controllers[index].text.trim().isEmpty
                        ? null
                        : number(index);
                    double coreValue(int index) =>
                        controllers[index].text.trim().isEmpty
                        ? 0
                        : number(index);
                    final printedBasis = labelReview
                        ? labelBasis!.storageBasis(
                            printedServingGrams:
                                labelBasis == ProductLabelBasis.perServing
                                ? parseNutritionNumber(
                                    printedServingWeight.text,
                                  )
                                : null,
                          )
                        : null;
                    final calories = caloriesInKcal(optionalNumber(5));
                    final productName = controllers[0].text.trim();
                    final preparation = printedPreparation.text.trim();
                    final netCarbohydrates =
                        printedNetCarbohydrates.text.trim().isEmpty
                        ? null
                        : parseNutritionNumber(printedNetCarbohydrates.text);
                    final declaredCarbohydrates =
                        _usesPrintedCarbohydrateDeclaration
                        ? optionalNumber(7)
                        : null;
                    final polyols = parseNutritionNumber(printedPolyols.text);
                    final marketDeclaration = printedMarketDeclaration.text
                        .trim();
                    final printedLabelNutrition =
                        !labelNutritionReview ||
                            netCarbohydrates == null &&
                                preparation.isEmpty &&
                                declaredCarbohydrates == null &&
                                printedCarbohydrateBasis == null &&
                                polyols == null &&
                                marketDeclaration.isEmpty
                        ? null
                        : ConfirmedPrintedLabelNutrition(
                            printedBasis: labelBasis!,
                            printedServingGrams:
                                labelBasis == ProductLabelBasis.perServing
                                ? parseNutritionNumber(
                                    printedServingWeight.text,
                                  )
                                : null,
                            netCarbohydratesGrams: netCarbohydrates,
                            carbohydrateBasis: printedCarbohydrateBasis,
                            declaredCarbohydratesGrams: declaredCarbohydrates,
                            polyolsGrams: polyols,
                            marketDeclaration: marketDeclaration,
                            preparationState: preparation,
                          );
                    final fiber = optionalNumber(9);
                    final totalCarbohydrates =
                        _usesPrintedCarbohydrateDeclaration
                        ? printedLabelNutrition
                              ?.normalizedTotalCarbohydratesGrams(
                                fiberGrams: fiber,
                              )
                        : optionalNumber(7);
                    String withPreparation(String name) =>
                        preparation.isEmpty ||
                            name.toLowerCase().endsWith(
                              '($preparation)'.toLowerCase(),
                            )
                        ? name
                        : '$name ($preparation)';
                    final draft = _FoodDraft(
                      name: withPreparation(productName),
                      printedLabelNutrition: printedLabelNutrition,
                      reviewedPrintedLabelNutrition: labelNutritionReview,
                      arabicName: controllers[1].text.trim().isEmpty
                          ? null
                          : withPreparation(controllers[1].text.trim()),
                      barcode: controllers[2].text.trim().isEmpty
                          ? null
                          : controllers[2].text.trim(),
                      servingSize: printedBasis?.amount ?? number(3),
                      servingUnit:
                          printedBasis?.unit ?? controllers[4].text.trim(),
                      calories: calories ?? 0,
                      protein: coreValue(6),
                      carbs: totalCarbohydrates ?? 0,
                      fats: coreValue(8),
                      fiber: fiber,
                      sodium: labelReview
                          ? labelSodiumUnit?.toMilligrams(optionalNumber(10))
                          : optionalNumber(10),
                      potassium: optionalNumber(11),
                      calcium: optionalNumber(12),
                      magnesium: optionalNumber(13),
                      sugar: optionalNumber(14),
                      source: labelReview
                          ? 'Product label (entered by user)'
                          : controllers[15].text.trim().isEmpty
                          ? 'local'
                          : controllers[15].text.trim(),
                      phosphorus: optionalNumber(16),
                      iron: optionalNumber(17),
                      vitaminC: optionalNumber(18),
                      additionalNutrients: {
                        for (final n in FoodNutrient.values.where(
                          (n) => n.index > FoodNutrient.vitaminC.index,
                        ))
                          n: optionalNumber(
                            19 + n.index - FoodNutrient.saturatedFat.index,
                          ),
                      },
                      caloriesKnown: calories != null,
                      proteinKnown: controllers[6].text.trim().isNotEmpty,
                      carbsKnown: totalCarbohydrates != null,
                      fatsKnown: controllers[8].text.trim().isNotEmpty,
                    );
                    if (widget.onSave == null) {
                      Navigator.pop(context, draft);
                      return;
                    }
                    setState(() {
                      saving = true;
                      saveError = null;
                    });
                    try {
                      await widget.onSave!(draft);
                      if (context.mounted) Navigator.pop(context, draft);
                    } catch (error) {
                      if (mounted) {
                        setState(() {
                          saving = false;
                          saveError =
                              error is StateError &&
                                  error.toString().contains(
                                    'barcode already exists',
                                  )
                              ? t('A food with this barcode already exists.')
                              : t(
                                  'Could not save this food. Review the values and try again.',
                                );
                        });
                      }
                    }
                  },
            child: saving
                ? const SizedBox.square(
                    dimension: 20,
                    child: BilFeatureWelcomeStatus(),
                  )
                : Text(t('Save')),
          ),
        ],
        contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        scrollable: false,
        icon: saveError == null
            ? null
            : Text(
                saveError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
                textAlign: TextAlign.center,
              ),
      ),
    );
  }
}
