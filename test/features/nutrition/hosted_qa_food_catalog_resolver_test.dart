import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/food_basis_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/ads/services/admob_qa_configuration.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/hosted_qa_food_catalog_resolver.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../community/support/community_rewards_rpc_fixture.dart';

const _origin = 'https://tkwtnoycdelthnxwtpdo.supabase.co';
const _publicFixtureKey = 'sb_publishable_hosted_food_fixture';
const _version =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _hash =
    'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _offId = '6221031490354';
const _usdaId = '2346406';
const _offUrl = 'https://world.openfoodfacts.org/product/$_offId';
const _usdaUrl = 'https://fdc.nal.usda.gov/food-details/$_usdaId/nutrients';
const _sharedId = '92b7806a-e819-4a31-bd3c-6ca00273af20';
const _sharedPreview = {
  'id': _sharedId,
  'version': 3,
  'name': 'Community lentils',
  'name_en': 'Community lentils',
  'name_ar': 'عدس المجتمع',
  'serving_label': '230 g bowl',
  'serving_grams': 230,
  'calories_kcal': 137,
};
const _offPreview = {
  'source_id': _offId,
  'catalog_source': 'open_food_facts',
  'version_token': _version,
  'name': 'Cheetos Puffs Dangerously Cheesy',
  'name_ar': 'شيتوس بافس',
  'barcode': _offId,
  'energy_kcal_per_100g': 540,
};
const _usdaPreview = {
  'source_id': _usdaId,
  'catalog_source': 'usda',
  'version_token': _version,
  'name': 'Cucumber, with peel, raw',
  'name_ar': null,
  'barcode': null,
  'energy_kcal_per_100g': 13.934925,
};

class _NoExternalGateway extends TrustedFoodNetworkSearchResolver {
  var calls = 0;

  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async {
    calls++;
    return const [];
  }
}

class _HostedFixture {
  _HostedFixture({this.clientOrigin = _origin});

  final String clientOrigin;
  final requests =
      <({String name, Map<String, dynamic> args, String? bearer})>[];
  final heldDetails = Completer<void>();
  final releaseDetails = Completer<void>();
  final httpAborted = Completer<void>();
  var detailsHeld = false;
  var observeAbort = false;
  var failOffPreviews = false;
  Set<String>? offAvailableMarkets;
  var nativeCheck = true;
  var nativeChecks = 0;
  Map<String, Object?> detailOverrides = {};
  Map<String, Object?> sharedPreviewOverrides = {};
  Map<String, Object?> sharedDetailsOverrides = {};
  bool sharedWithdrawn = false;

  late final client = SupabaseClient(
    clientOrigin,
    _publicFixtureKey,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: CommunityOwnerHttpClient(MockClient.streaming(_handle)),
  );

  HostedQaFoodCatalogResolver? bind({
    bool requested = true,
    bool sharedRequested = false,
    EnvironmentProfile profile = EnvironmentProfile.testing,
    String configuredOrigin = _origin,
    String owner = rewardsOwnerA,
    String country = 'EG',
    bool externalIntegrationsEnabled = false,
  }) => HostedQaFoodCatalogResolver.forCandidate(
    requested: requested,
    sharedRequested: sharedRequested,
    profile: profile,
    qa: AdMobQaConfiguration(
      mode: 'demo',
      isTestingProfile: true,
      supabaseUrl: configuredOrigin,
      supabaseKey: _publicFixtureKey,
      approvedManagedOrigin: _origin,
      approvedManagedKeySha256: sha256
          .convert(utf8.encode(_publicFixtureKey))
          .toString(),
      isolatedBackendOrigin: configuredOrigin,
      externalIntegrationsEnabled: externalIntegrationsEnabled,
    ),
    client: client,
    ownerId: owner,
    country: country,
    verifyNativeIdentity: () async {
      nativeChecks++;
      return nativeCheck;
    },
  );

  Future<void> restore(String owner) =>
      client.auth.recoverSession(jsonEncode(RewardsRpcFixture.session(owner)));

  Future<http.StreamedResponse> _handle(
    http.BaseRequest request,
    http.ByteStream stream,
  ) async {
    expect(request.url.origin, _origin);
    expect(request.url.path, startsWith('/rest/v1/rpc/'));
    final name = request.url.pathSegments.last;
    final args =
        jsonDecode(await stream.bytesToString()) as Map<String, dynamic>;
    requests.add((
      name: name,
      args: args,
      bearer: request.headers['authorization'],
    ));
    final off = args['p_source'] == 'open_food_facts';
    if (name == HostedQaFoodCatalogResolver.sharedPreviewRpc) {
      return _json(request, [
        if (!sharedWithdrawn) {..._sharedPreview, ...sharedPreviewOverrides},
      ]);
    }
    if (name == HostedQaFoodCatalogResolver.previewRpc) {
      if (off && failOffPreviews) {
        return _json(request, {
          'message': 'Temporary QA index failure',
        }, status: 503);
      }
      if (off && offAvailableMarkets?.contains(args['p_country']) == false) {
        return _json(request, []);
      }
      return _json(request, [off ? _offPreview : _usdaPreview]);
    }
    final sharedDetail = name == HostedQaFoodCatalogResolver.sharedDetailsRpc;
    if (!sharedDetail) expect(name, HostedQaFoodCatalogResolver.detailsRpc);
    if (detailsHeld) {
      if (!heldDetails.isCompleted) heldDetails.complete();
      if (observeAbort) {
        final trigger = (request as http.AbortableRequest).abortTrigger!;
        await Future.any<void>([
          releaseDetails.future,
          trigger.then((_) {
            httpAborted.complete();
            throw http.RequestAbortedException(request.url);
          }),
        ]);
      } else {
        await releaseDetails.future;
      }
    }
    if (sharedDetail) {
      return _json(request, [
        if (!sharedWithdrawn)
          {
            ..._sharedPreview,
            'protein_g': 0,
            'carbohydrate_g': null,
            'fat_g': 5,
            'barcode': _offId,
            'market_country': 'EG',
            ...sharedDetailsOverrides,
          },
      ]);
    }
    return _json(request, [
      {
        ...(off ? _offPreview : _usdaPreview),
        'markets': off ? ['EG'] : [],
        'serving_grams': 100,
        'protein_g_per_100g': off ? 6 : .625,
        'carbohydrate_g_per_100g': off ? 53 : 2.9525,
        'fat_g_per_100g': off ? 30 : .1775,
        'attribution_url': off ? _offUrl : _usdaUrl,
        'data_license': off ? 'ODbL-1.0' : 'CC0',
        'source_release': off ? 'OFF QA 2026-11-29' : 'USDA Foundation 2026-10',
        'source_sha256': _hash,
        ...detailOverrides,
      },
    ]);
  }

  http.StreamedResponse _json(
    http.BaseRequest request,
    Object body, {
    int status = 200,
  }) => http.StreamedResponse(
    Stream.value(utf8.encode(jsonEncode(body))),
    status,
    request: request,
    headers: {'content-type': 'application/json'},
  );

  Future<void> close() async {
    if (!releaseDetails.isCompleted) releaseDetails.complete();
    await client.dispose();
  }
}

void main() {
  late _HostedFixture fixture;
  late AppDatabase database;
  late FoodRepository foods;
  late _NoExternalGateway ordinaryGateway;

  setUp(() async {
    fixture = _HostedFixture();
    await fixture.client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: rewardsOwnerA,
    );
    foods = FoodRepository(database);
    ordinaryGateway = _NoExternalGateway();
  });
  tearDown(() async {
    await fixture.close();
    await database.close();
  });

  FoodRuntimeSearchAuthority authorityFor({String country = 'EG'}) =>
      FoodRuntimeSearchAuthority(
        foods,
        hostedQaFoodCatalog: fixture.bind(country: country)!,
        catalogResolver: () async => null,
        networkSearchResolver: ordinaryGateway,
        communitySearchResolver: (_, {int limit = 10}) async {
          fail('Opted-in typed QA lookup used the community gateway.');
        },
      );

  Future<NutritionPreviewSearchResult> search(
    FoodRuntimeSearchAuthority authority,
  ) => authority
      .searchWithPreviewsProgressively(
        'شيتوس خيار',
        remoteDebounce: Duration.zero,
      )
      .last;

  FoodRuntimeSearchAuthority sharedAuthority({bool licensed = false}) =>
      FoodRuntimeSearchAuthority(
        foods,
        hostedQaFoodCatalog: fixture.bind(
          requested: licensed,
          sharedRequested: true,
        )!,
        catalogResolver: () async => null,
        networkSearchResolver: ordinaryGateway,
      );

  Future<NutritionPreviewSearchResult> sharedSearch(
    FoodRuntimeSearchAuthority authority, {
    int limit = 30,
  }) => authority
      .searchWithPreviewsProgressively(
        'Community lentils',
        limit: limit,
        remoteDebounce: Duration.zero,
      )
      .last;

  test(
    'shared search is an independently isolated, native-bound opt-in',
    () async {
      expect(fixture.bind(requested: false, sharedRequested: false), isNull);
      expect(
        fixture.bind(
          requested: false,
          sharedRequested: true,
          profile: EnvironmentProfile.production,
        ),
        isNull,
      );
      expect(
        fixture.bind(
          requested: false,
          sharedRequested: true,
          owner: rewardsOwnerB,
        ),
        isNull,
      );
      fixture.nativeCheck = false;
      final scoped = sharedAuthority();
      expect((await sharedSearch(scoped)).rows, isEmpty);
      expect(fixture.requests, isEmpty);
      fixture.nativeCheck = true;
      final shared = (await sharedSearch(scoped)).rows.single;
      expect(shared.id, 'qa-shared-food:$_sharedId:3');
      expect(
        fixture.requests.single.name,
        HostedQaFoodCatalogResolver.sharedPreviewRpc,
      );
      expect(fixture.requests.single.args, {
        'p_query': 'Community lentils',
        'p_limit': 4,
      });
      expect(await foods.getFoods(), isEmpty);
      expect(ordinaryGateway.calls, 0);
    },
  );

  test(
    'local rows appear first and the filled list reserves a bounded shared row',
    () async {
      for (final suffix in ['Alpha', 'Beta', 'Gamma']) {
        await foods.addFood(
          name: 'Community lentils $suffix',
          category: 'food',
          servingSize: 100,
          servingUnit: 'g',
          calories: 20,
          protein: 1,
          carbs: 2,
          fats: 0,
        );
      }
      final authority = sharedAuthority(licensed: true);
      final emissions = await authority
          .searchWithPreviewsProgressively(
            'Community lentils',
            limit: 3,
            remoteDebounce: Duration.zero,
          )
          .toList();
      expect(
        emissions.first.rows.every((row) => row is SavedNutritionPickerRow),
        isTrue,
      );
      expect(emissions.last.rows, hasLength(3));
      expect(
        emissions.last.rows
            .take(2)
            .every((row) => row is SavedNutritionPickerRow),
        isTrue,
      );
      expect(
        (emissions.last.rows.last as HostedQaNutritionPickerRow).isSharedFood,
        isTrue,
      );
      expect(
        fixture.requests.where((r) => r.name.endsWith('_get_v1')),
        isEmpty,
      );
    },
  );

  test(
    'exact shared version keeps serving grams, missing vs zero, and historical cache',
    () async {
      final authority = sharedAuthority();
      final preview =
          (await sharedSearch(authority)).rows.single
              as HostedQaNutritionPickerRow;
      expect(preview.arabicName, 'عدس المجتمع');
      expect(preview.servingLabel, '230 g bowl');
      expect(preview.servingSize, 230);
      expect(preview.knownValue(FoodNutrient.calories), 137);
      expect(preview.knownValue(FoodNutrient.protein), isNull);
      final saved = (await authority.resolvePickerRow(
        preview,
        isCurrent: () => true,
      ))!;
      expect(saved.uuid, preview.id);
      expect(saved.servingSize, 230);
      expect(saved.servingUnit, 'g');
      final evidence = FoodBasisEvidence.read(saved);
      expect(evidence.value(FoodNutrient.protein), 0);
      expect(evidence.value(FoodNutrient.carbohydrates), isNull);
      expect(evidence.value(FoodNutrient.fat), 5);
      expect(fixture.requests.last.args, {'p_id': _sharedId, 'p_version': 3});
      expect(
        fixture.requests.last.name,
        HostedQaFoodCatalogResolver.sharedDetailsRpc,
      );
      await foods.recordRecent(saved.id);
      await foods.setFavorite(saved.id, true);
      expect(await foods.watchFavorites().first, isEmpty);
      fixture.sharedWithdrawn = true;
      expect((await sharedSearch(authority)).rows, isEmpty);
      expect(await foods.search('Community lentils'), isEmpty);
      expect(await foods.findByBarcode(_offId), isNull);
      expect(await foods.watchRecent().first, isEmpty);
      expect(
        await authority.resolvePickerRow(
          SavedNutritionPickerRow(saved),
          isCurrent: () => true,
        ),
        isNull,
      );
      expect(
        await authority.resolvePickerRow(preview, isCurrent: () => true),
        isNull,
      );
      expect((await foods.findActiveFoodById(saved.id))?.uuid, preview.id);
    },
  );

  test(
    'unapproved exact details reject drifted or malformed serving and owner data',
    () async {
      final authority = sharedAuthority();
      final preview = (await sharedSearch(authority)).rows.single;
      for (final override in <Map<String, Object?>>[
        {'version': 4},
        {'serving_grams': 240},
        {'serving_label': '240 g'},
        {'name_ar': 'حمص'},
        {'fat_g': -1},
        {'barcode': 'bad product'},
        {'market_country': 15},
      ]) {
        fixture.sharedDetailsOverrides = override;
        expect(
          await authority.resolvePickerRow(preview, isCurrent: () => true),
          isNull,
        );
        expect((await database.select(database.foods).get()), isEmpty);
      }
      final requests = fixture.requests.length;
      await fixture.restore(rewardsOwnerB);
      expect(
        await authority.resolvePickerRow(preview, isCurrent: () => true),
        isNull,
      );
      expect(fixture.requests, hasLength(requests));
    },
  );

  test(
    'retired shared proof aborts HTTP and never writes to history',
    () async {
      final authority = sharedAuthority();
      final preview = (await sharedSearch(authority)).rows.single;
      fixture.detailsHeld = true;
      fixture.observeAbort = true;
      var current = true;
      final pending = authority.resolvePickerRow(
        preview,
        isCurrent: () => current,
      );
      await fixture.heldDetails.future.timeout(const Duration(seconds: 2));
      current = false;
      await fixture.httpAborted.future.timeout(const Duration(seconds: 2));
      expect(await pending, isNull);
      expect((await database.select(database.foods).get()), isEmpty);
    },
  );

  test(
    'binding rejects public profile, unconfirmed package and wrong origin or owner',
    () async {
      expect(fixture.bind(requested: false), isNull);
      expect(fixture.bind(profile: EnvironmentProfile.production), isNull);
      expect(fixture.bind(profile: EnvironmentProfile.staging), isNull);
      expect(fixture.bind(configuredOrigin: 'https://10.0.0.5'), isNull);
      expect(fixture.bind(externalIntegrationsEnabled: true), isNull);
      expect(fixture.bind(owner: rewardsOwnerB), isNull);
      final wrongClient = _HostedFixture(
        clientOrigin: 'https://not-approved.invalid',
      );
      addTearDown(wrongClient.close);
      await wrongClient.client.auth.setInitialSession(
        jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
      );
      expect(wrongClient.bind(), isNull);
      fixture.nativeCheck = false;
      expect((await search(authorityFor())).rows, isEmpty);
      expect(fixture.nativeChecks, 1);
      expect(fixture.requests, isEmpty);
    },
  );

  test(
    'hosted OFF and USDA previews hydrate exact scoped details only on selection',
    () async {
      final authority = authorityFor();
      final results = await search(authority);
      expect(results.degraded, isFalse);
      expect(results.rows.map((row) => row.id), [
        'openfoodfacts:$_offId',
        'usda:$_usdaId',
      ]);
      final off = results.rows.first;
      expect(off.arabicName, 'شيتوس بافس');
      expect(off.sourceLabel, 'Open Food Facts');
      expect(off.knownValue(FoodNutrient.calories), 540);
      expect(off.knownValue(FoodNutrient.protein), isNull);
      expect(
        fixture.requests.map((request) => request.name),
        everyElement(HostedQaFoodCatalogResolver.previewRpc),
      );
      expect(
        fixture.requests.map((request) => request.args['p_country']),
        unorderedEquals(['EG', null]),
      );
      expect(await foods.getFoods(), isEmpty);

      final selectedOff = await authority.resolvePickerRow(
        off,
        isCurrent: () => true,
      );
      final selectedUsda = await authority.resolvePickerRow(
        results.rows.last,
        isCurrent: () => true,
      );
      expect(selectedOff?.uuid, off.id);
      expect(
        (selectedOff?.servingSize, selectedOff?.servingUnit),
        (100.0, 'g'),
      );
      expect(selectedOff?.protein, 6);
      expect(selectedOff?.source, contains('ODbL-1.0 · EG · $_offUrl'));
      expect(selectedUsda?.uuid, 'usda:$_usdaId');
      expect(selectedUsda?.calories, 13.934925);
      expect(selectedUsda?.source, contains('CC0 · $_usdaUrl'));
      expect(fixture.requests[2].args, {
        'p_source': 'open_food_facts',
        'p_source_id': _offId,
        'p_version_token': _version,
        'p_country': 'EG',
      });
      expect(fixture.requests.last.args['p_country'], isNull);
      final jwt = fixture.client.auth.currentSession!.accessToken;
      expect(
        fixture.requests.map((request) => request.bearer),
        everyElement('Bearer $jwt'),
      );
      expect(await database.select(database.mealItems).get(), isEmpty);
      expect(ordinaryGateway.calls, 0);
    },
  );

  test(
    'OFF needs one of the eight explicit QA markets and USDA remains usable',
    () async {
      for (final market in const [
        'JO',
        'EG',
        'SA',
        'AE',
        'KW',
        'BH',
        'OM',
        'QA',
      ]) {
        fixture.requests.clear();
        await search(authorityFor(country: market.toLowerCase()));
        expect(
          fixture.requests
              .singleWhere(
                (request) => request.args['p_source'] == 'open_food_facts',
              )
              .args['p_country'],
          market,
        );
      }
      for (final market in const ['', 'US']) {
        fixture.requests.clear();
        expect(
          (await search(authorityFor(country: market))).rows.single.id,
          'usda:$_usdaId',
        );
        expect(fixture.requests.single.args['p_source'], 'usda');
        expect(fixture.requests.single.args['p_country'], isNull);
      }
    },
  );

  test(
    'one source failure keeps other results with incomplete state',
    () async {
      fixture.failOffPreviews = true;
      final results = await search(authorityFor());
      expect(results.degraded, isTrue);
      expect(results.rows.single.id, 'usda:$_usdaId');
      expect(await foods.getFoods(), isEmpty);
    },
  );

  test(
    'changing the QA country excludes another market’s cached OFF row',
    () async {
      fixture.offAvailableMarkets = {'EG'};
      final egypt = authorityFor();
      final selected = (await search(egypt)).rows.first;
      final cached = (await egypt.resolvePickerRow(
        selected,
        isCurrent: () => true,
      ))!;
      expect(cached.uuid, 'openfoodfacts:$_offId');

      final saudi = authorityFor(country: 'SA');
      final results = await saudi
          .searchWithPreviewsProgressively(
            'شيتوس',
            remoteDebounce: Duration.zero,
          )
          .toList();
      expect(
        results.expand((result) => result.rows).map((row) => row.id),
        isNot(contains(cached.uuid)),
      );
      expect(
        await saudi.resolvePickerRow(
          SavedNutritionPickerRow(cached),
          isCurrent: () => true,
        ),
        isNull,
      );
      expect((await foods.getFoods()).single.uuid, cached.uuid);
    },
  );

  test(
    'a different version, market, name or attribution cannot materialize',
    () async {
      final authority = authorityFor();
      final selected = (await search(authority)).rows.first;
      for (final override in <Map<String, Object?>>[
        {'version_token': _hash},
        {
          'markets': ['SA'],
        },
        {'name': 'Similar Cheetos name'},
        {'attribution_url': 'https://world.openfoodfacts.org/product/$_usdaId'},
        {'data_license': 'CC0'},
      ]) {
        fixture.detailOverrides = override;
        expect(
          await authority.resolvePickerRow(selected, isCurrent: () => true),
          isNull,
        );
        expect(await foods.getFoods(), isEmpty);
      }
      final before = fixture.requests.length;
      await fixture.restore(rewardsOwnerB);
      expect(
        await authority.resolvePickerRow(selected, isCurrent: () => true),
        isNull,
      );
      expect(fixture.requests, hasLength(before));
    },
  );

  test(
    'retired hosted detail aborts HTTP and cannot write a cache row',
    () async {
      final authority = authorityFor();
      final selected = (await search(authority)).rows.first;
      fixture.detailsHeld = true;
      fixture.observeAbort = true;
      var current = true;
      final pending = authority.resolvePickerRow(
        selected,
        isCurrent: () => current,
      );
      await fixture.heldDetails.future.timeout(const Duration(seconds: 2));
      current = false;
      await fixture.httpAborted.future.timeout(const Duration(seconds: 2));
      expect(await pending, isNull);
      expect(await foods.getFoods(), isEmpty);
      expect(await database.select(database.mealItems).get(), isEmpty);
    },
  );

  test(
    'hosted A to B to A discards old detail even when the server returns it',
    () async {
      final authority = authorityFor();
      final selected = (await search(authority)).rows.first;
      fixture.detailsHeld = true;
      final pending = authority.resolvePickerRow(
        selected,
        isCurrent: () => true,
      );
      await fixture.heldDetails.future.timeout(const Duration(seconds: 2));
      await fixture.restore(rewardsOwnerB);
      await fixture.restore(rewardsOwnerA);
      await Future<void>.delayed(Duration.zero);
      fixture.releaseDetails.complete();
      expect(await pending, isNull);
      expect(await foods.getFoods(), isEmpty);
    },
  );
}
