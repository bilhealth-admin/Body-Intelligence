import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/localization/app_localizations.dart';
import '../../community/services/community_owner_operation.dart';
import '../domain/unified_food.dart';
import 'food_presentation_localizer.dart';
import 'food_search_assistance.dart';
import 'food_search_normalizer.dart';
import 'food_search_request_scope.dart';
import 'nutrition_picker_search_models.dart';

/// Network enrichment was attempted but no usable provider response arrived.
final class TrustedFoodSearchUnavailable implements Exception {
  const TrustedFoodSearchUnavailable();
}

/// Trusted server-side enrichment for translated or locally unmatched queries.
///
/// The USDA key stays in the Edge Function environment. A successful row is
/// materialized by [FoodRuntimeSearchAuthority], so the same food remains
/// available through the normal local/offline path afterwards.
class TrustedFoodNetworkSearchResolver {
  const TrustedFoodNetworkSearchResolver({
    this.remotePreviewsEnabled = const bool.fromEnvironment(
      'BIL_FOOD_REMOTE_COMPACT_PREVIEWS',
    ),
    SupabaseClient? previewClient,
  }) : _previewClient = previewClient;

  static const _assistance = FoodSearchAssistance();
  static final _fdcIdPattern = RegExp(r'^[1-9][0-9]{0,15}$');
  final bool remotePreviewsEnabled;
  final SupabaseClient? _previewClient;

  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async {
    final normalizedQuery = query.trim();
    if (normalizedQuery.length < 2 || limit <= 0) {
      return const <UnifiedFood>[];
    }

    final Supabase supabase;
    try {
      supabase = Supabase.instance;
    } on AssertionError {
      return const <UnifiedFood>[];
    }
    if (!supabase.isInitialized) return const <UnifiedFood>[];

    try {
      final client = supabase.client;
      var session = client.auth.currentSession;
      // Supabase initialization and the auth store restore run in parallel
      // during the startup handoff. Do not turn that short window into a
      // permanent empty search result on a freshly opened Daily Log.
      if (session == null) {
        try {
          await client.auth.onAuthStateChange
              .firstWhere(
                (state) =>
                    state.event == AuthChangeEvent.initialSession ||
                    state.session != null,
              )
              .timeout(const Duration(seconds: 2));
        } on Object {
          // Offline/no-session startup is still a valid local-only state.
        }
        session = client.auth.currentSession;
      }
      if (session == null) return const <UnifiedFood>[];
      // A restored OAuth/Apple session can still be present locally after its
      // access token expires. Refresh before invoking the protected Edge
      // Function so a stale token cannot turn a valid cloud search into a
      // silent empty result.
      if (session.isExpired) {
        final refreshed = await client.auth.refreshSession();
        if (refreshed.session == null) return const <UnifiedFood>[];
      }
      final interfaceLocale = AppLocalizations.activeLocale.toLanguageTag();
      final queryLocale = FoodPresentationLocalizer.resultLocaleForQuery(
        query: normalizedQuery,
        interfaceLocaleTag: interfaceLocale,
      );
      final searchHint = _englishSearchHint(normalizedQuery);
      final response = await client.functions
          .invoke(
            'food-search',
            body: <String, Object?>{
              'query': normalizedQuery,
              'limit': limit.clamp(1, 20),
              'locale': queryLocale,
              ...?(searchHint == null
                  ? null
                  : <String, Object?>{'search_hint': searchHint}),
            },
          )
          // The Edge Function may spend up to 2.5 seconds translating before
          // its bounded 8-second USDA request, in addition to auth and quota
          // checks. Keep the client deadline above that complete server path.
          .timeout(const Duration(seconds: 16));
      return _decodeResponse(response.status, response.data, limit: limit);
    } on FunctionException catch (error) {
      return _decodeResponse(error.status, error.details, limit: limit);
    } on TrustedFoodSearchUnavailable {
      rethrow;
    } on Object {
      throw const TrustedFoodSearchUnavailable();
    }
  }

  Future<List<NutritionPickerSearchRow>> searchPreviews(
    String query, {
    int limit = 10,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return const [];
    if (!remotePreviewsEnabled) {
      final foods = await search(query, limit: limit);
      return isCurrent()
          ? foods
                .map<NutritionPickerSearchRow>(RemoteNutritionPickerRow.new)
                .toList(growable: false)
          : const [];
    }
    return searchCompactPreviews(
      query,
      limit: limit,
      isCurrent: isCurrent,
      allowLegacyEnvelope: true,
    );
  }

  /// Search without loading detailed nutrition. The picker can open details
  /// later through [resolvePreview], once the user selects an exact ID.
  Future<List<NutritionPickerSearchRow>> searchCompactPreviews(
    String query, {
    int limit = 10,
    required bool Function() isCurrent,
    bool allowLegacyEnvelope = false,
  }) async {
    final normalizedQuery = query.trim();
    if (!isCurrent() || normalizedQuery.length < 2 || limit <= 0) {
      return const [];
    }
    if (!remotePreviewsEnabled) throw const TrustedFoodSearchUnavailable();
    final client = _compactClient();
    if (client == null) return const [];
    try {
      final owner = await _restorePreviewOwner(client);
      if (owner == null || !isCurrent()) return const [];
      final locale = FoodPresentationLocalizer.resultLocaleForQuery(
        query: normalizedQuery,
        interfaceLocaleTag: AppLocalizations.activeLocale.toLanguageTag(),
      );
      final hint = _englishSearchHint(normalizedQuery);
      return await CommunityOwnerOperation.run(
        client: client,
        ownerId: owner,
        isCurrentOwner: isCurrent,
        action: (operation) async {
          if (!await _refreshPreviewSession(client, operation)) return const [];
          final response = await _invokeCompact(client, {
            'mode': 'preview',
            'query': normalizedQuery,
            'limit': limit.clamp(1, 20),
            'locale': locale,
            if (hint != null) 'search_hint': hint,
          });
          operation.check();
          return _decodePreviews(
            response.status,
            response.data,
            limit: limit.clamp(1, 20),
            owner: owner,
            locale: locale,
            allowLegacyEnvelope: allowLegacyEnvelope,
          );
        },
      );
    } on CommunityOwnerOperationCancelled {
      return const [];
    } on Object {
      if (!isCurrent()) return const [];
      throw const TrustedFoodSearchUnavailable();
    }
  }

  bool isPreviewOwnerCurrent(String ownerId) =>
      remotePreviewsEnabled &&
      _compactClient()?.auth.currentSession?.user.id == ownerId;

  Future<UnifiedFood?> resolvePreview(
    DeferredTrustedNutritionPickerRow row, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() ||
        !isPreviewOwnerCurrent(row.ownerId) ||
        !_validFdcId(row.fdcId)) {
      return null;
    }
    final client = _compactClient()!;
    try {
      return await CommunityOwnerOperation.run(
        client: client,
        ownerId: row.ownerId,
        isCurrentOwner: isCurrent,
        action: (operation) async {
          if (!await _refreshPreviewSession(client, operation)) return null;
          final response = await FoodSearchRequestScope().runWhileCurrent(
            () => operation.isCurrent,
            () => _invokeCompact(client, {
              'mode': 'details',
              'fdc_id': row.fdcId,
              'locale': row.locale,
            }),
          );
          operation.check();
          return _decodeDetails(response.status, response.data, row.fdcId);
        },
      );
    } on CommunityOwnerOperationCancelled {
      return null;
    } on Object {
      if (!isCurrent() || !isPreviewOwnerCurrent(row.ownerId)) return null;
      throw const TrustedFoodSearchUnavailable();
    }
  }

  SupabaseClient? _compactClient() {
    if (_previewClient != null) return _previewClient;
    try {
      final supabase = Supabase.instance;
      return supabase.isInitialized ? supabase.client : null;
    } on AssertionError {
      return null;
    }
  }

  Future<String?> _restorePreviewOwner(SupabaseClient client) async {
    if (client.auth.currentSession == null) {
      try {
        await client.auth.onAuthStateChange
            .firstWhere(
              (state) =>
                  state.event == AuthChangeEvent.initialSession ||
                  state.session != null,
            )
            .timeout(const Duration(seconds: 2));
      } on Object {
        // No authenticated session keeps this search local-only.
      }
    }
    final owner = client.auth.currentSession?.user.id;
    return owner == null || owner.isEmpty ? null : owner;
  }

  Future<bool> _refreshPreviewSession(
    SupabaseClient client,
    CommunityOwnerOperation operation,
  ) async {
    final session = client.auth.currentSession;
    if (session == null || session.user.id != operation.ownerId) return false;
    if (session.isExpired) {
      final result = await client.auth.refreshSession();
      if (result.session?.user.id != operation.ownerId) return false;
    }
    operation.check();
    return true;
  }

  Future<({int status, Object? data})> _invokeCompact(
    SupabaseClient client,
    Map<String, Object?> body,
  ) async {
    try {
      final response = await client.functions
          .invoke('food-search', body: body)
          .timeout(const Duration(seconds: 16));
      return (status: response.status, data: response.data);
    } on FunctionException catch (error) {
      return (status: error.status, data: error.details);
    }
  }

  List<NutritionPickerSearchRow> _decodePreviews(
    int status,
    Object? body, {
    required int limit,
    required String owner,
    required String locale,
    required bool allowLegacyEnvelope,
  }) {
    if (body is! Map) throw const TrustedFoodSearchUnavailable();
    if (body['mode'] == null) {
      if (!allowLegacyEnvelope) throw const TrustedFoodSearchUnavailable();
      // The pre-preview deployment ignores the opt-in key and returns its
      // ordinary result. Reuse that response without making a second request.
      return _decodeResponse(status, body, limit: limit)
          .map<NutritionPickerSearchRow>(
            (food) =>
                RemoteNutritionPickerRow(food, authenticatedOwnerId: owner),
          )
          .toList(growable: false);
    }
    final rows = body['foods'];
    if (body['mode'] != 'preview' ||
        body['source'] != 'usda' ||
        rows is! List) {
      throw const TrustedFoodSearchUnavailable();
    }
    if ((status == 404 || status == 200) &&
        body['status'] == 'unresolved' &&
        rows.isEmpty) {
      return const [];
    }
    if (status != 200 || body['status'] != 'found') {
      throw const TrustedFoodSearchUnavailable();
    }

    final previews = <NutritionPickerSearchRow>[];
    final seenIds = <String>{};
    for (final row in rows) {
      if (row is! Map || row['provider'] != 'usda') continue;
      final id = row['fdc_id'];
      final name = _text(row['name']);
      if (id is! String ||
          !_validFdcId(id) ||
          name.isEmpty ||
          !seenIds.add(id)) {
        continue;
      }
      final brand = _text(row['brand']);
      final category = _text(row['data_type']);
      final localizedName = _text(row['localized_name']);
      final localizedLocale = _text(row['localized_locale']);
      _registerTrustedLabel(name, localizedLocale, localizedName);
      previews.add(
        DeferredTrustedNutritionPickerRow(
          fdcId: id,
          ownerId: owner,
          locale: locale,
          name: name,
          arabicName:
              localizedLocale.split(RegExp('[-_]')).first.toLowerCase() == 'ar'
              ? _optionalText(localizedName)
              : null,
          category: category.isEmpty ? 'USDA food' : category,
          keywords: [if (brand.isNotEmpty) brand],
        ),
      );
      if (previews.length >= limit) break;
    }
    if (previews.isEmpty) throw const TrustedFoodSearchUnavailable();
    return previews;
  }

  UnifiedFood? _decodeDetails(int status, Object? body, String expectedId) {
    if (body is! Map || body['mode'] != 'details' || body['source'] != 'usda') {
      throw const TrustedFoodSearchUnavailable();
    }
    final row = body['food'];
    if (status == 404 && body['status'] == 'unresolved' && row == null) {
      return null;
    }
    if (status != 200 ||
        body['status'] != 'found' ||
        row is! Map ||
        row['provider'] != 'usda' ||
        row['fdc_id'] != expectedId) {
      throw const TrustedFoodSearchUnavailable();
    }
    final food = _toFood(
      Map<String, dynamic>.from(row),
      allowFoundationEnergy: true,
    );
    if (food == null || food.id != 'usda:$expectedId') {
      throw const TrustedFoodSearchUnavailable();
    }
    return food;
  }

  bool _validFdcId(String value) {
    if (!_fdcIdPattern.hasMatch(value)) return false;
    final id = int.tryParse(value);
    return id != null && id <= 9007199254740991;
  }

  List<UnifiedFood> _decodeResponse(
    int status,
    Object? body, {
    required int limit,
  }) {
    if (body is Map) {
      final rows = body['foods'];
      if ((status == 404 || status == 200) &&
          body['status'] == 'unresolved' &&
          rows is List &&
          rows.isEmpty) {
        return const <UnifiedFood>[];
      }
      if (status == 200 && body['status'] == 'found' && rows is List) {
        return rows
            .whereType<Map>()
            .map((row) => _toFood(Map<String, dynamic>.from(row)))
            .whereType<UnifiedFood>()
            .take(limit)
            .toList(growable: false);
      }
    }
    throw const TrustedFoodSearchUnavailable();
  }

  String? _englishSearchHint(String query) {
    final normalized = FoodSearchNormalizer.normalize(query);
    for (final candidate in _assistance.identityVariants(query)) {
      final hint = candidate.trim();
      if (hint.isEmpty || hint == normalized) continue;
      if (RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ,&()/-]{1,119}$').hasMatch(hint)) {
        return hint;
      }
    }
    return null;
  }

  UnifiedFood? _toFood(
    Map<String, dynamic> row, {
    bool allowFoundationEnergy = false,
  }) {
    final id = _text(row['fdc_id']);
    final name = _text(row['name']);
    if (id.isEmpty || name.isEmpty) return null;
    final nutrientRows = row['nutrients'] is List
        ? row['nutrients'] as List
        : const <Object?>[];

    double? nutrient(String expected, {String? requiredUnit}) {
      for (final raw in nutrientRows) {
        if (raw is! Map) continue;
        final nutrient = Map<String, dynamic>.from(raw);
        if (_text(nutrient['name']).toLowerCase() != expected.toLowerCase()) {
          continue;
        }
        final unit = _text(nutrient['unit']).toLowerCase().replaceAll('µ', 'u');
        final expectedUnit =
            requiredUnit ??
            (expected == 'Energy'
                ? 'kcal'
                : const {
                    'Sodium, Na',
                    'Potassium, K',
                    'Calcium, Ca',
                    'Magnesium, Mg',
                    'Phosphorus, P',
                    'Iron, Fe',
                    'Vitamin C',
                    'Vitamin C, total ascorbic acid',
                  }.contains(expected)
                ? 'mg'
                : 'g');
        final amount = _number(nutrient['amount']);
        if (amount == null || !amount.isFinite || amount < 0) return null;
        if (expected == 'Energy' && unit == 'kj') return amount / 4.184;
        if (unit != expectedUnit && !(expectedUnit == 'ug' && unit == 'mcg')) {
          continue;
        }
        return amount;
      }
      return null;
    }

    final calories =
        nutrient('Energy') ??
        (allowFoundationEnergy
            ? nutrient(
                    'Energy (Atwater General Factors)',
                    requiredUnit: 'kcal',
                  ) ??
                  nutrient(
                    'Energy (Atwater Specific Factors)',
                    requiredUnit: 'kcal',
                  )
            : null);
    if (calories == null) return null;
    final brand = _text(row['brand']);
    final localizedName = _text(row['localized_name']);
    final localizedLocale = _text(row['localized_locale']);
    _registerTrustedLabel(name, localizedLocale, localizedName);

    return UnifiedFood(
      id: 'usda:$id',
      name: name,
      category: _text(row['data_type']).isEmpty
          ? 'USDA food'
          : _text(row['data_type']),
      keywords: <String>[if (brand.isNotEmpty) brand],
      barcode: _optionalText(row['gtin']),
      // FoodData Central standardizes these nutrient amounts to a 100 g
      // basis. `serving_size` is label metadata and must not be used as the
      // nutrient basis without scaling every nutrient first.
      serving: const FoodServing(amount: 100, unit: 'g', grams: 100),
      nutrients: <FoodNutrient, NutrientAmount>{
        FoodNutrient.calories: _amount(calories),
        FoodNutrient.protein: _amount(nutrient('Protein')),
        FoodNutrient.carbohydrates: _amount(
          nutrient('Carbohydrate, by difference'),
        ),
        FoodNutrient.fat: _amount(nutrient('Total lipid (fat)')),
        FoodNutrient.fiber: _amount(nutrient('Fiber, total dietary')),
        FoodNutrient.sugar: _amount(
          nutrient('Sugars, total') ?? nutrient('Sugars, total including NLEA'),
        ),
        FoodNutrient.sodium: _amount(nutrient('Sodium, Na')),
        FoodNutrient.potassium: _amount(nutrient('Potassium, K')),
        FoodNutrient.calcium: _amount(nutrient('Calcium, Ca')),
        FoodNutrient.magnesium: _amount(nutrient('Magnesium, Mg')),
        FoodNutrient.phosphorus: _amount(nutrient('Phosphorus, P')),
        FoodNutrient.iron: _amount(nutrient('Iron, Fe')),
        FoodNutrient.vitaminC: _amount(
          nutrient('Vitamin C, total ascorbic acid') ?? nutrient('Vitamin C'),
        ),
        FoodNutrient.saturatedFat: _amount(
          nutrient('Fatty acids, total saturated', requiredUnit: 'g'),
        ),
        FoodNutrient.polyunsaturatedFat: _amount(
          nutrient('Fatty acids, total polyunsaturated', requiredUnit: 'g'),
        ),
        FoodNutrient.monounsaturatedFat: _amount(
          nutrient('Fatty acids, total monounsaturated', requiredUnit: 'g'),
        ),
        FoodNutrient.transFat: _amount(
          nutrient('Fatty acids, total trans', requiredUnit: 'g'),
        ),
        FoodNutrient.cholesterol: _amount(
          nutrient('Cholesterol', requiredUnit: 'mg'),
        ),
        FoodNutrient.vitaminA: _amount(
          nutrient('Vitamin A, RAE', requiredUnit: 'ug'),
        ),
      },
      source: FoodDataSource.foundation,
      sourceLabel: 'USDA FoodData Central — verified',
      verified: true,
      isCustom: false,
      updatedAt: DateTime.now(),
    );
  }

  void _registerTrustedLabel(String name, String locale, String localizedName) {
    if (localizedName.isEmpty || locale.isEmpty) return;
    FoodPresentationLocalizer.registerTrustedRuntimeTranslation(
      canonicalName: name,
      localeTag: locale,
      localizedName: localizedName,
    );
  }

  NutrientAmount _amount(double? value) => value == null
      ? const NutrientAmount.missing()
      : NutrientAmount.known(value);

  String _text(Object? value) => value?.toString().trim() ?? '';

  String? _optionalText(Object? value) {
    final valueText = _text(value);
    return valueText.isEmpty ? null : valueText;
  }

  double? _number(Object? value) => switch (value) {
    num number => number.toDouble(),
    String text => double.tryParse(text),
    _ => null,
  };

  /// Exposes deterministic server-row decoding to focused contract tests.
  UnifiedFood? decodeServerFoodForTesting(Map<String, dynamic> row) =>
      _toFood(row);

  /// Distinguishes a completed empty search from a provider failure.
  List<UnifiedFood> decodeSearchResponseForTesting(int status, Object? body) =>
      _decodeResponse(status, body, limit: 20);

  /// Exposes the reviewed multilingual hint contract to focused tests.
  String? searchHintForTesting(String query) => _englishSearchHint(query);
}
