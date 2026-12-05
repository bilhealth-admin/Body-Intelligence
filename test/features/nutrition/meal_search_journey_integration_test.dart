import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_meal_slot.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_meal_slots_provider.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/food_barcode_scanner_page.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/usda_core_catalog_repository.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_picker_search_models.dart';
import 'package:body_intelligence_log/features/nutrition/services/trusted_food_network_search_resolver.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncData, AsyncLoading;
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

void main() {
  late AppDatabase database;
  late FoodRepository local;

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    local = FoodRepository(database);
  });

  tearDown(() => database.close());

  test(
    'EN and AR first letters return local rows before the gateway',
    () async {
      final apple = await local.addFood(
        name: 'Apple',
        arabicName: 'تفاح',
        category: 'fruit',
        calories: 52,
        protein: .3,
        carbs: 14,
        fats: .2,
        servingSize: 100,
        servingUnit: 'g',
      );
      final apricot = await local.addFood(
        name: 'Apricot',
        arabicName: 'مشمش',
        category: 'fruit',
        calories: 48,
        protein: 1.4,
        carbs: 11,
        fats: .4,
        servingSize: 100,
        servingUnit: 'g',
      );
      final gateway = _DeferredGateway();
      final authority = FoodRuntimeSearchAuthority(
        local,
        networkSearchResolver: gateway,
        catalogResolver: () async => UsdaCoreCatalogRepository.open(
          'assets/catalogs/bil_food_core.sqlite',
        ),
      );
      for (final language in ['en', 'ar']) {
        final firstLetter = language == 'en' ? 'a' : 'ت';
        final refined = language == 'en' ? 'app' : 'تف';
        final result = await authority
            .searchWithPreviewsProgressively(
              firstLetter,
              remoteDebounce: const Duration(minutes: 1),
            )
            .first;
        expect(result.source, FoodRuntimeSearchSource.localOnly);
        expect(gateway.searches, isEmpty);
        final localIds = result.rows.whereType<SavedNutritionPickerRow>().map(
          (row) => row.food.id,
        );
        expect(
          localIds,
          unorderedEquals(language == 'en' ? [apple, apricot] : [apple]),
        );
        expect(
          authority
              .retainPickerMatches(result.rows, refined)
              .whereType<SavedNutritionPickerRow>()
              .map((row) => row.food.id),
          [apple],
        );
      }
    },
  );

  test(
    'replacing a query retires its response and details wait for selection',
    () async {
      final gateway = _DeferredGateway();
      final authority = FoodRuntimeSearchAuthority(
        local,
        networkSearchResolver: gateway,
        catalogResolver: () async => null,
      );
      final oldResults = <NutritionPickerSearchRow>[];
      final oldSearch = authority
          .searchWithPreviewsProgressively(
            'old item',
            remoteDebounce: Duration.zero,
          )
          .listen((event) => oldResults.addAll(event.rows));
      addTearDown(oldSearch.cancel);
      final oldRequest = await gateway.requestFor('old item');
      await oldSearch.cancel();
      expect(oldRequest.isCurrent(), isFalse);

      final currentResults = authority
          .searchWithPreviewsProgressively(
            'new item',
            remoteDebounce: Duration.zero,
          )
          .expand((event) => event.rows)
          .firstWhere((row) => row.id == 'usda:90002');
      final currentRequest = await gateway.requestFor('new item');
      oldRequest.respond(_preview('90001', 'Old item'));
      currentRequest.respond(_preview('90002', 'New item'));
      final choice = await currentResults;
      expect(oldResults, isEmpty);
      expect(choice, isA<DeferredTrustedNutritionPickerRow>());
      expect(choice.knownValue(FoodNutrient.calories), isNull);
      expect(gateway.details, isEmpty);
      expect(await local.getFoods(), isEmpty);

      final hydrated = await authority.resolvePickerRow(
        choice,
        isCurrent: () => true,
      );
      expect(gateway.details, ['90002']);
      expect(hydrated?.uuid, 'usda:90002');
      expect(hydrated?.calories, 52);
      expect((await local.getFoods()).map((food) => food.uuid), ['usda:90002']);
      expect(await database.select(database.mealItems).get(), isEmpty);
    },
  );

  test(
    'incremental text uses local plus bundled SQLite core and trusted gateway only on miss',
    () async {
      await local.addFood(
        name: 'Apple',
        category: 'fruit',
        calories: 52,
        protein: .3,
        carbs: 14,
        fats: .2,
        servingSize: 100,
        servingUnit: 'g',
      );
      await local.addFood(
        name: 'Applebees Bacon',
        category: 'restaurant',
        calories: 100,
        protein: 5,
        carbs: 5,
        fats: 5,
        servingSize: 100,
        servingUnit: 'g',
      );
      final gateway = _TrustedGatewaySpy(
        _food(id: 'gateway:zzqx-meal', name: 'Zzqx meal'),
      );
      final authority = FoodRuntimeSearchAuthority(
        local,
        catalogResolver: () async => UsdaCoreCatalogRepository.open(
          'assets/catalogs/bil_food_core.sqlite',
        ),
        networkSearchResolver: gateway,
      );

      for (final query in const <String>['a', 'ap', 'app', 'appl', 'apple']) {
        final result = await authority.searchDetailed(query, limit: 8);
        expect(
          result.foods.any(
            (food) => food.name.toLowerCase().startsWith('apple'),
          ),
          isTrue,
          reason: '$query: ${result.foods.map((food) => food.name).toList()}',
        );
      }
      expect(gateway.calls, 0);

      final completed = await authority.searchDetailed('apple', limit: 8);
      expect(completed.foods.map((food) => food.name), contains('Apple'));
      expect(
        completed.foods.map((food) => food.name),
        isNot(contains('Applebees Bacon')),
      );
      expect(gateway.calls, 0);

      final enriched = await authority.searchDetailed('zzqx meal', limit: 8);
      expect(gateway.calls, 1);
      expect(enriched.foods.single.uuid, 'gateway:zzqx-meal');
      expect(enriched.source, FoodRuntimeSearchSource.catalogAndLocal);
    },
  );

  test(
    'manual localized digits and decoded image value converge on one GTIN journey',
    () async {
      await local.addFood(
        name: 'Fixture product',
        category: 'branded',
        barcode: '4006381333931',
        calories: 100,
        protein: 5,
        carbs: 12,
        fats: 3,
        servingSize: 100,
        servingUnit: 'g',
        source: 'branded',
        verified: true,
      );
      final authority = FoodRuntimeSearchAuthority(
        local,
        catalogResolver: () async => null,
      );
      const decodedCapture = BarcodeCapture(
        barcodes: <Barcode>[
          Barcode(rawValue: ' 4006381333931 ', format: BarcodeFormat.ean13),
        ],
      );

      final manual = await authority.lookupBarcodeJourney('٤٠٠-٦٣٨١٣٣٣٩٣١');
      final decoded = await authority.lookupBarcodeJourney(
        barcodeRawValueFromCapture(decodedCapture)!,
      );

      expect(manual.normalizedBarcode, '4006381333931');
      expect(decoded.normalizedBarcode, manual.normalizedBarcode);
      expect(decoded.status, FoodRuntimeBarcodeStatus.found);
      expect(decoded.foods.single.id, manual.foods.single.id);
    },
  );

  test('all four meal types use the same latest-query search surface', () {
    final page = File(
      'lib/features/daily_log/daily_log_page.dart',
    ).readAsStringSync();
    final entry = File(
      'lib/features/daily_log/daily_log_meal_entry.dart',
    ).readAsStringSync();
    final search = File(
      'lib/features/daily_log/daily_log_meal_search.dart',
    ).readAsStringSync();

    expect(page, contains("part 'daily_log_meal_entry.dart';"));
    expect(entry, contains("part of 'daily_log_page.dart';"));
    expect(entry, contains("Key('daily-log-meal-type-field')"));
    const mealTypes = ['breakfast', 'lunch', 'dinner', 'snack'];
    expect(legacyDiaryMealSlotIds, mealTypes);
    expect(writableDiaryMealSlotIds(const AsyncLoading()), mealTypes);
    expect(
      writableDiaryMealSlotIds(
        AsyncData([for (final id in mealTypes) DiaryMealSlot(id: id)]),
      ),
      mealTypes,
    );
    expect(
      entry,
      contains('for (final id in writableDiaryMealSlotIds(slots))'),
    );
    expect(entry, contains('in mealLabels.entries'));
    expect(RegExp(r'\bSearchAnchor\(').allMatches(entry), hasLength(1));
    expect(entry, contains('_mealQuerySuggestions(controller, query, locale)'));
    expect(search, contains('effectiveQuery = query.trim()'));
    expect(search, contains('controller.text.trim() == effectiveQuery'));
    expect(
      search,
      contains(
        RegExp(
          r'FoodServingSearchIntent\.foodIdentity\(\s*effectiveQuery,\s*'
          r'localeTag: Localizations\.localeOf\(context\)\.toLanguageTag\(\),\s*\)',
        ),
      ),
    );
    expect(
      search,
      contains('authority.searchWithPreviewsProgressively(foodIdentity'),
    );
    expect(
      search,
      contains(
        'authority.retainPickerMatches(_mealSearchVisible, foodIdentity)',
      ),
    );
    expect(search, contains('generation == mealSearchGeneration'));
    expect(search, contains("Key('daily-meal-search-landing')"));
    expect(search, contains('ref.watch(favoriteFoodsProvider)'));
    expect(search, contains('ref.watch(recentFoodsProvider)'));
    expect(
      search,
      contains(
        'identical(authority, ref.read(foodRuntimeSearchAuthorityProvider))',
      ),
    );
  });

  test('camera and gallery captures share the same raw-value callback', () {
    final scanner = File(
      'lib/features/nutrition/presentation/food_barcode_scanner_page.dart',
    ).readAsStringSync();
    final dailyCapture = File(
      'lib/features/daily_log/daily_log_capture_actions.dart',
    ).readAsStringSync();

    expect(scanner, contains('controller.analyzeImage('));
    expect(scanner, contains('ImageSource.gallery'));
    expect(
      scanner,
      contains('_lookupBarcodeValue(barcodeRawValueFromCapture(capture))'),
    );
    expect(scanner, contains('_lookupBarcodeValue(value)'));
    expect(dailyCapture, contains(".lookupBarcodeJourney(rawBarcode)"));
  });
}

final class _DeferredGateway extends TrustedFoodNetworkSearchResolver {
  _DeferredGateway() : super(remotePreviewsEnabled: true);

  final searches = <String, Completer<_PreviewRequest>>{};
  final details = <String>[];

  Future<_PreviewRequest> requestFor(String query) => searches
      .putIfAbsent(query, Completer<_PreviewRequest>.new)
      .future
      .timeout(const Duration(seconds: 5));

  @override
  Future<List<NutritionPickerSearchRow>> searchPreviews(
    String query, {
    int limit = 10,
    required bool Function() isCurrent,
  }) {
    final request = _PreviewRequest(isCurrent);
    searches
        .putIfAbsent(query, Completer<_PreviewRequest>.new)
        .complete(request);
    return request.response.future;
  }

  @override
  bool isPreviewOwnerCurrent(String ownerId) => ownerId == 'test-owner';

  @override
  Future<UnifiedFood?> resolvePreview(
    DeferredTrustedNutritionPickerRow row, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return null;
    details.add(row.fdcId);
    return _food(id: row.id, name: row.name);
  }
}

final class _PreviewRequest {
  _PreviewRequest(this.isCurrent);

  final bool Function() isCurrent;
  final response = Completer<List<NutritionPickerSearchRow>>();

  void respond(NutritionPickerSearchRow row) => response.complete([row]);
}

DeferredTrustedNutritionPickerRow _preview(String fdcId, String name) =>
    DeferredTrustedNutritionPickerRow(
      fdcId: fdcId,
      ownerId: 'test-owner',
      locale: 'en',
      name: name,
      arabicName: null,
      category: 'Foundation',
      keywords: const [],
    );

class _TrustedGatewaySpy extends TrustedFoodNetworkSearchResolver {
  _TrustedGatewaySpy(this.food);

  final UnifiedFood food;
  int calls = 0;

  @override
  Future<List<UnifiedFood>> search(String query, {int limit = 10}) async {
    calls += 1;
    return <UnifiedFood>[food];
  }
}

UnifiedFood _food({required String id, required String name}) {
  return UnifiedFood(
    id: id,
    name: name,
    category: 'food',
    serving: const FoodServing(amount: 100, unit: 'g', grams: 100),
    nutrients: const <FoodNutrient, NutrientAmount>{
      FoodNutrient.calories: NutrientAmount.known(52),
      FoodNutrient.protein: NutrientAmount.known(.3),
      FoodNutrient.carbohydrates: NutrientAmount.known(14),
      FoodNutrient.fat: NutrientAmount.known(.2),
    },
    source: FoodDataSource.foundation,
    sourceLabel: 'BIL trusted gateway',
    verified: true,
    isCustom: false,
  );
}
