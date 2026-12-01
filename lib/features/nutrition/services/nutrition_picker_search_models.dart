import '../../../data/database/app_database.dart';
import '../../../data/database/food_basis_evidence.dart';
import '../domain/unified_food.dart';
import '../repositories/catalog_food_preview.dart';
import 'food_runtime_search_models.dart';

class NutritionPreviewSearchResult {
  const NutritionPreviewSearchResult({
    required this.rows,
    required this.source,
    this.trustedNetworkUnavailable = false,
  });

  NutritionPreviewSearchResult.fromLegacy(FoodRuntimeSearchResult result)
    : rows = result.foods
          .map(SavedNutritionPickerRow.new)
          .toList(growable: false),
      source = result.source,
      trustedNetworkUnavailable = result.trustedNetworkUnavailable;

  final List<NutritionPickerSearchRow> rows;
  final FoodRuntimeSearchSource source;
  final bool trustedNetworkUnavailable;

  bool get degraded =>
      source == FoodRuntimeSearchSource.localFallback ||
      trustedNetworkUnavailable;
}

List<NutritionPickerSearchRow> mergeRetainedNutritionPreviewRows(
  Iterable<NutritionPickerSearchRow> incoming,
  Iterable<NutritionPickerSearchRow> retained, {
  required int limit,
}) {
  final seen = <String>{};
  return <NutritionPickerSearchRow>[...incoming, ...retained]
      .where((row) {
        if (row case SavedNutritionPickerRow(:final food)) {
          if (food.deletedAt != null) return false;
        }
        return seen.add(row.id);
      })
      .take(limit)
      .toList(growable: false);
}

/// A selectable search display. Only [SavedNutritionPickerRow] has a local ID.
sealed class NutritionPickerSearchRow {
  const NutritionPickerSearchRow({
    required this.id,
    required this.name,
    required this.arabicName,
    required this.category,
    required this.keywords,
    required this.servingSize,
    required this.servingUnit,
    required this.sourceLabel,
    required this.verified,
    required this.isCustom,
  });

  final String id;
  final String name;
  final String? arabicName;
  final String? category;
  final List<String> keywords;
  final double servingSize;
  final String servingUnit;
  final String sourceLabel;
  final bool verified;
  final bool isCustom;

  double? knownValue(FoodNutrient nutrient);
}

final class SavedNutritionPickerRow extends NutritionPickerSearchRow {
  SavedNutritionPickerRow(this.food)
    : super(
        id: food.uuid,
        name: food.name,
        arabicName: food.arabicName,
        category: food.category,
        keywords: food.keywords.split(','),
        servingSize: food.servingSize,
        servingUnit: food.servingUnit,
        sourceLabel: food.source,
        verified: food.verified,
        isCustom: food.isCustom,
      );

  final Food food;

  @override
  double? knownValue(FoodNutrient nutrient) =>
      FoodBasisEvidence.read(food).value(nutrient);
}

final class CatalogNutritionPickerRow extends NutritionPickerSearchRow {
  CatalogNutritionPickerRow(this.preview)
    : super(
        id: preview.id,
        name: preview.name,
        arabicName: preview.arabicName,
        category: preview.category,
        keywords: preview.keywords,
        servingSize: preview.serving.amount,
        servingUnit: preview.serving.unit,
        sourceLabel: preview.sourceLabel,
        verified: preview.verified,
        isCustom: false,
      );

  final CatalogFoodPreview preview;

  @override
  double? knownValue(FoodNutrient nutrient) => switch (nutrient) {
    FoodNutrient.calories => preview.calories,
    FoodNutrient.protein => preview.protein,
    FoodNutrient.carbohydrates => preview.carbohydrates,
    FoodNutrient.fat => preview.fat,
    _ => null,
  };
}

final class RemoteNutritionPickerRow extends NutritionPickerSearchRow {
  RemoteNutritionPickerRow(this.food, {this.authenticatedOwnerId})
    : super(
        id: food.id,
        name: food.name,
        arabicName: food.arabicName,
        category: food.category,
        keywords: food.keywords,
        servingSize: food.serving.amount,
        servingUnit: food.serving.unit,
        sourceLabel: food.sourceLabel,
        verified: food.verified,
        isCustom: food.isCustom,
      );

  final UnifiedFood food;
  final String? authenticatedOwnerId;

  @override
  double? knownValue(FoodNutrient nutrient) => food.knownValue(nutrient);
}

/// An authenticated USDA lookup result whose nutrition is fetched on selection.
final class DeferredTrustedNutritionPickerRow extends NutritionPickerSearchRow {
  DeferredTrustedNutritionPickerRow({
    required this.fdcId,
    required this.ownerId,
    required this.locale,
    required String name,
    required String? arabicName,
    required String category,
    required List<String> keywords,
  }) : super(
         id: 'usda:$fdcId',
         name: name,
         arabicName: arabicName,
         category: category,
         keywords: keywords,
         servingSize: 100,
         servingUnit: 'g',
         sourceLabel: 'USDA FoodData Central',
         verified: false,
         isCustom: false,
       );

  final String fdcId;
  final String ownerId;
  final String locale;

  @override
  double? knownValue(FoodNutrient nutrient) => null;
}

enum HostedQaCatalogSource {
  usda('usda', 'usda', 'USDA FoodData Central', 'CC0'),
  openFoodFacts(
    'open_food_facts',
    'openfoodfacts',
    'Open Food Facts',
    'ODbL-1.0',
  ),
  sharedFood(
    'shared_food',
    'qa-shared-food',
    'Community food',
    'user-submitted',
  );

  const HostedQaCatalogSource(
    this.rpcName,
    this.idPrefix,
    this.label,
    this.license,
  );

  final String rpcName;
  final String idPrefix;
  final String label;
  final String license;
}

final class HostedQaNutritionPickerRow extends NutritionPickerSearchRow {
  HostedQaNutritionPickerRow({
    required this.catalogSource,
    required this.sourceId,
    required this.versionToken,
    required this.ownerId,
    required this.country,
    required this.barcode,
    required String name,
    required String? arabicName,
    required this.energyKcal,
    this.reportedName,
    this.servingLabel,
    double servingGrams = 100,
  }) : super(
         id: catalogSource == HostedQaCatalogSource.sharedFood
             ? '$qaSharedFoodIdPrefix$sourceId:$versionToken'
             : '${catalogSource.idPrefix}:$sourceId',
         name: name,
         arabicName: arabicName,
         category: null,
         keywords: const [],
         servingSize: servingGrams,
         servingUnit: 'g',
         sourceLabel: catalogSource.label,
         verified: false,
         isCustom: false,
       );

  final HostedQaCatalogSource catalogSource;
  final String sourceId;
  final String versionToken;
  final String ownerId;
  final String? country;
  final String? barcode;
  final double energyKcal;
  final String? reportedName;
  final String? servingLabel;

  bool get isSharedFood => catalogSource == HostedQaCatalogSource.sharedFood;

  @override
  double? knownValue(FoodNutrient nutrient) =>
      nutrient == FoodNutrient.calories ? energyKcal : null;
}
