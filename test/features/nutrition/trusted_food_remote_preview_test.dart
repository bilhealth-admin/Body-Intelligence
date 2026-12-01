import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../community/support/community_rewards_rpc_fixture.dart';

const _fdcId = '2710838';
const _query = 'unmatched dry red rice';
const _foodLabel = <String, Object?>{
  'provider': 'usda',
  'fdc_id': _fdcId,
  'data_type': 'Foundation',
  'name': 'Rice, red, unenriched, dry, raw',
  'brand': '',
  'gtin': null,
};

Map<String, Object?> _foodDetail({
  String id = _fdcId,
  String provider = 'usda',
  String energyName = 'Energy (Atwater Specific Factors)',
}) => {
  ..._foodLabel,
  'provider': provider,
  'fdc_id': id,
  'serving_size': 185,
  'serving_unit': 'g',
  'nutrients': [
    {'name': energyName, 'unit': 'kcal', 'amount': 369.828},
    {'name': 'Magnesium, Mg', 'unit': 'mg', 'amount': 125.5},
  ],
};

class _FoodGatewayFixture {
  final requests = <({Map<String, dynamic> body, String? authorization})>[];
  bool serveLegacyEnvelope = false;
  bool holdDetails = false;
  bool observeHttpAbort = false;
  int detailStatus = 200;
  Object? details = <String, Object?>{
    'mode': 'details',
    'status': 'found',
    'source': 'usda',
    'locale': 'en',
    'food': _foodDetail(),
  };
  final detailsStarted = Completer<void>();
  final sendDetails = Completer<void>();
  final httpAborted = Completer<void>();

  late final client = SupabaseClient(
    'https://bil-food-preview-fixture.invalid',
    'synthetic-public-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: CommunityOwnerHttpClient(MockClient.streaming(_respond)),
  );

  Future<void> recover(String owner) =>
      client.auth.recoverSession(jsonEncode(RewardsRpcFixture.session(owner)));

  Future<http.StreamedResponse> _respond(
    http.BaseRequest request,
    http.ByteStream stream,
  ) async {
    if (request.url.path != '/functions/v1/food-search') {
      throw StateError('Unexpected test request to ${request.url.path}');
    }
    final body =
        jsonDecode(await stream.bytesToString()) as Map<String, dynamic>;
    requests.add((body: body, authorization: request.headers['authorization']));
    if (body['mode'] == 'details') {
      if (!detailsStarted.isCompleted) detailsStarted.complete();
      if (holdDetails) {
        if (observeHttpAbort) {
          final abort = (request as http.AbortableRequest).abortTrigger!;
          await Future.any<void>([
            sendDetails.future,
            abort.then((_) {
              httpAborted.complete();
              throw http.RequestAbortedException(request.url);
            }),
          ]);
        } else {
          await sendDetails.future;
        }
      }
      return _response(details, detailStatus);
    }

    if (serveLegacyEnvelope) {
      return _response({
        'status': 'found',
        'source': 'usda',
        'foods': [_foodDetail(energyName: 'Energy')],
      }, 200);
    }
    return _response({
      'mode': 'preview',
      'status': 'found',
      'source': 'usda',
      'locale': 'en',
      'foods': [
        _foodLabel,
        _foodLabel,
        {..._foodLabel, 'fdc_id': '02710838'},
        {..._foodLabel, 'fdc_id': 2710838},
        {..._foodLabel, 'provider': 'unknown', 'fdc_id': '123'},
      ],
    }, 200);
  }

  http.StreamedResponse _response(Object? body, int status) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        status,
        headers: {'content-type': 'application/json'},
      );

  Future<void> close() async {
    if (!sendDetails.isCompleted) sendDetails.complete();
    await client.dispose();
  }
}

void main() {
  late _FoodGatewayFixture remote;
  late AppDatabase database;
  late FoodRepository foods;
  late FoodRuntimeSearchAuthority authority;
  setUp(() async {
    remote = _FoodGatewayFixture();
    await remote.client.auth.setInitialSession(
      jsonEncode(RewardsRpcFixture.session(rewardsOwnerA)),
    );
    database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: rewardsOwnerA,
    );
    foods = FoodRepository(database);
    authority = FoodRuntimeSearchAuthority(
      foods,
      catalogResolver: () async => null,
      networkSearchResolver: TrustedFoodNetworkSearchResolver(
        remotePreviewsEnabled: true,
        previewClient: remote.client,
      ),
    );
  });
  tearDown(() async {
    await remote.close();
    await database.close();
  });

  FoodRuntimeSearchAuthority strictAuthority() => FoodRuntimeSearchAuthority(
    foods,
    catalogResolver: () async => null,
    requireDeferredPickerDetails: true,
    networkSearchResolver: TrustedFoodNetworkSearchResolver(
      remotePreviewsEnabled: true,
      previewClient: remote.client,
    ),
  );

  Future<NutritionPickerSearchRow> search({
    FoodRuntimeSearchAuthority? source,
  }) async {
    final result = await (source ?? authority)
        .searchWithPreviewsProgressively(_query, remoteDebounce: Duration.zero)
        .last;
    expect(result.degraded, isFalse);
    return result.rows.single;
  }

  test(
    'compact Search only hydrates selected USDA nutrition and no diary',
    () async {
      final strict = strictAuthority();
      final row = await search(source: strict);
      expect(row, isA<DeferredTrustedNutritionPickerRow>());
      expect(row.id, 'usda:$_fdcId');
      expect(row.knownValue(FoodNutrient.calories), isNull);
      expect(row.knownValue(FoodNutrient.magnesium), isNull);
      expect(row.verified, isFalse);
      expect(await foods.getFoods(), isEmpty);
      expect(remote.requests.single.body, containsPair('mode', 'preview'));
      expect(remote.requests.single.body, containsPair('query', _query));

      final selected = await strict.resolvePickerRow(
        row,
        isCurrent: () => true,
      );
      expect(selected?.uuid, row.id);
      expect((selected?.servingSize, selected?.servingUnit), (100.0, 'g'));
      expect(selected?.magnesium, 125.5);
      expect(selected?.calories, 369.828);
      expect((await foods.getFoods()).single.uuid, row.id);
      expect(await database.select(database.mealItems).get(), isEmpty);
      expect(remote.requests.last.body, {
        'mode': 'details',
        'fdc_id': _fdcId,
        'locale': remote.requests.first.body['locale'],
      });
      final token = remote.client.auth.currentSession!.accessToken;
      expect(remote.requests.map((row) => row.authorization), [
        'Bearer $token',
        'Bearer $token',
      ]);
    },
  );

  test('strict picker rejects the unmarked full remote response', () async {
    remote.serveLegacyEnvelope = true;
    final result = await strictAuthority()
        .searchWithPreviewsProgressively(_query, remoteDebounce: Duration.zero)
        .last;
    expect(result.rows, isEmpty);
    expect(result.trustedNetworkUnavailable, isTrue);
    expect(remote.requests.single.body, containsPair('mode', 'preview'));
    expect(await foods.getFoods(), isEmpty);
  });

  for (final failure in ['absent', 'legacy', 'corrupt']) {
    test(
      'strict picker keeps local food when its catalog is $failure',
      () async {
        await foods.addFood(
          name: 'Avocado',
          category: 'fruit',
          calories: 160,
          protein: 2,
          carbs: 8.5,
          fats: 14.7,
          servingSize: 100,
          servingUnit: 'g',
        );
        var opens = 0;
        var legacyCommunityCalls = 0;
        final strict = FoodRuntimeSearchAuthority(
          foods,
          requireDeferredPickerDetails: true,
          networkSearchResolver: TrustedFoodNetworkSearchResolver(
            remotePreviewsEnabled: false,
            previewClient: remote.client,
          ),
          catalogResolver: () async {
            opens += 1;
            if (failure == 'corrupt') throw StateError('Catalog cannot open');
            return failure == 'legacy' ? foods : null;
          },
          communitySearchResolver: (_, {limit = 10}) async {
            legacyCommunityCalls += 1;
            return const <UnifiedFood>[];
          },
        );
        final local = await strict
            .searchWithPreviewsProgressively('a', remoteDebounce: Duration.zero)
            .last;
        expect(local.rows.single.name, 'Avocado');
        expect(local.source, FoodRuntimeSearchSource.localFallback);
        expect(local.trustedNetworkUnavailable, isFalse);
        final miss = await strict
            .searchWithPreviewsProgressively(
              _query,
              remoteDebounce: Duration.zero,
            )
            .last;
        expect(miss.rows, isEmpty);
        expect(miss.trustedNetworkUnavailable, isTrue);
        expect(
          opens,
          2,
          reason: 'no second eager catalog pass for either query',
        );
        expect(legacyCommunityCalls, 0);
        expect(remote.requests, isEmpty);
        expect((await foods.getFoods()).single.name, 'Avocado');
        expect(await database.select(database.mealItems).get(), isEmpty);
      },
    );
  }

  test('unmarked legacy envelope is used without a second request', () async {
    remote.serveLegacyEnvelope = true;
    final row = await search();
    expect(row, isA<RemoteNutritionPickerRow>());
    expect(row.knownValue(FoodNutrient.magnesium), 125.5);
    expect(await foods.getFoods(), isEmpty);
    await remote.recover(rewardsOwnerB);
    expect(
      await authority.resolvePickerRow(row, isCurrent: () => true),
      isNull,
    );
    expect(await foods.getFoods(), isEmpty);
    await remote.recover(rewardsOwnerA);
    final selected = await authority.resolvePickerRow(
      row,
      isCurrent: () => true,
    );
    expect(selected?.uuid, row.id);
    expect(remote.requests, hasLength(1));
  });

  test(
    'details require the exact selected provider, ID and protocol mode',
    () async {
      final row = await search();
      for (final response in <({String mode, Map<String, Object?> food})>[
        (mode: 'details', food: _foodDetail(id: '2710839')),
        (mode: 'details', food: _foodDetail(provider: 'other')),
        (mode: 'preview', food: _foodDetail()),
      ]) {
        remote.details = {
          'mode': response.mode,
          'status': 'found',
          'source': 'usda',
          'food': response.food,
        };
        expect(
          await authority.resolvePickerRow(row, isCurrent: () => true),
          isNull,
        );
        expect(await foods.getFoods(), isEmpty);
      }
      remote.detailStatus = 404;
      remote.details = {
        'mode': 'details',
        'status': 'unresolved',
        'source': 'usda',
        'food': null,
      };
      expect(
        await authority.resolvePickerRow(row, isCurrent: () => true),
        isNull,
      );
      expect(await foods.getFoods(), isEmpty);
    },
  );

  test('an old owner cannot request details for the saved preview', () async {
    final row = await search();
    await remote.recover(rewardsOwnerB);
    expect(
      await authority.resolvePickerRow(row, isCurrent: () => true),
      isNull,
    );
    expect(remote.requests, hasLength(1));
    expect(await foods.getFoods(), isEmpty);
  });

  test(
    'retiring selection aborts details transport and writes no food',
    () async {
      final row = await search();
      remote.holdDetails = true;
      remote.observeHttpAbort = true;
      var current = true;
      final selection = authority.resolvePickerRow(
        row,
        isCurrent: () => current,
      );
      await remote.detailsStarted.future.timeout(const Duration(seconds: 2));
      current = false;
      await remote.httpAborted.future.timeout(const Duration(seconds: 2));
      expect(await selection, isNull);
      expect(await foods.getFoods(), isEmpty);
      expect(await database.select(database.mealItems).get(), isEmpty);
    },
  );

  test(
    'A to B to A rejects a delayed detail reply even if transport returns it',
    () async {
      final row = await search();
      remote.holdDetails = true;
      final selection = authority.resolvePickerRow(row, isCurrent: () => true);
      await remote.detailsStarted.future.timeout(const Duration(seconds: 2));
      await remote.recover(rewardsOwnerB);
      await remote.recover(rewardsOwnerA);
      await Future<void>.delayed(Duration.zero);
      remote.sendDetails.complete();
      expect(await selection, isNull);
      expect(await foods.getFoods(), isEmpty);
    },
  );
}
