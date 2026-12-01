import 'package:flutter/material.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/food_basis_evidence.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/food_repository.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../domain/product_label_basis.dart';
import '../domain/unified_food.dart';
import 'nutrition_copy.dart';
import 'nutrition_entry_fields.dart';

part 'custom_food_locale_copy.dart';
part 'custom_food_dialog_flows.dart';

class _CustomFoodDialog extends StatefulWidget {
  const _CustomFoodDialog({
    this.initialBarcode,
    this.food,
    this.onSave,
    this.reviewProductLabel = false,
    this.lockBarcode = false,
  });

  final String? initialBarcode;
  final Food? food;
  final Future<void> Function(_FoodDraft draft)? onSave;
  final bool reviewProductLabel;
  final bool lockBarcode;

  @override
  State<_CustomFoodDialog> createState() => _CustomFoodDialogState();
}

class _CustomFoodDialogState extends State<_CustomFoodDialog> {
  final formKey = GlobalKey<FormState>();
  final controllers = List.generate(25, (_) => TextEditingController());
  final packageServings = TextEditingController();
  final printedServingWeight = TextEditingController();
  ProductLabelBasis? labelBasis;
  ProductLabelEnergyUnit labelEnergyUnit = ProductLabelEnergyUnit.kilocalories;
  ProductLabelSodiumUnit? labelSodiumUnit;
  bool saving = false;
  String? saveError;

  @override
  void initState() {
    super.initState();
    final food = widget.food;
    if (food == null) {
      controllers[2].text = widget.initialBarcode ?? '';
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
  }

  @override
  void dispose() {
    for (final controller in controllers) {
      controller.dispose();
    }
    packageServings.dispose();
    printedServingWeight.dispose();
    super.dispose();
  }

  List<Widget> _labelBasisFields(BuildContext context) {
    String text(String en, String ar) => nutritionText(context, en, ar);
    String basisLabel(ProductLabelBasis basis) => switch (basis) {
      ProductLabelBasis.perServing => text('Per serving', 'لكل حصة'),
      ProductLabelBasis.per100Grams => text('Per 100 g', 'لكل ١٠٠ غ'),
      ProductLabelBasis.per100Milliliters => text('Per 100 mL', 'لكل ١٠٠ مل'),
    };
    return [
      Text(
        text(
          'Use one column from the printed label and leave unreadable or unlisted values blank. Include the preparation state in the product name if the label lists more than one.',
          'انقل القيم من عمود واحد على الملصق، واترك أي قيمة غائبة أو غير مقروءة فارغة. اذكر حالة التحضير في اسم المنتج إذا كان الملصق يعرض أكثر من حالة.',
        ),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<ProductLabelBasis>(
        key: const Key('custom-product-label-basis'),
        initialValue: labelBasis,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: text('Basis printed on label', 'أساس القيم على الملصق'),
        ),
        items: [
          for (final basis in ProductLabelBasis.values)
            DropdownMenuItem(value: basis, child: Text(basisLabel(basis))),
        ],
        onChanged: saving
            ? null
            : (value) => setState(() => labelBasis = value),
        validator: (value) =>
            value == null ? customFoodText(context, 'Required') : null,
      ),
      if (labelBasis == ProductLabelBasis.perServing) ...[
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('custom-product-label-serving-weight'),
          controller: printedServingWeight,
          enabled: !saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: text(
              'Weight of one serving (g, optional)',
              'وزن الحصة الواحدة (غ، اختياري)',
            ),
            helperText: text(
              'Enter the weight the label gives for one serving.',
              'أدخل الوزن المكتوب على الملصق للحصة الواحدة.',
            ),
            helperMaxLines: 3,
          ),
          validator: (value) {
            if (value?.trim().isEmpty != false) return null;
            return ProductLabelBasis.isValidPrintedServingWeight(
                  parseNutritionNumber(value!),
                )
                ? null
                : text(
                    'Check the printed serving weight in grams.',
                    'راجع وزن الحصة بالغرام على الملصق.',
                  );
          },
        ),
      ],
      TextFormField(
        key: const Key('custom-product-label-package-servings'),
        controller: packageServings,
        enabled: !saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: text(
            'Servings per package (optional)',
            'حصص العبوة (اختياري)',
          ),
          helperText: text(
            'For reference while reviewing. Your intake is entered separately.',
            'للمراجعة فقط. تُدخل الكمية التي تناولتها بشكل منفصل.',
          ),
          helperMaxLines: 2,
        ),
        validator: (value) {
          if (value?.trim().isEmpty != false) return null;
          final count = parseNutritionNumber(value!);
          return count == null || count <= 0 || count > 100000
              ? text(
                  'Enter a positive package count.',
                  'أدخل عددًا موجبًا للحصص في العبوة.',
                )
              : null;
        },
      ),
      const SizedBox(height: 12),
    ];
  }

  Widget _labelEnergyField(BuildContext context) {
    String text(String en, String ar) => nutritionText(context, en, ar);
    String unitLabel(ProductLabelEnergyUnit unit) => switch (unit) {
      ProductLabelEnergyUnit.kilocalories => text(
        'Kilocalories (kcal)',
        'سعرات حرارية (kcal)',
      ),
      ProductLabelEnergyUnit.kilojoules => text(
        'Kilojoules (kJ)',
        'كيلوجول (kJ)',
      ),
    };
    return DropdownButtonFormField<ProductLabelEnergyUnit>(
      key: const Key('custom-product-label-energy-unit'),
      initialValue: labelEnergyUnit,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: text('Energy unit on label', 'وحدة الطاقة على الملصق'),
        helperText: text(
          'Enter energy in one unit. BIL converts kilojoules to kcal on save.',
          'أدخل الطاقة بوحدة واحدة. يحوّل BIL الكيلوجول إلى سعرات عند الحفظ.',
        ),
        helperMaxLines: 3,
      ),
      items: [
        for (final unit in ProductLabelEnergyUnit.values)
          DropdownMenuItem(value: unit, child: Text(unitLabel(unit))),
      ],
      onChanged: saving
          ? null
          : (unit) {
              if (unit != null) setState(() => labelEnergyUnit = unit);
            },
    );
  }

  Widget _labelSodiumField(BuildContext context) {
    String text(String en, String ar) => nutritionText(context, en, ar);
    return DropdownButtonFormField<ProductLabelSodiumUnit>(
      key: const Key('custom-product-label-sodium-unit'),
      initialValue: labelSodiumUnit,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: text('Sodium unit on label', 'وحدة الصوديوم على الملصق'),
        helperText: text(
          'If the label lists only salt, leave sodium blank.',
          'إذا كان الملصق يذكر الملح وحده، اترك الصوديوم فارغًا.',
        ),
        helperMaxLines: 2,
      ),
      items: [
        for (final unit in ProductLabelSodiumUnit.values)
          DropdownMenuItem(value: unit, child: Text(unit.label)),
      ],
      onChanged: saving
          ? null
          : (value) => setState(() => labelSodiumUnit = value),
      validator: (value) =>
          value == null && controllers[10].text.trim().isNotEmpty
          ? text(
              'Choose the printed sodium unit.',
              'اختر وحدة الصوديوم المطبوعة.',
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => customFoodText(context, key);
    String labelText(String en, String ar) => nutritionText(context, en, ar);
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
        labelReview ? labelEnergyUnit.toKilocalories(value) : value;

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
              5 => labelEnergyUnit.label,
              10 => labelSodiumUnit?.label,
              _ => printedUnits[index],
            };
      return TextFormField(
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
                  if (labelReview) ..._labelBasisFields(context),
                  for (var index = 0; index < labels.length; index++) ...[
                    if (labelReview && index == 5) _labelEnergyField(context),
                    if (labelReview && index == 10) _labelSodiumField(context),
                    if (!labelReview || !const {3, 4, 15}.contains(index))
                      foodField(index),
                  ],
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
                    final draft = _FoodDraft(
                      name: controllers[0].text.trim(),
                      arabicName: controllers[1].text.trim().isEmpty
                          ? null
                          : controllers[1].text.trim(),
                      barcode: controllers[2].text.trim().isEmpty
                          ? null
                          : controllers[2].text.trim(),
                      servingSize: printedBasis?.amount ?? number(3),
                      servingUnit:
                          printedBasis?.unit ?? controllers[4].text.trim(),
                      calories: calories ?? 0,
                      protein: coreValue(6),
                      carbs: coreValue(7),
                      fats: coreValue(8),
                      fiber: optionalNumber(9),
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
                      carbsKnown: controllers[7].text.trim().isNotEmpty,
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
