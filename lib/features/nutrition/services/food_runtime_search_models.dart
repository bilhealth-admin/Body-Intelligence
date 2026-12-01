import '../../../data/database/app_database.dart';
import '../domain/barcode_volume_portions.dart';
import '../domain/product_identity.dart';
import '../repositories/unified_food_repository.dart';
import '../domain/unified_food.dart';

typedef MobileCatalogRepositoryResolver =
    Future<UnifiedFoodRepository?> Function();
typedef CommunityFoodSearchResolver =
    Future<List<UnifiedFood>> Function(String query, {int limit});

enum FoodRuntimeSearchSource { localOnly, catalogAndLocal, localFallback }

/// Fresh versions take priority while an interim source covers only part of
/// the result set. [retained] has already been filtered for this query.
List<Food> mergeRetainedFoodSearchRows(
  List<Food> incoming,
  List<Food> retained, {
  required int limit,
}) {
  final seen = <String>{};
  return incoming
      .followedBy(retained)
      .where((food) => food.deletedAt == null && seen.add(food.uuid))
      .take(limit)
      .toList(growable: false);
}

enum FoodRuntimeBarcodeStatus {
  invalid,
  found,
  identifiedProduct,
  notFound,
  degraded,
}

class FoodRuntimeBarcodeResult {
  final FoodRuntimeBarcodeStatus status;
  final List<Food> foods;
  final FoodRuntimeSearchSource source;
  final String normalizedBarcode;
  final ProductIdentity? product;
  final String? ingredients;
  final BarcodeVolumePortions? volume;

  const FoodRuntimeBarcodeResult({
    required this.status,
    required this.foods,
    required this.source,
    required this.normalizedBarcode,
    this.product,
    this.ingredients,
    this.volume,
  });

  bool get found => status == FoodRuntimeBarcodeStatus.found;
  bool get invalid => status == FoodRuntimeBarcodeStatus.invalid;
  bool get degraded => status == FoodRuntimeBarcodeStatus.degraded;
}

class FoodRuntimeSearchResult {
  final List<Food> foods;
  final FoodRuntimeSearchSource source;
  final bool trustedNetworkUnavailable;

  const FoodRuntimeSearchResult({
    required this.foods,
    required this.source,
    this.trustedNetworkUnavailable = false,
  });

  bool get catalogUsed => source == FoodRuntimeSearchSource.catalogAndLocal;

  bool get degraded =>
      source == FoodRuntimeSearchSource.localFallback ||
      trustedNetworkUnavailable;
}
