import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../support/dart_library_source.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/nutrition/domain/barcode_identity.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_identity.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/features/nutrition/services/barcode_food_contract.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/barcode_runtime_copy.dart';

void main() {
  test('barcode image actions are reviewed in all 25 locales', () {
    expect(
      BarcodeImageRuntimeCopy.supportedTags,
      BilLocalePolicy.productionTags,
    );

    final english = BarcodeImageRuntimeCopy.of('en');
    expect(
      english.noBarcodeFound,
      'No barcode was found in this image. Choose a clearer photo.',
    );
    expect(
      english.imageUnreadable,
      'This barcode image could not be read. Nothing was uploaded.',
    );
    expect(english.chooseImage, 'Choose barcode image');

    for (final tag in BilLocalePolicy.productionTags) {
      final copy = BarcodeImageRuntimeCopy.of(tag);
      expect(copy.noBarcodeFound.trim(), isNotEmpty, reason: tag);
      expect(copy.imageUnreadable.trim(), isNotEmpty, reason: tag);
      expect(copy.chooseImage.trim(), isNotEmpty, reason: tag);
      if (tag != 'en') {
        expect(copy.noBarcodeFound, isNot(english.noBarcodeFound), reason: tag);
        expect(
          copy.imageUnreadable,
          isNot(english.imageUnreadable),
          reason: tag,
        );
        expect(copy.chooseImage, isNot(english.chooseImage), reason: tag);
      }
    }
  });

  test('regional fixtures cover GTIN-8/12/13/14 with valid check digits', () {
    final decoded =
        jsonDecode(
              File(
                'test/fixtures/barcodes/regional_gtins.json',
              ).readAsStringSync(),
            )
            as List<dynamic>;
    expect(decoded.length, greaterThanOrEqualTo(9));
    final lengths = <int>{};
    for (final entry in decoded.cast<Map<String, dynamic>>()) {
      final identity = BarcodeIdentity.parse(entry['value'] as String);
      expect(identity.isValid, isTrue, reason: entry.toString());
      lengths.add(identity.digits.length);
      expect((entry['market'] as String).trim(), isNotEmpty);
    }
    expect(lengths, containsAll(<int>{8, 12, 13, 14}));
  });

  test(
    'normalizes manual separators and Arabic digits but rejects bad check digit',
    () {
      expect(BarcodeIdentity.parse('٤٠٠-٦٣٨١٣٣٣٩٣١').digits, '4006381333931');
      expect(BarcodeIdentity.parse('٤٠٠-٦٣٨١٣٣٣٩٣١').isValid, isTrue);
      expect(BarcodeIdentity.parse('4006381333932').isValid, isFalse);
    },
  );

  test(
    'unified barcode food requires exact GTIN, serving, source and calorie evidence',
    () {
      final identity = BarcodeIdentity.parse('4006381333931');
      expect(BarcodeFoodContract.acceptsUnified(_food(), identity), isTrue);
      expect(
        BarcodeFoodContract.acceptsUnified(_food(sourceLabel: ''), identity),
        isFalse,
      );
      expect(
        BarcodeFoodContract.acceptsUnified(_food(servingGrams: 0), identity),
        isFalse,
      );
      expect(
        BarcodeFoodContract.acceptsUnified(
          _food(caloriesKnown: false),
          identity,
        ),
        isFalse,
      );
    },
  );

  test('tobacco cosmetics and supplements cannot be materialized as food', () {
    for (final kind in <ProductKind>[
      ProductKind.tobacco,
      ProductKind.personalCare,
      ProductKind.household,
      ProductKind.medicine,
      ProductKind.supplement,
    ]) {
      expect(
        BarcodeFoodContract.canMaterializeProduct(_product(kind)),
        isFalse,
        reason: kind.name,
      );
    }
    expect(
      BarcodeFoodContract.canMaterializeProduct(_product(ProductKind.food)),
      isTrue,
    );
  });

  test('barcode serving review copy exists for all five release languages', () {
    final source = readDartLibrarySource(
      'lib/features/nutrition/presentation/barcode_food_review_dialog.dart',
    );
    for (final language in <String>['en', 'ar', 'fr', 'es', 'tr']) {
      expect(source, contains("'$language': _BarcodeReviewCopy"));
    }
    expect(source, contains('barrierDismissible: false'));
    expect(source, contains('food.servingSize'));
    expect(source, contains('food.source'));
    expect(source, contains('food.verified'));
  });

  test('barcode runtime errors exist for all five release languages', () {
    final source = File(
      'lib/features/nutrition/presentation/barcode_runtime_copy.dart',
    ).readAsStringSync();
    for (final language in <String>['en', 'ar', 'fr', 'es', 'tr']) {
      expect(source, contains("'$language': BarcodeRuntimeCopy"));
    }
    expect(source, contains('GTIN-14'));
    expect(source, contains('will not invent nutrition values'));
  });

  test(
    'barcode runtime errors resolve without English fallback in deep 20',
    () {
      const tags = <String>{
        'de',
        'it',
        'pt-BR',
        'pt-PT',
        'ur',
        'fa',
        'hi',
        'id',
        'ms',
        'ja',
        'ko',
        'zh-Hans',
        'zh-Hant',
        'ru',
        'bn',
        'vi',
        'th',
        'pl',
        'nl',
        'uk',
      };
      final english = BarcodeRuntimeCopy.of('en');
      for (final tag in tags) {
        final copy = BarcodeRuntimeCopy.of(tag);
        expect(copy.invalidTitle, isNot(english.invalidTitle), reason: tag);
        expect(copy.notFoundTitle, isNot(english.notFoundTitle), reason: tag);
        expect(
          copy.unavailableTitle,
          isNot(english.unavailableTitle),
          reason: tag,
        );
        expect(
          <String>[
            copy.invalidTitle,
            copy.invalidBody,
            copy.notFoundTitle,
            copy.notFoundBody,
            copy.unavailableTitle,
            copy.unavailableBody,
          ].join(),
          isNot(contains('ZXQP')),
          reason: tag,
        );
      }
    },
  );
}

UnifiedFood _food({
  String sourceLabel = 'Open Food Facts',
  double servingGrams = 100,
  bool caloriesKnown = true,
}) => UnifiedFood(
  id: 'barcode-food',
  name: 'Test food',
  barcode: '4006381333931',
  serving: FoodServing(amount: 100, unit: 'g', grams: servingGrams),
  nutrients: <FoodNutrient, NutrientAmount>{
    FoodNutrient.calories: caloriesKnown
        ? const NutrientAmount.known(120)
        : const NutrientAmount.missing(),
  },
  source: FoodDataSource.branded,
  sourceLabel: sourceLabel,
  verified: true,
  isCustom: false,
);

ProductIdentity _product(ProductKind kind) => ProductIdentity(
  barcode: '4006381333931',
  kind: kind,
  name: kind.name,
  source: 'fixture',
  confidence: ProductIdentityConfidence.high,
);
