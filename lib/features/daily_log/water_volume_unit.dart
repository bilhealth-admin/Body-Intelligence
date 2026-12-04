import 'package:intl/intl.dart';

enum WaterVolumeUnit {
  milliliters(1, '0', [250, 350, 500]),
  liters(1000, '0.###', [0.25, 0.35, 0.5]),
  usFluidOunces(29.5735295625, '0.##', [8, 12, 16]);

  const WaterVolumeUnit(this.millilitersPerUnit, this._pattern, this.presets);

  final double millilitersPerUnit;
  final String _pattern;
  final List<double> presets;

  int? toMilliliters(double? amount) {
    if (amount == null || !amount.isFinite || amount <= 0) return null;
    final milliliters = amount * millilitersPerUnit;
    if (milliliters > 5000) return null;
    final rounded = milliliters.round();
    return rounded == 0 ? null : rounded;
  }

  String formatAmount(double amount, String locale) =>
      NumberFormat(_pattern, locale).format(amount);

  String formatMilliliters(int value, String locale) =>
      formatAmount(value / millilitersPerUnit, locale);
}
