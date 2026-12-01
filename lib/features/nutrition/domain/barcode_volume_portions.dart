import 'unified_food.dart';

const offBarcodeBasisContract = 'bil-off-basis-v1';
const offBarcodeSourceLabel = 'Open Food Facts';

String offBarcodeFoodId(String barcode, {required bool volume}) =>
    volume ? 'off-volume:$barcode' : 'off-mass:$barcode';

bool isLegacyOffBarcodeFood({
  required String id,
  required String barcode,
  required String? source,
}) => id == 'off:$barcode' && source == offBarcodeSourceLabel;

/// An OFF nutrition basis explicitly declared per 100 mL. Label serving and
/// package size may be absent, independently of each other.
class BarcodeVolumePortions {
  const BarcodeVolumePortions._({this.servingMl, this.packageMl});

  factory BarcodeVolumePortions.fromFields({
    Object? serving,
    Object? servingUnit,
    Object? package,
    Object? packageUnit,
  }) => BarcodeVolumePortions._(
    servingMl: _milliliters(serving, servingUnit),
    packageMl: _milliliters(package, packageUnit),
  );

  static const basis = FoodServing(amount: 100, unit: 'ml', grams: 0);

  final double? servingMl;
  final double? packageMl;

  static bool hasFoodBasis(UnifiedFood food, String barcode) {
    final calories = food.knownValue(FoodNutrient.calories);
    return food.id == offBarcodeFoodId(barcode, volume: true) &&
        food.barcode == barcode &&
        food.sourceLabel == offBarcodeSourceLabel &&
        food.name.trim().isNotEmpty &&
        !food.isCustom &&
        food.serving.amount == basis.amount &&
        food.serving.unit == basis.unit &&
        food.serving.grams == basis.grams &&
        calories != null &&
        calories.isFinite &&
        calories >= 0;
  }

  static double? _milliliters(Object? amount, Object? unit) {
    if (unit != basis.unit || amount is! num) return null;
    final value = amount.toDouble();
    return value.isFinite && value > 0 && value <= 100000 ? value : null;
  }
}
