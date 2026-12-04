part of 'custom_food_dialog.dart';

const _printedLabelControllerFields = {
  PrintedLabelField.productName: 0,
  PrintedLabelField.arabicName: 1,
  PrintedLabelField.barcode: 2,
  PrintedLabelField.energy: 5,
  PrintedLabelField.protein: 6,
  PrintedLabelField.totalCarbohydrates: 7,
  PrintedLabelField.fat: 8,
  PrintedLabelField.fiber: 9,
  PrintedLabelField.sodium: 10,
  PrintedLabelField.potassium: 11,
  PrintedLabelField.calcium: 12,
  PrintedLabelField.magnesium: 13,
  PrintedLabelField.sugar: 14,
  PrintedLabelField.phosphorus: 16,
  PrintedLabelField.iron: 17,
  PrintedLabelField.vitaminC: 18,
  PrintedLabelField.saturatedFat: 19,
  PrintedLabelField.polyunsaturatedFat: 20,
  PrintedLabelField.monounsaturatedFat: 21,
  PrintedLabelField.transFat: 22,
  PrintedLabelField.cholesterol: 23,
  PrintedLabelField.vitaminA: 24,
};

extension _CustomFoodPrintedLabelFields on _CustomFoodDialogState {
  void _prefillPrintedLabel() {
    final draft = widget.initialLabelDraft;
    if (draft == null) return;
    labelBasis = draft.prefill(PrintedLabelField.basis)?.basis;
    labelEnergyUnit = draft.prefill(PrintedLabelField.energy)?.energyUnit;
    labelSodiumUnit = draft.prefill(PrintedLabelField.sodium)?.sodiumUnit;
    printedPreparation.text =
        draft.prefill(PrintedLabelField.preparationState)?.text ?? '';
    // The extraction protocol combines printed net and available values. Both
    // remain visible as references until the reviewer identifies the amount.
    if (draft.prefill(PrintedLabelField.totalCarbohydrates) != null) {
      printedCarbohydrateBasis = PrintedCarbohydrateBasis.includesFiber;
    }
    for (final entry in _printedLabelControllerFields.entries) {
      if (entry.key == PrintedLabelField.barcode &&
          widget.initialBarcode != null) {
        continue;
      }
      final value = draft.prefill(entry.key);
      if (value == null) continue;
      if (value.text != null) {
        controllers[entry.value].text = value.text!;
        continue;
      }
      final number = switch (entry.key) {
        PrintedLabelField.energy ||
        PrintedLabelField.sodium ||
        PrintedLabelField.vitaminA => value.amount,
        _ => value.inMassUnit(
          const {11, 12, 13, 16, 17, 18, 23}.contains(entry.value)
              ? PrintedLabelUnit.milligrams
              : PrintedLabelUnit.grams,
        ),
      };
      if (number != null) {
        controllers[entry.value].text = number.toString();
      }
    }
    final servingGrams = draft
        .prefill(PrintedLabelField.printedServingWeight)
        ?.inMassUnit(PrintedLabelUnit.grams);
    if (servingGrams != null) {
      printedServingWeight.text = servingGrams.toString();
    }
    final packageCount = draft
        .prefill(PrintedLabelField.packageServings)
        ?.amount;
    if (packageCount != null) {
      packageServings.text = packageCount.toString();
    }
  }

  Widget _printedLabelEvidence(BuildContext context, List<String> labels) {
    final draft = widget.initialLabelDraft!;
    String text(String en, String ar) => nutritionText(context, en, ar);
    String name(PrintedLabelField field) => switch (field) {
      PrintedLabelField.basis => text(
        'Basis printed on label',
        'أساس القيم على الملصق',
      ),
      PrintedLabelField.printedServingWeight => text(
        'Weight of one serving',
        'وزن الحصة الواحدة',
      ),
      PrintedLabelField.packageServings => text(
        'Servings per package',
        'حصص العبوة',
      ),
      PrintedLabelField.salt => text(
        'Salt (reference only)',
        'الملح (للمراجعة فقط)',
      ),
      PrintedLabelField.energy => text('Energy', 'الطاقة'),
      PrintedLabelField.carbohydrates => customFoodText(context, labels[7]),
      PrintedLabelField.totalCarbohydrates => text(
        'Total carbohydrates',
        'إجمالي الكربوهيدرات',
      ),
      PrintedLabelField.netCarbohydrates => text(
        'Net/available carbohydrates (reference only)',
        'صافي الكربوهيدرات المتاحة (للمراجعة فقط)',
      ),
      PrintedLabelField.preparationState => text(
        'Printed preparation state',
        'حالة التحضير المطبوعة',
      ),
      _ => customFoodText(
        context,
        labels[_printedLabelControllerFields[field]!],
      ),
    };
    return ExpansionTile(
      key: const Key('printed-label-readings'),
      tilePadding: EdgeInsets.zero,
      title: Text(text('Label readings to review', 'قيم الملصق للمراجعة')),
      subtitle: Text(
        text(
          'Confirm values against the label. These readings do not verify a product.',
          'أكد القيم من الملصق. هذه القراءات لا تمنح المنتج علامة تحقق.',
        ),
      ),
      children: [
        if (draft.selectedColumn case final column?)
          Text(
            '${text('Column', 'العمود')}: ${column.heading} · '
            '${text('Image', 'الصورة')} ${column.imageIndex + 1}',
          )
        else if (draft.hasMultipleColumns)
          Text(
            text(
              'Multiple columns were read. Choose one printed basis and enter only its values.',
              'قُرئ أكثر من عمود. اختر أساسًا مطبوعًا واحدًا وأدخل قيمه فقط.',
            ),
          ),
        for (final field in PrintedLabelField.values)
          if (draft.field(field).readings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name(field),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  for (final reading in draft.field(field).readings)
                    Text(
                      [
                        '${reading.rawText}${reading.rawUnit == null ? '' : ' ${reading.rawUnit}'}',
                        '${text('Image', 'الصورة')} ${reading.imageIndex + 1}',
                        if (reading.column?.trim().isNotEmpty == true)
                          '${text('Column', 'العمود')}: ${reading.column}',
                        reading.confidence == null
                            ? text('Confidence unavailable', 'الثقة غير متوفرة')
                            : '${text('Provider confidence', 'ثقة المزوّد')}: ${(reading.confidence! * 100).round()}%',
                      ].join(' · '),
                    ),
                  if (draft.field(field).requiresConfirmation)
                    Text(
                      text(
                        'Uncertain or conflicting: enter the value you confirm, or leave it blank.',
                        'قراءة غير مؤكدة أو متعارضة: أدخل القيمة التي تؤكدها أو اتركها فارغة.',
                      ),
                    ),
                  if (field == PrintedLabelField.salt)
                    Text(
                      text(
                        'Salt is not sodium. It is not copied into the saved sodium field.',
                        'الملح ليس صوديومًا، ولا يُنسخ إلى حقل الصوديوم المحفوظ.',
                      ),
                    ),
                  if (field == PrintedLabelField.carbohydrates ||
                      field == PrintedLabelField.netCarbohydrates)
                    Text(
                      text(
                        'Net or unqualified carbohydrate is not copied into total carbohydrate. Leave total blank unless confirmed on the label.',
                        'لا تُنسخ الكربوهيدرات الصافية أو غير المحددة إلى الإجمالي. اترك الإجمالي فارغًا إن لم يؤكده الملصق.',
                      ),
                    ),
                ],
              ),
            ),
        for (var index = 0; index < draft.rawTextByImage.length; index++)
          ExpansionTile(
            title: Text(
              '${text('Original text — image', 'النص الأصلي — الصورة')} ${index + 1}',
            ),
            children: [SelectableText(draft.rawTextByImage[index])],
          ),
      ],
    );
  }

  List<Widget> _printedCarbohydrateReviewFields(
    PrintedCarbohydrateReviewCopy copy,
  ) => [
    DropdownButtonFormField<PrintedCarbohydrateBasis>(
      key: const Key('printed-label-carbohydrate-basis'),
      initialValue: printedCarbohydrateBasis,
      isExpanded: true,
      hint: Text(copy.unknown),
      decoration: InputDecoration(labelText: copy.basis),
      items: [
        DropdownMenuItem(value: null, child: Text(copy.unknown)),
        DropdownMenuItem(
          value: PrintedCarbohydrateBasis.includesFiber,
          child: Text(copy.includesFiber),
        ),
        DropdownMenuItem(
          value: PrintedCarbohydrateBasis.excludesFiber,
          child: Text(copy.excludesFiber),
        ),
      ],
      onChanged: saving
          ? null
          : (value) => _updatePrintedLabelFields(
              () => printedCarbohydrateBasis = value,
            ),
    ),
    TextFormField(
      key: const Key('printed-label-polyols'),
      controller: printedPolyols,
      enabled: !saving,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: '${copy.polyols} (g)'),
      validator: (text) {
        if (text == null || text.trim().isEmpty) return null;
        final grams = parseNutritionNumber(text);
        return grams != null && grams.isFinite && grams >= 0 && grams <= 2000
            ? null
            : copy.invalidAmounts;
      },
    ),
    TextFormField(
      key: const Key('printed-label-market-declaration'),
      controller: printedMarketDeclaration,
      enabled: !saving,
      maxLength: 80,
      decoration: InputDecoration(labelText: copy.market, counterText: ''),
      validator: (text) =>
          text != null &&
              (text.trim().length > 80 ||
                  text.codeUnits.any((code) => code < 32 || code == 127))
          ? copy.invalidMarket
          : null,
    ),
  ];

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
        onChanged: saving || widget.initialLabelDraft?.selectedColumn != null
            ? null
            : (value) => _updatePrintedLabelFields(() {
                if (labelNutritionReview &&
                    labelBasis != null &&
                    value != labelBasis) {
                  // These figures were entered or read from the previous
                  // printed column. A different column needs its own review.
                  controllers[7].clear();
                  controllers[9].clear();
                  printedNetCarbohydrates.clear();
                  printedPolyols.clear();
                  printedCarbohydrateBasis = null;
                }
                labelBasis = value;
              }),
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
              if (unit != null) {
                _updatePrintedLabelFields(() => labelEnergyUnit = unit);
              }
            },
      validator: (value) =>
          value == null && controllers[5].text.trim().isNotEmpty
          ? text(
              'Choose the printed energy unit.',
              'اختر وحدة الطاقة المطبوعة.',
            )
          : null,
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
          : (value) => _updatePrintedLabelFields(() => labelSodiumUnit = value),
      validator: (value) =>
          value == null && controllers[10].text.trim().isNotEmpty
          ? text(
              'Choose the printed sodium unit.',
              'اختر وحدة الصوديوم المطبوعة.',
            )
          : null,
    );
  }
}
