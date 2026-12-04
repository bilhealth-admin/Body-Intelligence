import 'dart:io';

import 'package:body_intelligence_log/features/nutrition/services/food_search_assistance.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_search_normalizer.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_search_text_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const assistance = FoodSearchAssistance();

  test('expands Arabic and misspelled chicken queries', () {
    expect(assistance.expand('دجاج'), contains('chicken'));
    expect(assistance.expand('شيكن'), contains('chicken'));
    expect(assistance.expand('chek'), contains('chicken'));
    expect(assistance.expand('chiken'), contains('chicken'));
  });

  test('keeps known concepts searchable inside a longer phrase', () {
    expect(assistance.expand('بطيخ الكيوي'), contains('watermelon'));
  });

  test(
    'Arabic plain Greek yogurt keeps both qualifiers for identity matching',
    () {
      for (final query in [
        'زبادي يوناني سادة',
        'زبادي يوناني بدون نكهة',
        'لبن يوناني سادة',
      ]) {
        expect(
          assistance.identityVariants(query),
          contains('yogurt greek plain'),
        );
        expect(assistance.identityVariants(query), isNot(contains('yogurt')));
      }
      expect(
        assistance.identityVariants('زبادي يوناني سادة مع موز'),
        isNot(contains('yogurt greek plain')),
      );
    },
  );

  test(
    'a repeated Arabic final letter can repair a reviewed identity token',
    () {
      expect(
        assistance.identityVariants('زبادى يونانىى'),
        contains('yogurt greek'),
      );
      expect(assistance.identityVariants('حليبب'), contains('milk'));
      expect(assistance.explicitCorrectionFor('زبادى يونانىى'), isNull);
      expect(
        assistance.identityVariants('زبادي يونانيي بالتوت'),
        isNot(contains('yogurt greek')),
      );
      expect(
        assistance.identityVariants('قريضض'),
        isNot(contains('cottage cheese')),
      );
    },
  );

  test('reviewed Arabic phrases retain an explicitly stated preparation', () {
    expect(
      assistance.identityVariants('أوراق الجوت النيئة'),
      contains('jute potherb raw'),
    );
    expect(
      assistance.identityVariants('الجوت مسلوق'),
      contains('jute potherb boiled'),
    );
    expect(
      assistance.identityVariants('بامية مطبوخة'),
      contains('okra cooked'),
    );
    expect(assistance.expand('بامية مطبوخة'), isNot(contains('cooked')));
    expect(
      assistance.identityVariants('أوراق الجوت المشوية مع الأرز'),
      isNot(contains('jute potherb')),
    );
  });

  test(
    'English molokhia aliases retain the leaf preparation and dish terms',
    () {
      const matcher = FoodSearchTextMatcher();
      const raw = 'Jute, potherb, raw';
      const cooked = 'Jute, potherb, cooked, boiled, drained, without salt';
      bool matches(String query, String food) => matcher
          .match(
            query: query,
            queryVariants: assistance.identityVariants(query),
            primaryName: food,
          )
          .matches;

      expect(matches('raw molokhia leaves', raw), isTrue);
      expect(matches('raw molokhia leaves', cooked), isFalse);
      expect(matches('cooked molokhiya leaves', cooked), isTrue);
      expect(matches('cooked molokhiya leaves', raw), isFalse);
      expect(matches('molokhiya leaf', raw), isTrue);
      expect(matches('molokhiya leaf', cooked), isTrue);
      expect(matches('molokhia soup', cooked), isFalse);
    },
  );

  test('does not rewrite the valid food or brand term rise as rice', () {
    expect(assistance.expand('rise'), isNot(contains('rice')));
    expect(assistance.explicitCorrectionFor('rise'), isNull);
  });

  test('reviewed Arabic typing prefixes expand only to the intended food', () {
    expect(assistance.expand('خي'), unorderedEquals(['خي', 'cucumber']));
    expect(assistance.identityVariants('خي'), contains('cucumber'));
    expect(assistance.correctionFor('خي'), isNull);
    expect(assistance.explicitCorrectionFor('خي'), isNull);
    expect(assistance.expand('بام'), unorderedEquals(['بام', 'okra']));
    expect(assistance.identityVariants('بام'), contains('okra'));
    expect(assistance.explicitCorrectionFor('بام'), isNull);
  });

  test('localizes the reviewed raw banana identity', () {
    expect(assistance.arabicNameFor('Bananas, raw'), 'موز نيّئ');
    expect(assistance.arabicNameFor('Pepper, banana, raw'), isNot('موز نيّئ'));
  });

  test('generates useful Arabic names', () {
    expect(assistance.arabicNameFor('Chicken, ground, raw'), contains('دجاج'));
    expect(assistance.arabicNameFor('APPLES, FUJI'), 'تفاح فوجي');
  });

  test('localizes common cucumber USDA variants without losing meaning', () {
    expect(
      assistance.arabicNameFor('Cucumber, with peel, raw'),
      'خيار بقشره نيّئ',
    );
    expect(
      assistance.arabicNameFor('Pickles, cucumber, dill or kosher dill'),
      'مخلل خيار شبت كوشير',
    );
    expect(
      assistance.arabicNameFor('Cucumber, peeled, raw'),
      'خيار مقشّر نيّئ',
    );
  });

  test('does not publish lossy Arabic display names', () {
    expect(
      assistance.arabicNameFor(
        'Duck, scoter, white-winged, meat (Alaska Native)',
      ),
      isNull,
    );
    expect(
      assistance.arabicNameFor('Chicken breast roasted skinless'),
      'دجاج صدر مشوي بدون جلد',
    );
  });

  test(
    'preserves the reviewed Deglet Noor cultivar name and exact identity',
    () {
      expect(assistance.arabicNameFor('Dates, deglet noor'), 'تمر دقلة نور');
      expect(assistance.arabicNameFor('Dates, medjool'), isNot('تمر دقلة نور'));
      for (final alias in ['تمر دقلة نور', 'دقلة نور']) {
        expect(
          assistance.identityVariants(alias),
          contains('dates deglet noor'),
        );
        expect(assistance.explicitCorrectionFor(alias), isNull);
      }
      expect(
        assistance.identityVariants('تمر دقلة نور بالحليب'),
        isNot(contains('dates deglet noor')),
      );
      expect(
        assistance.identityVariants('تمر دقلة نون'),
        isNot(contains('dates deglet noor')),
      );
    },
  );

  test('expands common food names independently of UI language', () {
    expect(assistance.expand('яблоко'), contains('apple'));
    expect(assistance.expand('りんご'), contains('apple'));
    expect(assistance.expand('鸡肉'), contains('chicken'));
    expect(assistance.expand('आलू'), contains('potato'));
    expect(assistance.expand('มันฝรั่ง'), contains('potato'));
  });

  test('empty-state correction never invents a fuzzy neighbouring food', () {
    expect(assistance.explicitCorrectionFor('chiken'), 'chicken');
    expect(assistance.explicitCorrectionFor('totally unknown dish'), isNull);

    final foodPage = File(
      'lib/features/nutrition/food_page.dart',
    ).readAsStringSync();
    expect(foodPage, contains('_assistance.explicitCorrectionFor(trimmed)'));
    expect(foodPage, isNot(contains('_assistance.correctionFor(trimmed)')));
  });

  test('normalizer preserves every supported writing system', () {
    expect(FoodSearchNormalizer.normalize('ЯБЛОКО'), 'яблоко');
    expect(FoodSearchNormalizer.normalize('りんご'), 'りんご');
    expect(FoodSearchNormalizer.normalize('鸡肉'), '鸡肉');
    expect(FoodSearchNormalizer.normalize('आलू'), 'आलू');
    expect(FoodSearchNormalizer.normalize('มันฝรั่ง'), 'มันฝรั่ง');
  });
}
