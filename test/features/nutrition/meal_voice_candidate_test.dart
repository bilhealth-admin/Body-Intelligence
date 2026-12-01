import 'package:body_intelligence_log/features/nutrition/services/meal_voice_candidate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('voice food candidate parser', () {
    test(
      'extracts an optional reviewed quantity without nutrition guesses',
      () {
        final candidate = MealVoiceCandidateParser.parse(
          transcript: '200 g chicken breast',
          localeId: 'en-US',
        );
        expect(candidate.foodQuery, 'chicken breast');
        expect(candidate.quantity, 200);
        expect(candidate.unit, 'g');
      },
    );

    test('preserves a dialect phrase as an editable search candidate', () {
      final candidate = MealVoiceCandidateParser.parse(
        transcript: 'كوب عدس مطبوخ',
        localeId: 'ar-EG',
      );
      expect(candidate.foodQuery, 'كوب عدس مطبوخ');
      expect(candidate.localeId, 'ar-EG');
    });

    test('keeps reviewed Arabic mass and the stripped food query', () {
      const forms = [
        '150 غرام دجاج',
        '١٥٠ غرام دجاج',
        '١٥٠غ دجاج',
        '۱۵۰ جم دجاج',
      ];
      for (final text in forms) {
        final result = MealVoiceCandidateParser.parse(
          transcript: text,
          localeId: 'ar-JO',
        );
        expect(result.foodQuery, 'دجاج');
        expect(result.massPortion, (amount: 150.0, unit: 'g'));
      }
    });

    test('retains the exact decimal and dry rice descriptor', () {
      final result = MealVoiceCandidateParser.parse(
        transcript: '٠٫٢٥ كغ أرز جاف',
        localeId: 'ar-JO',
      );
      expect(result.foodQuery, 'أرز جاف');
      expect(result.massPortion, (amount: 0.25, unit: 'kg'));
    });

    test(
      'preserves written and Unicode fractions with their declared units',
      () {
        for (final (phrase, query, amount, unit) in [
          ('¾ كوب عدس', 'عدس', .75, 'cup'),
          ('٢ ١⁄٤ لتر زبادي', 'زبادي', 2.25, 'l'),
          ('1⅔ cups tomato soup', 'tomato soup', 1 + 2 / 3, 'cup'),
          ('٢⁄٣ kg tofu', 'tofu', 2 / 3, 'kg'),
        ]) {
          final result = MealVoiceCandidateParser.parse(
            transcript: phrase,
            localeId: 'ar-JO',
          );
          expect(result.originalTranscript, phrase);
          expect(result.foodQuery, query);
          expect(result.quantity, closeTo(amount, 1e-10));
          if (unit == 'kg') {
            expect(result.massPortion?.unit, unit);
          } else {
            expect(result.reviewItems.single.unit, unit);
            expect(result.massPortion, isNull);
          }
        }
        final malformed = MealVoiceCandidateParser.parse(
          transcript: '1/0 cup barley',
          localeId: 'en-US',
        );
        expect(malformed.foodQuery, '1/0 cup barley');
        expect(malformed.reviewItems, isEmpty);
        expect(malformed.quantity, isNull);
      },
    );

    test('keeps separate explicit mass and loaf fractions for review', () {
      const phrase = '١٥٠ غرام دجاج ونص رغيف';
      final result = MealVoiceCandidateParser.parse(
        transcript: phrase,
        localeId: 'ar-JO',
      );
      expect(result.originalTranscript, phrase);
      expect(result.massPortion, isNull);
      expect(
        result.reviewItems.map((row) => (row.foodQuery, row.amount, row.unit)),
        [('دجاج', 150, 'g'), ('رغيف', .5, 'piece')],
      );
    });

    test('keeps explicit household counts and volumes in Arabic review', () {
      const samples = [
        ('بيضتين ونص رغيف', [('بيضة', 2.0, 'piece'), ('رغيف', .5, 'piece')]),
        ('كاسة لبن وحبة موز', [('لبن', 1.0, 'cup'), ('موز', 1.0, 'piece')]),
        (
          'سندويشة شاورما وكاسة مي',
          [('سندويشة شاورما', 1.0, 'piece'), ('مي', 1.0, 'cup')],
        ),
        ('كوباية لبن ونص موزة', [('لبن', 1.0, 'cup'), ('موزة', .5, 'piece')]),
        (
          'كوب رز مطبوخ و١٥٠ غرام دجاج',
          [('رز مطبوخ', 1.0, 'cup'), ('دجاج', 150.0, 'g')],
        ),
        ('كوب شاي بالنعناع', [('شاي بالنعناع', 1.0, 'cup')]),
        ('نص رغيف', [('رغيف', .5, 'piece')]),
      ];
      for (final (transcript, expected) in samples) {
        final candidate = MealVoiceCandidateParser.parse(
          transcript: transcript,
          localeId: 'ar-JO',
        );
        expect(candidate.originalTranscript, transcript);
        expect(candidate.massPortion, isNull, reason: transcript);
        expect(
          candidate.reviewItems
              .map((row) => (row.foodQuery, row.amount, row.unit))
              .toList(),
          expected,
          reason: transcript,
        );
      }
    });

    test('keeps the Arabic loaf portion and asks for the labneh amount', () {
      const phrase = 'ربع رغيف ولبنة';
      for (final candidate in [
        MealVoiceCandidateParser.parse(transcript: phrase, localeId: 'ar-JO'),
        MealVoiceCandidateParser.parseTyped(phrase: phrase, localeId: 'ar-JO'),
      ]) {
        expect(candidate.originalTranscript, phrase);
        expect(candidate.reviewItems, isEmpty);
        expect(
          candidate.pendingReviewItems.map(
            (row) => (row.foodQuery, row.amount, row.unit),
          ),
          [('رغيف', .25, 'piece'), ('لبنة', null, null)],
        );
        expect(candidate.massPortion, isNull);
      }
    });

    test('keeps sweetened and plain tea as separate reviewed servings', () {
      const phrase = 'شربت شايين واحد بسكر وواحد سادة';
      for (final candidate in [
        MealVoiceCandidateParser.parse(transcript: phrase, localeId: 'ar-JO'),
        MealVoiceCandidateParser.parseTyped(phrase: phrase, localeId: 'ar-JO'),
      ]) {
        expect(candidate.originalTranscript, phrase);
        expect(
          candidate.reviewItems.map(
            (row) => (row.foodQuery, row.amount, row.unit),
          ),
          [('شاي بسكر', 1, 'serving'), ('شاي سادة', 1, 'serving')],
        );
        expect(candidate.massPortion, isNull);
        expect(
          candidate.reviewItems.first.resolveReviewedPortion(
            enteredAmount: 1,
            selectedUnit: 'ml',
            selectedBasisAmount: 240,
          ),
          (quantity: 1.0, quantityInGrams: false),
        );
      }
    });

    test('compound names and decimals do not create extra rows', () {
      for (final phrase in [
        '150 g macaroni and cheese',
        '0,5 kg chicken',
        '١٥٠ غرام دجاج ونص زبادي',
        '١٥٠ غرام دجاج ولبن',
        '١٥٠ غرام دجاج ولبن ونص رغيف',
        '١٥٠ غرام دجاج ونص رغيف وجبنة',
        '١٥٠ غرام دجاج و٠ غرام خبز',
      ]) {
        final result = MealVoiceCandidateParser.parse(
          transcript: phrase,
          localeId: 'ar-JO',
        );
        expect(result.reviewItems, isEmpty, reason: phrase);
        expect(result.originalTranscript, phrase);
      }
    });

    test('unsafe and mixed entries never seed single mass fields', () {
      const entries = [
        '١٥٠ غرام دجاج ونص رغيف',
        '150 g chicken and bread',
        '٢٥٠ مل حليب',
        '0 g chicken',
        '-5 g chicken',
        '110 kg chicken',
      ];
      for (final text in entries) {
        final result = MealVoiceCandidateParser.parse(
          transcript: text,
          localeId: 'ar-JO',
        );
        expect(result.originalTranscript, text);
        expect(result.massPortion, isNull);
      }
    });

    test(
      'nonpositive quantities remain editable without a serving default',
      () {
        for (final (phrase, expected) in [
          ('٠ غرام دجاج', 0),
          ('سالب ٥ غرام دجاج', -5),
        ]) {
          final candidate = MealVoiceCandidateParser.parse(
            transcript: phrase,
            localeId: 'ar-JO',
          );
          final item = candidate.reviewItems.single;
          expect(
            (item.foodQuery, item.amount, item.unit),
            ('دجاج', expected, 'g'),
          );
          expect(candidate.massPortion, isNull);
          expect(
            item.resolveReviewedPortion(
              enteredAmount: item.amount,
              selectedUnit: 'g',
              selectedBasisAmount: 100,
            ),
            isNull,
          );
        }

        final mixed = MealVoiceCandidateParser.parse(
          transcript: '١٥٠ غرام دجاج و٠ غرام خبز',
          localeId: 'ar-JO',
        );
        expect(mixed.reviewItems, isEmpty);
        expect(mixed.massPortion, isNull);
        expect(
          mixed.pendingReviewItems.map(
            (item) => (item.foodQuery, item.amount, item.unit),
          ),
          [('دجاج', 150, 'g'), ('خبز', 0, 'g')],
        );
      },
    );

    test('voice prefill is tied to its compatible search and visit', () {
      final draft = MealVoiceSearchDraft();
      final visit = draft.beginCapture();
      final result = MealVoiceCandidateParser.parse(
        transcript: '١٥٠غ دجاج',
        localeId: 'ar-JO',
      );
      draft.accept(visit, result);
      expect(draft.massFor(query: 'دجاج', foodServingUnit: 'g'), (
        amount: 150.0,
        unit: 'g',
      ));
      expect(draft.massFor(query: 'دجاج', foodServingUnit: 'ml'), isNull);
      draft.queryChanged('rice');
      draft.queryChanged('دجاج');
      expect(draft.massFor(query: 'دجاج', foodServingUnit: 'g'), isNull);

      final inFlight = draft.beginCapture();
      draft.invalidate();
      draft.accept(inFlight, result);
      expect(draft.isCurrent(inFlight), isFalse);
      expect(draft.massFor(query: 'دجاج', foodServingUnit: 'g'), isNull);
    });

    test('rejects an empty or unbounded candidate', () {
      expect(
        () => MealVoiceCandidateParser.parse(
          transcript: '   ',
          localeId: 'ar-EG',
        ),
        throwsFormatException,
      );
      expect(
        () => MealVoiceCandidateParser.parse(
          transcript: List.filled(241, 'a').join(),
          localeId: 'en-US',
        ),
        throwsFormatException,
      );
    });
  });

  group('device locale and dialect resolver', () {
    test('prefers the exact Arabic device dialect when installed', () {
      expect(
        MealVoiceLocaleResolver.resolve(
          appLanguage: 'ar',
          deviceLocale: 'ar_JO',
          availableLocales: const ['ar-EG', 'ar-JO', 'en-US'],
        ),
        'ar-JO',
      );
    });

    test('uses a deterministic Arabic fallback supported by the device', () {
      expect(
        MealVoiceLocaleResolver.resolve(
          appLanguage: 'ar',
          deviceLocale: 'en-US',
          availableLocales: const ['ar-SA', 'ar-EG'],
        ),
        'ar-EG',
      );
    });

    test(
      'preserves exact Portuguese region over a different device region',
      () {
        expect(
          MealVoiceLocaleResolver.resolve(
            appLanguage: 'pt-BR',
            deviceLocale: 'pt-PT',
            availableLocales: const ['pt-PT', 'pt-BR'],
          ),
          'pt-BR',
        );
      },
    );

    test('maps exact Chinese script before a conflicting device script', () {
      expect(
        MealVoiceLocaleResolver.resolve(
          appLanguage: 'zh-Hans',
          deviceLocale: 'zh-TW',
          availableLocales: const ['zh-TW', 'zh-CN'],
        ),
        'zh-CN',
      );
      expect(
        MealVoiceLocaleResolver.resolve(
          appLanguage: 'zh-Hant',
          deviceLocale: 'zh-CN',
          availableLocales: const ['zh-CN', 'zh-TW'],
        ),
        'zh-TW',
      );
    });

    test('never falls back to another app language', () {
      expect(
        MealVoiceLocaleResolver.resolve(
          appLanguage: 'tr',
          deviceLocale: 'en-US',
          availableLocales: const ['en-US', 'ar-EG'],
        ),
        isNull,
      );
    });
  });

  test('permission timeout and no-match errors remain distinguishable', () {
    expect(
      classifyMealVoiceFailure('microphone_permission_denied'),
      MealVoiceFailure.permissionDenied,
    );
    expect(
      classifyMealVoiceFailure('speech_timeout'),
      MealVoiceFailure.timeout,
    );
    expect(
      classifyMealVoiceFailure('speech_no_match'),
      MealVoiceFailure.noMatch,
    );
  });
}
