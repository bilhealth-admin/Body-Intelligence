import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/environment/app_environment.dart';
import '../../../data/database/app_database.dart';
import '../../ads/services/admob_qa_configuration.dart';
import '../../ads/services/admob_qa_native_identity.dart';
import '../../community/services/community_owner_operation.dart';
import '../domain/barcode_identity.dart';
import '../domain/unified_food.dart';
import 'food_runtime_search_models.dart';
import 'food_search_request_scope.dart';
import 'nutrition_picker_search_models.dart';

/// Resolves catalog results through the isolated hosted QA Supabase project.
final class HostedQaFoodCatalogResolver {
  HostedQaFoodCatalogResolver._(
    this._client,
    this._ownerId,
    this._offCountry,
    this._verifyNativeIdentity,
    this._catalogEnabled,
    this._sharedEnabled,
  );

  static const _requested = bool.fromEnvironment('BIL_FOOD_HOSTED_QA_INDEX');
  static const _sharedRequested = bool.fromEnvironment('BIL_SHARED_FOOD_QA');
  static const _configuredCountry = String.fromEnvironment(
    'BIL_FOOD_HOSTED_QA_OFF_COUNTRY',
  );
  static const supportedOffCountries = {
    'AE',
    'BH',
    'EG',
    'JO',
    'KW',
    'OM',
    'QA',
    'SA',
  };
  static const previewRpc = 'bil_qa_search_food_catalog_previews';
  static const detailsRpc = 'bil_qa_get_food_catalog_details';
  static const sharedPreviewRpc = 'bil_shared_food_search_v1';
  static const sharedDetailsRpc = 'bil_shared_food_get_v1';
  static const _deadline = Duration(seconds: 6);
  static const _offAttributionPrefix = 'Open Food Facts · ODbL-1.0 · ';
  static final _decimalId = RegExp(r'^[0-9]{1,14}$');
  static final _sha256 = RegExp(r'^[a-f0-9]{64}$');
  static final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');
  static final _countryCode = RegExp(r'^[A-Z]{2}$');

  final SupabaseClient _client;
  final String _ownerId;
  final String? _offCountry;
  final Future<bool> Function() _verifyNativeIdentity;
  final bool _catalogEnabled;
  final bool _sharedEnabled;
  bool _nativeIdentityConfirmed = false;

  static HostedQaFoodCatalogResolver? forCurrentApp({
    required String? ownerId,
  }) {
    if ((!_requested && !_sharedRequested) ||
        !AppEnvironment.supabaseRuntimeReady) {
      return null;
    }
    return forCandidate(
      requested: _requested,
      sharedRequested: _sharedRequested,
      profile: AppEnvironment.profile,
      qa: AppEnvironment.adMobQa,
      client: Supabase.instance.client,
      ownerId: ownerId,
      country: _configuredCountry,
      verifyNativeIdentity: verifyAdMobQaNativeIdentity,
    );
  }

  /// Accepts only the approved hosted origin and the local authenticated
  /// database owner. Native identity is checked before dispatch, after startup.
  @visibleForTesting
  static HostedQaFoodCatalogResolver? forCandidate({
    required bool requested,
    bool sharedRequested = false,
    required EnvironmentProfile profile,
    required AdMobQaConfiguration qa,
    required SupabaseClient client,
    required String? ownerId,
    required String country,
    required Future<bool> Function() verifyNativeIdentity,
  }) {
    final origin = AppEnvironment.adMobQa.approvedManagedOrigin;
    if ((!requested && !sharedRequested) ||
        profile != EnvironmentProfile.testing ||
        !qa.enabled ||
        qa.approvedManagedOrigin != origin ||
        !_sameOrigin(qa.supabaseUrl, origin) ||
        !_sameOrigin(qa.isolatedBackendOrigin, origin) ||
        client.rest.url != '$origin/rest/v1' ||
        ownerId == null ||
        ownerId.isEmpty ||
        client.auth.currentSession?.user.id != ownerId) {
      return null;
    }
    final market = country.trim().toUpperCase();
    return HostedQaFoodCatalogResolver._(
      client,
      ownerId,
      supportedOffCountries.contains(market) ? market : null,
      verifyNativeIdentity,
      requested,
      sharedRequested,
    );
  }

  static bool _sameOrigin(String candidate, String origin) =>
      candidate == origin || candidate == '$origin/';

  bool matchesLocalOwner(String? localOwnerId) => localOwnerId == _ownerId;

  bool isPreviewOwnerCurrent(HostedQaNutritionPickerRow row) =>
      _nativeIdentityConfirmed &&
      _currentOwner &&
      row.ownerId == _ownerId &&
      (row.isSharedFood ? _sharedEnabled : _catalogEnabled) &&
      _countryFor(row.catalogSource) == row.country &&
      (row.catalogSource != HostedQaCatalogSource.openFoodFacts ||
          row.country != null);

  bool allowsCachedFood(Food food) {
    if (!food.source.startsWith(_offAttributionPrefix)) return true;
    final market = _offCountry;
    return market != null &&
        food.source.startsWith('$_offAttributionPrefix$market · ');
  }

  bool get _currentOwner => _client.auth.currentSession?.user.id == _ownerId;

  String? _countryFor(HostedQaCatalogSource source) =>
      source == HostedQaCatalogSource.openFoodFacts ? _offCountry : null;

  Future<bool> _confirmNativeIdentity() async {
    if (!_nativeIdentityConfirmed) {
      _nativeIdentityConfirmed = await _verifyNativeIdentity();
    }
    return _nativeIdentityConfirmed;
  }

  Future<NutritionPreviewSearchResult> searchPreviews(
    String query, {
    required int limit,
    required bool Function() isCurrent,
  }) async {
    const empty = NutritionPreviewSearchResult(
      rows: [],
      source: FoodRuntimeSearchSource.localOnly,
    );
    final phrase = query.trim();
    if (phrase.length < 2 ||
        phrase.length > 120 ||
        limit <= 0 ||
        !_currentOwner ||
        !isCurrent()) {
      return empty;
    }
    final boundedLimit = limit.clamp(1, 20);
    try {
      return await CommunityOwnerOperation.run(
        client: _client,
        ownerId: _ownerId,
        isCurrentOwner: isCurrent,
        action: (operation) async {
          if (!await _confirmNativeIdentity()) return empty;
          operation.check();
          final parts = await Future.wait([
            if (_catalogEnabled && _offCountry != null)
              _lookup(
                HostedQaCatalogSource.openFoodFacts,
                phrase,
                boundedLimit,
              ),
            if (_catalogEnabled)
              _lookup(HostedQaCatalogSource.usda, phrase, boundedLimit),
            if (_sharedEnabled)
              _lookup(
                HostedQaCatalogSource.sharedFood,
                phrase,
                boundedLimit.clamp(1, 4),
              ),
          ]);
          operation.check();
          final all = [for (final part in parts) ...part.rows];
          final shared = all.where((row) => row.isSharedFood).toList();
          final rows = [
            ...all
                .where((row) => !row.isSharedFood)
                .take(boundedLimit - shared.length),
            ...shared,
          ];
          return NutritionPreviewSearchResult(
            rows: rows,
            source: rows.isEmpty
                ? FoodRuntimeSearchSource.localOnly
                : FoodRuntimeSearchSource.catalogAndLocal,
            trustedNetworkUnavailable: parts.any((part) => part.unavailable),
          );
        },
      );
    } on CommunityOwnerOperationCancelled {
      return empty;
    }
  }

  /// Keeps the same auth visit alive through both network hydration and the
  /// committing local transaction. A sign-out and return retires the write.
  Future<T?> withSharedSelection<T>(
    HostedQaNutritionPickerRow row, {
    required bool Function() isCurrent,
    required Future<T?> Function(bool Function()) action,
  }) async {
    if (!row.isSharedFood || !isCurrent() || !isPreviewOwnerCurrent(row)) {
      return null;
    }
    try {
      return await CommunityOwnerOperation.run(
        client: _client,
        ownerId: _ownerId,
        isCurrentOwner: () => isCurrent() && isPreviewOwnerCurrent(row),
        action: (operation) => action(() => operation.isCurrent),
      );
    } on CommunityOwnerOperationCancelled {
      return null;
    }
  }

  Future<UnifiedFood?> resolvePreview(
    HostedQaNutritionPickerRow row, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() ||
        !isPreviewOwnerCurrent(row) ||
        !_validId(row.catalogSource, row.sourceId, row.barcode) ||
        (row.isSharedFood
            ? (int.tryParse(row.versionToken) ?? 0) <= 0
            : !_sha256.hasMatch(row.versionToken))) {
      return null;
    }
    try {
      return await CommunityOwnerOperation.run(
        client: _client,
        ownerId: _ownerId,
        isCurrentOwner: () => isCurrent() && isPreviewOwnerCurrent(row),
        action: (operation) async {
          final result = await FoodSearchRequestScope().runWhileCurrent(
            () => operation.isCurrent,
            () => _client
                .rpc(
                  row.isSharedFood ? sharedDetailsRpc : detailsRpc,
                  params: row.isSharedFood
                      ? {
                          'p_id': row.sourceId,
                          'p_version': int.parse(row.versionToken),
                        }
                      : {
                          'p_source': row.catalogSource.rpcName,
                          'p_source_id': row.sourceId,
                          'p_version_token': row.versionToken,
                          'p_country': row.country,
                        },
                )
                .timeout(_deadline),
          );
          operation.check();
          if (result is! List || result.length != 1 || result.single is! Map) {
            return null;
          }
          return _details(row, result.single as Map);
        },
      );
    } on Object {
      return null;
    }
  }

  Future<({List<HostedQaNutritionPickerRow> rows, bool unavailable})> _lookup(
    HostedQaCatalogSource source,
    String query,
    int limit,
  ) async {
    const failed = (rows: <HostedQaNutritionPickerRow>[], unavailable: true);
    final country = _countryFor(source);
    try {
      final result = await _client
          .rpc(
            source == HostedQaCatalogSource.sharedFood
                ? sharedPreviewRpc
                : previewRpc,
            params: {
              'p_query': query,
              if (source != HostedQaCatalogSource.sharedFood) ...{
                'p_source': source.rpcName,
                'p_country': country,
              },
              'p_limit': limit,
            },
          )
          .timeout(_deadline);
      if (result is! List) return failed;
      final rows = <HostedQaNutritionPickerRow>[];
      final identities = <String>{};
      var unavailable = false;
      for (final item in result) {
        final row = item is Map ? _preview(source, country, item) : null;
        if (row == null) {
          unavailable = true;
        } else if (identities.add(row.sourceId)) {
          rows.add(row);
          if (source == HostedQaCatalogSource.sharedFood &&
              rows.length >= limit) {
            break;
          }
        }
      }
      return (rows: rows, unavailable: unavailable);
    } on Object {
      return failed;
    }
  }

  HostedQaNutritionPickerRow? _preview(
    HostedQaCatalogSource source,
    String? country,
    Map row,
  ) {
    if (source == HostedQaCatalogSource.sharedFood) return _sharedPreview(row);
    final sourceId = row['source_id'];
    final version = row['version_token'];
    final name = _label(row['name']);
    final arabicName = _label(row['name_ar']);
    final barcode = _label(row['barcode']);
    final energy = _amount(row['energy_kcal_per_100g'], 900);
    if (row['catalog_source'] != source.rpcName ||
        sourceId is! String ||
        !_validId(source, sourceId, barcode) ||
        version is! String ||
        !_sha256.hasMatch(version) ||
        name == null ||
        energy == null) {
      return null;
    }
    return HostedQaNutritionPickerRow(
      catalogSource: source,
      sourceId: sourceId,
      versionToken: version,
      ownerId: _ownerId,
      country: country,
      barcode: barcode,
      name: name,
      arabicName: arabicName,
      energyKcal: energy,
    );
  }

  HostedQaNutritionPickerRow? _sharedPreview(Map row) {
    final id = row['id'];
    final version = row['version'];
    final name = _label(row['name']);
    final serving = _label(row['serving_label']);
    final grams = _amount(row['serving_grams'], double.infinity);
    final calories = _amount(row['calories_kcal'], double.infinity);
    if (id is! String ||
        !_uuid.hasMatch(id) ||
        version is! int ||
        version <= 0 ||
        name == null ||
        serving == null ||
        grams == null ||
        grams <= 0 ||
        calories == null ||
        !_validOptionalLabel(row['name_en']) ||
        !_validOptionalLabel(row['name_ar'])) {
      return null;
    }
    return HostedQaNutritionPickerRow(
      catalogSource: HostedQaCatalogSource.sharedFood,
      sourceId: id,
      versionToken: version.toString(),
      ownerId: _ownerId,
      country: null,
      barcode: null,
      name: _label(row['name_en']) ?? name,
      arabicName: _label(row['name_ar']),
      energyKcal: calories,
      reportedName: name,
      servingLabel: serving,
      servingGrams: grams,
    );
  }

  UnifiedFood? _sharedDetails(HostedQaNutritionPickerRow selected, Map detail) {
    final actual = _sharedPreview(detail);
    if (actual == null ||
        actual.id != selected.id ||
        actual.reportedName != selected.reportedName ||
        actual.name != selected.name ||
        actual.arabicName != selected.arabicName ||
        actual.servingLabel != selected.servingLabel ||
        actual.servingSize != selected.servingSize ||
        actual.energyKcal != selected.energyKcal) {
      return null;
    }
    final barcode = detail['barcode'];
    final market = detail['market_country'];
    if (barcode != null &&
        (barcode is! String ||
            !BarcodeIdentity.parse(barcode).isValid ||
            BarcodeIdentity.parse(barcode).digits != barcode)) {
      return null;
    }
    if (market != null &&
        (market is! String || !_countryCode.hasMatch(market))) {
      return null;
    }
    const fields = {
      FoodNutrient.protein: 'protein_g',
      FoodNutrient.carbohydrates: 'carbohydrate_g',
      FoodNutrient.fat: 'fat_g',
    };
    final nutrients = {
      FoodNutrient.calories: NutrientAmount.known(actual.energyKcal),
    };
    for (final field in fields.entries) {
      final raw = detail[field.value];
      if (raw == null) continue;
      final amount = _amount(raw, double.infinity);
      if (amount == null) return null;
      nutrients[field.key] = NutrientAmount.known(amount);
    }
    return UnifiedFood(
      id: actual.id,
      name: actual.name,
      arabicName: actual.arabicName,
      barcode: barcode as String?,
      serving: FoodServing(
        amount: actual.servingSize,
        unit: 'g',
        grams: actual.servingSize,
      ),
      nutrients: nutrients,
      source: FoodDataSource.unknown,
      sourceLabel: HostedQaCatalogSource.sharedFood.label,
      verified: false,
      isCustom: false,
    );
  }

  bool _validOptionalLabel(Object? value) =>
      value == null || _label(value) != null;

  UnifiedFood? _details(HostedQaNutritionPickerRow selected, Map detail) {
    if (selected.isSharedFood) return _sharedDetails(selected, detail);
    final actual = _preview(selected.catalogSource, selected.country, detail);
    final source = selected.catalogSource;
    final markets = detail['markets'];
    final sourceHash = detail['source_sha256'];
    final expectedUrl = source == HostedQaCatalogSource.usda
        ? 'https://fdc.nal.usda.gov/food-details/${selected.sourceId}/nutrients'
        : 'https://world.openfoodfacts.org/product/${selected.sourceId}';
    if (actual == null ||
        actual.id != selected.id ||
        actual.versionToken != selected.versionToken ||
        actual.name != selected.name ||
        actual.arabicName != selected.arabicName ||
        actual.barcode != selected.barcode ||
        actual.energyKcal != selected.energyKcal ||
        detail['serving_grams'] != 100 ||
        markets is! List ||
        !_matchesMarket(selected, markets) ||
        detail['attribution_url'] != expectedUrl ||
        detail['data_license'] != source.license ||
        _label(detail['source_release']) == null ||
        sourceHash is! String ||
        !_sha256.hasMatch(sourceHash)) {
      return null;
    }
    final protein = _amount(detail['protein_g_per_100g'], 100);
    final carbs = _amount(detail['carbohydrate_g_per_100g'], 100);
    final fat = _amount(detail['fat_g_per_100g'], 100);
    if (protein == null || carbs == null || fat == null) return null;

    return UnifiedFood(
      id: actual.id,
      name: actual.name,
      arabicName: actual.arabicName,
      barcode: actual.barcode,
      serving: const FoodServing(amount: 100, unit: 'g', grams: 100),
      nutrients: {
        FoodNutrient.calories: NutrientAmount.known(actual.energyKcal),
        FoodNutrient.protein: NutrientAmount.known(protein),
        FoodNutrient.carbohydrates: NutrientAmount.known(carbs),
        FoodNutrient.fat: NutrientAmount.known(fat),
      },
      source: source == HostedQaCatalogSource.usda
          ? FoodDataSource.foundation
          : FoodDataSource.branded,
      sourceLabel: source == HostedQaCatalogSource.openFoodFacts
          ? '$_offAttributionPrefix${selected.country} · $expectedUrl'
          : '${source.label} · ${source.license} · $expectedUrl',
      verified: source == HostedQaCatalogSource.usda,
      isCustom: false,
    );
  }

  bool _matchesMarket(HostedQaNutritionPickerRow row, List markets) =>
      row.catalogSource == HostedQaCatalogSource.usda
      ? markets.isEmpty
      : row.country != null && markets.contains(row.country);

  bool _validId(HostedQaCatalogSource source, String id, String? barcode) {
    if (source == HostedQaCatalogSource.sharedFood) {
      return _uuid.hasMatch(id) && barcode == null;
    }
    if (!_decimalId.hasMatch(id)) return false;
    return source == HostedQaCatalogSource.usda
        ? id[0] != '0' && barcode == null
        : barcode == id && BarcodeIdentity.parse(id).isValid;
  }

  String? _label(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  double? _amount(Object? value, double max) =>
      value is num && value.isFinite && value >= 0 && value <= max
      ? value.toDouble()
      : null;
}
