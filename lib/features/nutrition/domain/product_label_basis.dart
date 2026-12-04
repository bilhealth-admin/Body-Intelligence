/// The exact column the user selected on a printed nutrition label.
enum ProductLabelBasis {
  perServing(amount: 1, unit: 'serving'),
  per100Grams(amount: 100, unit: 'g'),
  per100Milliliters(amount: 100, unit: 'ml');

  const ProductLabelBasis({required this.amount, required this.unit});

  final double amount;
  final String unit;

  static bool isValidPrintedServingWeight(double? grams) =>
      grams != null && grams.isFinite && grams > 0 && grams <= 100000;

  /// The entire printed nutrient column belongs to this amount.
  /// A measured label serving uses the existing mass basis without scaling
  /// the nutrients. An unweighed count or volume keeps its declared basis.
  ({double amount, String unit}) storageBasis({double? printedServingGrams}) {
    if (this != perServing || printedServingGrams == null) {
      return (amount: amount, unit: unit);
    }
    if (!isValidPrintedServingWeight(printedServingGrams)) {
      throw const FormatException('Invalid printed serving weight.');
    }
    return (amount: printedServingGrams, unit: 'g');
  }
}

/// BIL stores one energy amount in kcal, whatever unit was printed.
enum ProductLabelEnergyUnit {
  kilocalories('kcal'),
  kilojoules('kJ');

  const ProductLabelEnergyUnit(this.label);

  final String label;

  double? toKilocalories(double? amount) {
    if (amount == null) return null;
    return this == kilojoules ? amount / 4.184 : amount;
  }
}

/// Only sodium values explicitly declared on the label enter this conversion.
enum ProductLabelSodiumUnit {
  milligrams('mg', 1),
  grams('g', 1000);

  const ProductLabelSodiumUnit(this.label, this._factor);

  final String label;
  final double _factor;

  double? toMilligrams(double? sodium) {
    if (sodium == null) return null;
    final milligrams = sodium * _factor;
    if (!milligrams.isFinite || milligrams < 0 || milligrams > 1000000) {
      throw const FormatException('Invalid printed sodium amount.');
    }
    return milligrams;
  }
}
