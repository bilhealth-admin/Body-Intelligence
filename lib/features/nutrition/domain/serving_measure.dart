import 'unified_food.dart';

/// A user-facing serving definition resolved to a stable gram amount.
class ServingMeasure {
  final String id;
  final String label;
  final double amount;
  final String unit;
  final double grams;

  const ServingMeasure({
    required this.id,
    required this.label,
    required this.amount,
    required this.unit,
    required this.grams,
  });

  FoodServing get serving =>
      FoodServing(amount: amount, unit: unit, grams: grams);
}

/// A measured household serving for one specific food and source record.
bool isDocumentedUsdaCupReference(String reference) =>
    _documentedUsdaCupReference.hasMatch(reference);

final _documentedUsdaCupReference = RegExp(r'^usda:\d+:cup:\d+$');

/// The measured serving is tied to its original catalog record.
typedef DocumentedFoodCountServing = ({
  String foodId,
  String foodName,
  String foodSource,
  String catalogVersion,
  ServingMeasure measure,
});

typedef DocumentedFoodCountSelection = ({
  DocumentedFoodCountServing serving,
  double count,
});
