import 'product_label_basis.dart';

/// Printed fields only. A provider must not put inferred food values here.
enum PrintedLabelField {
  productName,
  arabicName,
  barcode,
  basis,
  printedServingWeight,
  packageServings,
  energy,
  protein,
  carbohydrates,
  fat,
  fiber,
  sodium,
  salt,
  potassium,
  calcium,
  magnesium,
  sugar,
  phosphorus,
  iron,
  vitaminC,
  saturatedFat,
  polyunsaturatedFat,
  monounsaturatedFat,
  transFat,
  cholesterol,
  vitaminA,
  totalCarbohydrates,
  netCarbohydrates,
  preparationState,
}

enum PrintedLabelUnit {
  kilocalories,
  kilojoules,
  grams,
  milligrams,
  milliliters,
  microgramsRae,
  count,
}

/// One provider reading, retained even when another image disagrees with it.
/// Confidence is optional provider evidence, never a verification badge.
class PrintedLabelReading {
  PrintedLabelReading({
    required this.field,
    required this.rawText,
    this.rawUnit,
    this.confidence,
    this.imageIndex = 0,
    this.requiresConfirmation = false,
    this.column,
  }) {
    if (imageIndex < 0) throw ArgumentError.value(imageIndex, 'imageIndex');
    if (confidence != null &&
        (!confidence!.isFinite || confidence! < 0 || confidence! > 1)) {
      throw ArgumentError.value(confidence, 'confidence');
    }
  }

  final PrintedLabelField field;
  final String rawText;
  final String? rawUnit;
  final double? confidence;
  final int imageIndex;
  final bool requiresConfirmation;

  /// Original printed column/header, when supplied. Never a serving guess.
  final String? column;
}

/// A validated interpretation; it does not discard the original reading.
class PrintedLabelValue {
  const PrintedLabelValue._({this.text, this.amount, this.unit, this.basis});

  final String? text;
  final double? amount;
  final PrintedLabelUnit? unit;
  final ProductLabelBasis? basis;

  ProductLabelEnergyUnit? get energyUnit => switch (unit) {
    PrintedLabelUnit.kilocalories => ProductLabelEnergyUnit.kilocalories,
    PrintedLabelUnit.kilojoules => ProductLabelEnergyUnit.kilojoules,
    _ => null,
  };

  ProductLabelSodiumUnit? get sodiumUnit => switch (unit) {
    PrintedLabelUnit.grams => ProductLabelSodiumUnit.grams,
    PrintedLabelUnit.milligrams => ProductLabelSodiumUnit.milligrams,
    _ => null,
  };

  /// Converts mass only. A volume or count never supplies a guessed density.
  double? inMassUnit(PrintedLabelUnit target) {
    final value = amount;
    if (value == null) return null;
    if (unit == target) return value;
    if (unit == PrintedLabelUnit.grams &&
        target == PrintedLabelUnit.milligrams) {
      final converted = value * 1000;
      return converted.isFinite ? converted : null;
    }
    if (unit == PrintedLabelUnit.milligrams &&
        target == PrintedLabelUnit.grams) {
      return value / 1000;
    }
    return null;
  }

  bool _sameValue(PrintedLabelValue other) =>
      text == other.text &&
      basis == other.basis &&
      unit == other.unit &&
      amount == other.amount;
}

class PrintedLabelFieldReview {
  PrintedLabelFieldReview._(List<PrintedLabelReading> readings)
    : readings = List.unmodifiable(readings),
      _values = readings.map(_parseReading).toList(growable: false);

  final List<PrintedLabelReading> readings;
  final List<PrintedLabelValue?> _values;

  bool get hasConflict {
    final known = _values.whereType<PrintedLabelValue>().toList();
    return known.length > 1 &&
        known.skip(1).any((value) => !known.first._sameValue(value));
  }

  bool get requiresConfirmation =>
      readings.any((reading) => reading.requiresConfirmation) ||
      hasUnreadableReading ||
      hasConflict;

  bool get hasUnreadableReading => _values.any((value) => value == null);

  /// No first/last-wins fallback for ambiguous units, columns or images.
  PrintedLabelValue? get value =>
      readings.isEmpty || hasUnreadableReading || hasConflict
      ? null
      : _values.first;
}

/// Engine-independent review input. It performs no OCR, network or persistence.
/// The existing editable form remains the only authority for saving a food.
class PrintedNutritionLabelDraft {
  PrintedNutritionLabelDraft.fromReadings({
    required List<PrintedLabelReading> readings,
    List<String> rawTextByImage = const [],
  }) : readings = List.unmodifiable(readings),
       rawTextByImage = List.unmodifiable(rawTextByImage),
       _fields = {
         for (final field in PrintedLabelField.values)
           field: PrintedLabelFieldReview._(
             readings.where((reading) => reading.field == field).toList(),
           ),
       };

  final List<PrintedLabelReading> readings;
  final List<String> rawTextByImage;
  final Map<PrintedLabelField, PrintedLabelFieldReview> _fields;

  PrintedLabelFieldReview field(PrintedLabelField field) => _fields[field]!;

  bool get hasMultipleColumns =>
      readings
          .where(
            (reading) => !const {
              PrintedLabelField.productName,
              PrintedLabelField.arabicName,
              PrintedLabelField.barcode,
              PrintedLabelField.printedServingWeight,
              PrintedLabelField.packageServings,
            }.contains(reading.field),
          )
          .map((reading) => reading.column?.trim())
          .whereType<String>()
          .where((column) => column.isNotEmpty)
          .toSet()
          .length >
      1;

  /// Nutrition values require one unambiguous printed column before prefill.
  /// Names, barcode, package count and serving weight do not choose a column.
  PrintedLabelValue? prefill(PrintedLabelField field) {
    final nutrient = !const {
      PrintedLabelField.productName,
      PrintedLabelField.arabicName,
      PrintedLabelField.barcode,
      PrintedLabelField.basis,
      PrintedLabelField.printedServingWeight,
      PrintedLabelField.packageServings,
      PrintedLabelField.preparationState,
    }.contains(field);
    // Older extraction payloads did not distinguish total from net. Retain
    // those sightings for review without silently supplying total-carb data.
    if (field == PrintedLabelField.carbohydrates) return null;
    if (nutrient &&
        this.field(PrintedLabelField.preparationState).requiresConfirmation &&
        this.field(PrintedLabelField.preparationState).value == null) {
      return null;
    }
    if ((nutrient || field == PrintedLabelField.basis) && hasMultipleColumns) {
      return null;
    }
    if (nutrient && this.field(PrintedLabelField.basis).value == null) {
      return null;
    }
    return this.field(field).value;
  }
}

String _canonicalDigits(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩', persian = '۰۱۲۳۴۵۶۷۸۹';
  return input.trim().replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
    final digit = match[0]!;
    return '${arabic.contains(digit) ? arabic.indexOf(digit) : persian.indexOf(digit)}';
  });
}

double? _printedNumber(String input) {
  var value = _canonicalDigits(input);
  // A lone comma before three digits may be a decimal or a thousands mark.
  if (RegExp(r'^\d+,\d{3}$').hasMatch(value)) return null;
  if (value.contains('٬') &&
      !RegExp(r'^\d{1,3}(?:٬\d{3})+(?:[٫.]\d+)?$').hasMatch(value)) {
    return null;
  }
  value = value.replaceAll('٬', '').replaceAll('٫', '.').replaceAll(',', '.');
  if (!RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)$').hasMatch(value)) return null;
  final number = double.tryParse(value);
  return number != null && number.isFinite && number >= 0 ? number : null;
}

PrintedLabelUnit? _printedUnit(String? input) {
  final unit = input?.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  return switch (unit) {
    'kcal' || 'كيلوسعرة' || 'سعرةحرارية' => PrintedLabelUnit.kilocalories,
    'kj' || 'كيلوجول' => PrintedLabelUnit.kilojoules,
    'g' ||
    'gram' ||
    'grams' ||
    'غ' ||
    'غرام' ||
    'جم' ||
    'جرام' => PrintedLabelUnit.grams,
    'mg' ||
    'milligram' ||
    'milligrams' ||
    'ملغ' ||
    'مغ' ||
    'مجم' => PrintedLabelUnit.milligrams,
    'ml' ||
    'milliliter' ||
    'milliliters' ||
    'مل' ||
    'مليلتر' => PrintedLabelUnit.milliliters,
    'mcgrae' || 'µgrae' || 'μgrae' => PrintedLabelUnit.microgramsRae,
    'count' ||
    'serving' ||
    'servings' ||
    'حصة' ||
    'حصص' => PrintedLabelUnit.count,
    _ => null,
  };
}

ProductLabelBasis? _printedBasis(String input) {
  final value = _canonicalDigits(
    input,
  ).toLowerCase().replaceAll(RegExp(r'[\s_/]+'), '');
  return switch (value) {
    'perserving' ||
    'serving' ||
    'لكلحصة' ||
    'حصة' => ProductLabelBasis.perServing,
    'per100g' ||
    '100g' ||
    'لكل100غ' ||
    'لكل100غرام' => ProductLabelBasis.per100Grams,
    'per100ml' ||
    '100ml' ||
    'لكل100مل' ||
    'لكل100مليلتر' => ProductLabelBasis.per100Milliliters,
    _ => null,
  };
}

PrintedLabelValue? _parseReading(PrintedLabelReading reading) {
  final field = reading.field;
  final text = reading.rawText.trim();
  if (text.isEmpty) return null;
  if (field == PrintedLabelField.productName ||
      field == PrintedLabelField.arabicName ||
      field == PrintedLabelField.preparationState) {
    return PrintedLabelValue._(text: text);
  }
  if (field == PrintedLabelField.barcode) {
    final barcode = _canonicalDigits(text);
    return RegExp(r'^\d{8,14}$').hasMatch(barcode)
        ? PrintedLabelValue._(text: barcode)
        : null;
  }
  if (field == PrintedLabelField.basis) {
    final basis = _printedBasis(text);
    return basis == null ? null : PrintedLabelValue._(basis: basis);
  }
  final amount = _printedNumber(text);
  if (amount == null) return null;
  final unit =
      field == PrintedLabelField.packageServings &&
          reading.rawUnit?.trim().isNotEmpty != true
      ? PrintedLabelUnit.count
      : _printedUnit(reading.rawUnit);
  final mass =
      unit == PrintedLabelUnit.grams || unit == PrintedLabelUnit.milligrams;
  final valid = switch (field) {
    PrintedLabelField.energy =>
      unit == PrintedLabelUnit.kilocalories ||
          unit == PrintedLabelUnit.kilojoules,
    PrintedLabelField.packageServings =>
      unit == PrintedLabelUnit.count && amount > 0 && amount <= 100000,
    PrintedLabelField.printedServingWeight => mass && amount > 0,
    PrintedLabelField.vitaminA => unit == PrintedLabelUnit.microgramsRae,
    _ => mass,
  };
  if (!valid) return null;
  final value = PrintedLabelValue._(amount: amount, unit: unit);
  if (field == PrintedLabelField.energy &&
      value.energyUnit!.toKilocalories(amount)! > 10000) {
    return null;
  }
  if (field == PrintedLabelField.printedServingWeight &&
      !ProductLabelBasis.isValidPrintedServingWeight(
        value.inMassUnit(PrintedLabelUnit.grams),
      )) {
    return null;
  }
  if (const {
        PrintedLabelField.protein,
        PrintedLabelField.carbohydrates,
        PrintedLabelField.totalCarbohydrates,
        PrintedLabelField.netCarbohydrates,
        PrintedLabelField.fat,
        PrintedLabelField.fiber,
        PrintedLabelField.sugar,
      }.contains(field) &&
      value.inMassUnit(PrintedLabelUnit.grams)! > 2000) {
    return null;
  }
  if (const {
    PrintedLabelField.potassium,
    PrintedLabelField.calcium,
    PrintedLabelField.magnesium,
  }.contains(field)) {
    final milligrams = value.inMassUnit(PrintedLabelUnit.milligrams);
    if (milligrams == null || milligrams > 1000000) return null;
  }
  if (field == PrintedLabelField.sodium) {
    try {
      value.sodiumUnit!.toMilligrams(amount);
    } on FormatException {
      return null;
    }
  }
  return value;
}
