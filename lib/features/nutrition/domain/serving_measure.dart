import 'unified_food.dart';

/// A user-facing serving definition resolved to a stable gram amount.
class ServingMeasure {
  final String id;
  final String label;
  final double amount;
  final String unit;
  final double grams;
  final String? arabicLabel;
  final ({String marketCode, String citation})? attribution;

  const ServingMeasure({
    required this.id,
    required this.label,
    required this.amount,
    required this.unit,
    required this.grams,
    this.arabicLabel,
    this.attribution,
  });

  FoodServing get serving =>
      FoodServing(amount: amount, unit: unit, grams: grams);
}

/// A measured household serving for one specific food and source record.
bool isDocumentedUsdaCupReference(String reference) =>
    _documentedUsdaCupReference.hasMatch(reference);

final _documentedUsdaCupReference = RegExp(r'^usda:\d+:cup:\d+$');

const mobileCatalogFoodSource = 'bil-mobile-catalog';

bool isDocumentedMobileServingReference(String reference) =>
    _documentedMobileServingReference.hasMatch(reference);

final _documentedMobileServingReference = RegExp(
  r'^mobile:[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}:portion:[1-9][0-9]*$',
);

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
