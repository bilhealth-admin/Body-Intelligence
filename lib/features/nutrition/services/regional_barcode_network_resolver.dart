import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import '../../../app/services/health_storage_directory_native.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/localization/app_localizations.dart';
import '../domain/barcode_volume_portions.dart';
import '../domain/unified_food.dart';
import '../domain/product_identity.dart';
import 'product_classifier.dart';

class RegionalBarcodeLookup {
  const RegionalBarcodeLookup({
    required this.food,
    this.product,
    this.ingredients,
    this.volume,
    required this.source,
    required this.fromCache,
    this.unavailable = false,
  });

  final UnifiedFood? food;
  final ProductIdentity? product;
  final String? ingredients;
  final BarcodeVolumePortions? volume;
  final String source;
  final bool fromCache;
  final bool unavailable;
}

/// Optional online enrichment after every trusted local barcode source fails.
///
/// Open Food Facts is queried first because it is barcode-oriented and commonly
/// contains products from multiple countries. USDA remains an optional branded
/// enrichment path when BIL_USDA_API_KEY is configured server-side. The key is
/// never shipped in Flutter. Successful responses are cached locally for
/// future offline use.
class RegionalBarcodeNetworkResolver {
  const RegionalBarcodeNetworkResolver({
    this.productClassifier = const ProductClassifier(),
  });

  final ProductClassifier productClassifier;

  Future<RegionalBarcodeLookup> resolve(String barcode) async {
    final cachedResult = await _readCache(barcode);
    final cached = cachedResult?.food;
    final cachedProduct = await _readProductCache(barcode);
    // A previous build could persist a product name before nutrition was
    // available. Do not let that lossy row short-circuit the authoritative
    // gateway: try to enrich it first. A complete cached row is still safe to
    // use offline and avoids an unnecessary network request.
    final cachedHasCompleteCore =
        cached != null && _hasCompleteCoreNutrition(cached);
    final cachedHasIngredients =
        cachedProduct?.ingredients?.trim().isNotEmpty == true;
    if (cached != null && cachedHasCompleteCore && cachedHasIngredients) {
      // Keep provider identity/ingredient text alongside the nutrition cache.
      // Older installs may not have a product sidecar; the food remains valid
      // and simply omits the optional provider text in that case.
      return RegionalBarcodeLookup(
        food: cached,
        volume: cachedResult?.volume,
        product:
            cachedProduct ??
            ProductIdentity(
              barcode: barcode,
              kind: ProductKind.food,
              name: cached.name,
              arabicName: cached.arabicName,
              source: 'regional-cache',
              confidence: ProductIdentityConfidence.medium,
            ),
        ingredients: cachedProduct?.ingredients,
        source: 'regional-cache',
        fromCache: true,
      );
    }
    final trusted = await _bilBackend(
      barcode,
      AppLocalizations.activeLocale.toLanguageTag(),
    );
    if (trusted.product case final product?) {
      final food = trusted.food;
      if (food != null) await _writeCache(barcode, food, trusted.volume);
      // The product sidecar carries ingredients and provider identity for both
      // nutrition-complete and name-only responses. This prevents a later
      // cached lookup from regressing to a bare product name.
      await _writeProductCache(product);
      return trusted;
    }

    // Preserve a stale cached identity only as an offline fallback. The
    // authority layer can then show the product review state instead of
    // claiming that the barcode was never recognized.
    if (cached != null) {
      return RegionalBarcodeLookup(
        food: cached,
        volume: cachedResult?.volume,
        product:
            cachedProduct ??
            ProductIdentity(
              barcode: barcode,
              kind: ProductKind.food,
              name: cached.name,
              arabicName: cached.arabicName,
              source: 'regional-cache-stale',
              confidence: ProductIdentityConfidence.low,
            ),
        ingredients: cachedProduct?.ingredients,
        source: 'regional-cache-stale',
        fromCache: true,
      );
    }

    if (cachedProduct != null) {
      return RegionalBarcodeLookup(
        food: null,
        product: cachedProduct,
        ingredients: cachedProduct.ingredients,
        source: 'regional-product-cache',
        fromCache: true,
      );
    }

    return trusted;
  }

  static const _gatewayUnavailable = RegionalBarcodeLookup(
    food: null,
    source: 'barcode-gateway-unavailable',
    fromCache: false,
    unavailable: true,
  );

  Future<RegionalBarcodeLookup> _bilBackend(
    String barcode,
    String localeTag,
  ) async {
    try {
      final request = Supabase.instance.client.functions.invoke(
        'barcode-lookup',
        body: <String, Object?>{'gtin': barcode, 'locale': localeTag},
      );
      final response = await request.timeout(const Duration(seconds: 20));
      return _decodeGateway(response.status, response.data, barcode, localeTag);
    } on FunctionException catch (error) {
      return _decodeGateway(error.status, error.details, barcode, localeTag);
    } on Object {
      return _gatewayUnavailable;
    }
  }

  RegionalBarcodeLookup _decodeGateway(
    int status,
    Object? data,
    String barcode,
    String localeTag,
  ) {
    try {
      if (data is! Map || data['gtin'] != barcode) return _gatewayUnavailable;
      if (status == 404 && data['status'] == 'unresolved') {
        return const RegionalBarcodeLookup(
          food: null,
          source: 'not-found',
          fromCache: false,
        );
      }
      if (status != 200) return _gatewayUnavailable;
      final root = Map<String, dynamic>.from(data);
      final payloadRaw = root['payload'];
      if (root['status'] != 'found' || payloadRaw is! Map) {
        return _gatewayUnavailable;
      }
      final payload = Map<String, dynamic>.from(payloadRaw);
      if (payload['gtin'] != null && payload['gtin'] != barcode) {
        return _gatewayUnavailable;
      }
      final languageCode = localeTag.toLowerCase().split(RegExp('[-_]')).first;
      final names = payload['names'] is Map
          ? Map<String, dynamic>.from(payload['names'] as Map)
          : const <String, dynamic>{};
      final localizedName = names[languageCode]?.toString().trim() ?? '';
      final name = localizedName.isNotEmpty
          ? localizedName
          : payload['name']?.toString().trim() ?? '';
      if (name.isEmpty) return _gatewayUnavailable;

      final provider =
          payload['provider']?.toString() ??
          root['source']?.toString() ??
          'bil';
      final safeOffBasis =
          provider == 'open_facts' &&
              payload['nutrition_basis_contract'] == offBarcodeBasisContract
          ? payload['nutrition_basis']
          : null;
      final volume = safeOffBasis == '100ml'
          ? BarcodeVolumePortions.fromFields(
              serving: payload['serving_size'],
              servingUnit: payload['serving_unit'],
              package: payload['package_size'],
              packageUnit: payload['package_unit'],
            )
          : null;
      var kind = provider == 'usda'
          ? ProductKind.food
          : productClassifier.classify(payload, name);
      // Open Food Facts sometimes labels a genuine edible item as the generic
      // `product`. If it supplies an energy value, the payload is safe to
      // materialize as nutrition-backed food; retain the classifier for all
      // non-nutrition records (cosmetics, medicine, household, etc.).
      if (provider == 'open_facts' &&
          kind == ProductKind.generalProduct &&
          (safeOffBasis == '100g' || volume != null) &&
          _hasEnergyNutrient(
            payload[volume == null ? 'nutrients' : 'volume_nutrients'],
          )) {
        kind = ProductKind.food;
      }
      final identity = ProductIdentity(
        barcode: barcode,
        kind: kind,
        name: name,
        arabicName:
            names['ar']?.toString().trim() ??
            payload['arabic_name']?.toString().trim(),
        brand: payload['brand']?.toString().trim(),
        source: provider == 'open_facts'
            ? 'Open Facts universal catalog'
            : 'BIL verified barcode gateway — USDA',
        confidence: payload['product_type'] != null || provider == 'usda'
            ? ProductIdentityConfidence.high
            : ProductIdentityConfidence.medium,
        ingredients: _optionalText(payload['ingredients']),
      );
      final food = _foodFromGatewayPayload(
        barcode: barcode,
        payload: payload,
        identity: identity,
        provider: provider,
      );
      return RegionalBarcodeLookup(
        food: food,
        volume: food == null ? null : volume,
        product: identity,
        ingredients: identity.ingredients,
        source: 'bil-barcode-gateway',
        fromCache: false,
      );
    } on Object {
      return _gatewayUnavailable;
    }
  }

  RegionalBarcodeLookup decodeGatewayForTesting(
    int status,
    Object? data,
    String barcode,
  ) => _decodeGateway(status, data, barcode, 'en');

  UnifiedFood? _foodFromGatewayPayload({
    required String barcode,
    required Map<String, dynamic> payload,
    required ProductIdentity identity,
    required String provider,
  }) {
    if (!identity.hasNutritionUse) return null;
    final basis = payload['nutrition_basis'];
    final isOpenFacts = provider == 'open_facts';
    if (isOpenFacts &&
        (payload['nutrition_basis_contract'] != offBarcodeBasisContract ||
            (basis != '100g' && basis != '100ml'))) {
      return null;
    }
    final isVolume = isOpenFacts && basis == '100ml';
    final rawNutrients = payload[isVolume ? 'volume_nutrients' : 'nutrients'];
    final nutrientRows = rawNutrients is List
        ? rawNutrients
        : const <Object?>[];
    double? nutrient(
      String expected, [
      List<String> aliases = const <String>[],
    ]) {
      final accepted = <String>{
        expected,
        ...aliases,
      }.map(_normalizeNutrientName).toSet();
      for (final raw in nutrientRows) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        if (accepted.contains(_normalizeNutrientName(row['name']))) {
          final amount = _numeric(row['amount']);
          if (amount != null &&
              (!isVolume || (amount.isFinite && amount >= 0))) {
            return amount;
          }
        }
      }
      return null;
    }

    // Keep compatibility with older gateway/cache payloads that used compact
    // nutrient names (for example `calories`, `carbs`, or `fat`) instead of
    // the USDA labels emitted by the current function. Without this aliasing,
    // a perfectly valid barcode silently degraded to a name-only review.
    final calories = nutrient('Energy', const ['calories', 'energy_kcal']);
    if (calories == null) return null;
    final sourceLabel = isOpenFacts
        ? offBarcodeSourceLabel
        : 'BIL verified barcode gateway — USDA';
    return UnifiedFood(
      id: isOpenFacts
          ? offBarcodeFoodId(barcode, volume: isVolume)
          : 'usda:${payload['fdc_id'] ?? barcode}',
      name: identity.name,
      arabicName: identity.arabicName,
      barcode: barcode,
      category: identity.kind.name,
      keywords: <String>[
        if (identity.brand?.isNotEmpty == true) identity.brand!,
      ],
      serving: isVolume
          ? BarcodeVolumePortions.basis
          : const FoodServing(amount: 100, unit: 'g', grams: 100),
      nutrients: <FoodNutrient, NutrientAmount>{
        FoodNutrient.calories: _amount(calories),
        FoodNutrient.protein: _amount(nutrient('Protein', const ['proteins'])),
        FoodNutrient.carbohydrates: _amount(
          nutrient('Carbohydrate, by difference', const [
            'Carbohydrate',
            'Carbohydrates',
            'Carbs',
          ]),
        ),
        FoodNutrient.fat: _amount(
          nutrient('Total lipid (fat)', const ['Fat', 'Fats']),
        ),
        FoodNutrient.fiber: _amount(
          nutrient('Fiber, total dietary', const ['Fiber']),
        ),
        FoodNutrient.sugar: _amount(
          nutrient('Sugars, total', const ['Sugar', 'Sugars']),
        ),
        FoodNutrient.sodium: _amount(nutrient('Sodium, Na', const ['Sodium'])),
        FoodNutrient.potassium: _amount(
          nutrient('Potassium, K', const ['Potassium']),
        ),
        FoodNutrient.calcium: _amount(
          nutrient('Calcium, Ca', const ['Calcium']),
        ),
        FoodNutrient.magnesium: _amount(
          nutrient('Magnesium, Mg', const ['Magnesium']),
        ),
        FoodNutrient.phosphorus: _amount(
          nutrient('Phosphorus, P', const ['Phosphorus']),
        ),
        FoodNutrient.iron: _amount(nutrient('Iron, Fe', const ['Iron'])),
        FoodNutrient.vitaminC: _amount(
          nutrient('Vitamin C', const ['Vitamin C (ascorbic acid)']),
        ),
      },
      source: FoodDataSource.branded,
      sourceLabel: sourceLabel,
      verified: provider == 'usda',
      isCustom: false,
      updatedAt: DateTime.now(),
    );
  }

  NutrientAmount _amount(double? value) => value == null
      ? const NutrientAmount.missing()
      : NutrientAmount.known(value);

  bool _hasCompleteCoreNutrition(UnifiedFood food) => const <FoodNutrient>[
    FoodNutrient.calories,
    FoodNutrient.protein,
    FoodNutrient.carbohydrates,
    FoodNutrient.fat,
  ].every(food.hasEvidence);

  String _normalizeNutrientName(Object? value) => (value?.toString() ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  double? _numeric(Object? value) {
    if (value is num && value.isFinite) return value.toDouble();
    final parsed = double.tryParse(value?.toString().trim() ?? '');
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  Future<File> _cacheFile(String barcode) async {
    final root = await getProtectedApplicationSupportDirectory();
    final directory = Directory(p.join(root.path, 'regional_barcode_cache'));
    if (!await directory.exists()) await directory.create(recursive: true);
    return File(p.join(directory.path, '$barcode.json'));
  }

  Future<File> _productCacheFile(String barcode) async {
    final root = await getProtectedApplicationSupportDirectory();
    final directory = Directory(p.join(root.path, 'regional_product_cache'));
    if (!await directory.exists()) await directory.create(recursive: true);
    return File(p.join(directory.path, '$barcode.json'));
  }

  Future<ProductIdentity?> _readProductCache(String barcode) async {
    try {
      final file = await _productCacheFile(barcode);
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return null;
      return ProductIdentity(
        barcode: barcode,
        kind: ProductKind.values.byName(json['kind'] as String),
        name: json['name'] as String,
        arabicName: json['arabic_name'] as String?,
        brand: json['brand'] as String?,
        ingredients: json['ingredients'] as String?,
        source: json['source'] as String,
        confidence: ProductIdentityConfidence.values.byName(
          json['confidence'] as String,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeProductCache(ProductIdentity product) async {
    try {
      final file = await _productCacheFile(product.barcode);
      await file.writeAsString(
        jsonEncode({
          'schema_version': 1,
          'kind': product.kind.name,
          'name': product.name,
          'arabic_name': product.arabicName,
          'brand': product.brand,
          'ingredients': product.ingredients,
          'source': product.source,
          'confidence': product.confidence.name,
        }),
        flush: true,
      );
    } catch (_) {
      // Cache failure must never turn a successful identification into failure.
    }
  }

  Future<({UnifiedFood food, BarcodeVolumePortions? volume})?> _readCache(
    String barcode,
  ) async {
    try {
      final file = await _cacheFile(barcode);
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return null;
      return _foodFromCache(json, barcode);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(
    String barcode,
    UnifiedFood food,
    BarcodeVolumePortions? volume,
  ) async {
    try {
      final file = await _cacheFile(barcode);
      await file.writeAsString(
        jsonEncode(_foodToCache(food, volume)),
        flush: true,
      );
    } catch (_) {
      // Cache failure must never break barcode resolution.
    }
  }

  Map<String, Object?> _foodToCache(
    UnifiedFood food,
    BarcodeVolumePortions? volume,
  ) => <String, Object?>{
    'id': food.id,
    'name': food.name,
    'arabicName': food.arabicName,
    'barcode': food.barcode,
    'sourceLabel': food.sourceLabel,
    'verified': food.verified,
    if (food.sourceLabel == offBarcodeSourceLabel) ...{
      'nutrition_basis_contract': offBarcodeBasisContract,
      'nutrition_basis': volume == null ? '100g' : '100ml',
      'serving_ml': volume?.servingMl,
      'package_ml': volume?.packageMl,
    },
    'nutrients': <String, Object?>{
      for (final nutrient in FoodNutrient.values)
        nutrient.name: food.knownValue(nutrient),
    },
  };

  String? _optionalText(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  bool _hasEnergyNutrient(Object? rows) {
    if (rows is! List) return false;
    for (final raw in rows) {
      if (raw is! Map) continue;
      final row = Map<String, dynamic>.from(raw);
      if (!_normalizeNutrientName(row['name']).contains('energy') &&
          !_normalizeNutrientName(row['name']).contains('calor')) {
        continue;
      }
      final amount = _numeric(row['amount']);
      if (amount != null && amount > 0) return true;
    }
    return false;
  }

  ({UnifiedFood food, BarcodeVolumePortions? volume})? _foodFromCache(
    Map<String, dynamic> json,
    String barcode,
  ) {
    if (json['barcode'] != barcode) return null;
    final id = json['id'] as String;
    final sourceLabel = json['sourceLabel'] as String? ?? 'regional-cache';
    final isOff =
        sourceLabel == offBarcodeSourceLabel ||
        id.startsWith('off:') ||
        id.startsWith('off-mass:') ||
        id.startsWith('off-volume:');
    final isVolume = isOff && json['nutrition_basis'] == '100ml';
    if (isOff &&
        (sourceLabel != offBarcodeSourceLabel ||
            json['nutrition_basis_contract'] != offBarcodeBasisContract ||
            (json['nutrition_basis'] != '100g' && !isVolume) ||
            id != offBarcodeFoodId(barcode, volume: isVolume))) {
      return null;
    }

    final nutrients = json['nutrients'] is Map<String, dynamic>
        ? json['nutrients'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final food = UnifiedFood(
      id: id,
      name: json['name'] as String,
      arabicName: json['arabicName'] as String?,
      barcode: json['barcode'] as String?,
      category: 'regional branded',
      serving: isVolume
          ? BarcodeVolumePortions.basis
          : const FoodServing(amount: 100, unit: 'g', grams: 100),
      nutrients: <FoodNutrient, NutrientAmount>{
        for (final nutrient in FoodNutrient.values)
          nutrient: _amount(
            nutrients[nutrient.name] is num
                ? (nutrients[nutrient.name] as num).toDouble()
                : null,
          ),
      },
      source: FoodDataSource.branded,
      sourceLabel: sourceLabel,
      verified: json['verified'] == true,
      isCustom: false,
      updatedAt: DateTime.now(),
    );
    final volume = isVolume
        ? BarcodeVolumePortions.fromFields(
            serving: json['serving_ml'],
            servingUnit: BarcodeVolumePortions.basis.unit,
            package: json['package_ml'],
            packageUnit: BarcodeVolumePortions.basis.unit,
          )
        : null;
    return (food: food, volume: volume);
  }
}
