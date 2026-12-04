part of 'food_runtime_search_authority.dart';

extension _FoodRuntimeBarcodeResolution on FoodRuntimeSearchAuthority {
  Future<FoodRuntimeBarcodeResult> _resolveOnlineBarcode(String barcode) async {
    final unavailable = FoodRuntimeBarcodeResult(
      status: FoodRuntimeBarcodeStatus.degraded,
      foods: const <Food>[],
      source: FoodRuntimeSearchSource.localFallback,
      normalizedBarcode: barcode,
    );
    final RegionalBarcodeLookup remote;
    try {
      remote = await _networkBarcodeResolver.resolve(barcode);
    } on Object {
      return unavailable;
    }
    if (remote.unavailable) return unavailable;
    if (remote.product case final product?
        when FoodSearchNormalizer.normalizeBarcode(product.barcode) !=
            barcode) {
      return unavailable;
    }
    final food = remote.food;
    final identity = BarcodeIdentity.parse(barcode);

    final productAllowsFood =
        remote.product == null ||
        BarcodeFoodContract.canMaterializeProduct(remote.product);
    final volume = remote.volume;
    final acceptsVolume =
        food != null &&
        identity.isValid &&
        volume != null &&
        remote.product != null &&
        BarcodeVolumePortions.hasFoodBasis(food, barcode);
    if (food == null ||
        !productAllowsFood ||
        (volume != null
            ? !acceptsVolume
            : !BarcodeFoodContract.acceptsUnified(food, identity))) {
      if (remote.product != null) {
        return FoodRuntimeBarcodeResult(
          status: FoodRuntimeBarcodeStatus.identifiedProduct,
          foods: const <Food>[],
          source: FoodRuntimeSearchSource.catalogAndLocal,
          normalizedBarcode: barcode,
          product: remote.product,
          ingredients: remote.ingredients,
        );
      }
      if (food != null) return unavailable;
      return FoodRuntimeBarcodeResult(
        status: FoodRuntimeBarcodeStatus.notFound,
        foods: const <Food>[],
        source: FoodRuntimeSearchSource.localOnly,
        normalizedBarcode: barcode,
      );
    }

    try {
      final materialized = acceptsVolume
          ? await _localRepository.materializeBarcodeVolumeFood(food)
          : await _localRepository.materializeUnifiedFood(food);
      return FoodRuntimeBarcodeResult(
        status: FoodRuntimeBarcodeStatus.found,
        foods: <Food>[materialized],
        source: remote.fromCache
            ? FoodRuntimeSearchSource.localOnly
            : FoodRuntimeSearchSource.catalogAndLocal,
        normalizedBarcode: barcode,
        ingredients: remote.ingredients,
        volume: volume,
      );
    } on Object {
      return unavailable;
    }
  }
}
