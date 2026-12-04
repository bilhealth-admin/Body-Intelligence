import 'package:body_intelligence_log/features/nutrition/services/meal_voice_candidate.dart';
import 'package:flutter_test/flutter_test.dart';

List<MealVoiceReviewItem> items(MealVoiceCandidate candidate) =>
    candidate.reviewItems.isEmpty
    ? candidate.pendingReviewItems
    : candidate.reviewItems;

Iterable<(String, double?, String?)> portions(MealVoiceCandidate candidate) =>
    items(candidate).map((row) => (row.foodQuery, row.amount, row.unit));

void main() {
  const expected = [('حليب', 1.5, 'cup'), ('شوفان', null, null)];

  test('one and a half cups belong only to the named milk', () {
    for (final transcript in [
      'كاسة ونص حليب مع شوفان',
      'كاسة و نص حليب وشوفان',
      'كأسًا وَ نِصْفًا من حليب، وشوفان',
    ]) {
      final voice = MealVoiceCandidateParser.parse(
        transcript: transcript,
        localeId: 'ar-JO',
      );
      final typed = MealVoiceCandidateParser.parseTyped(
        phrase: transcript,
        localeId: 'ar-JO',
      );
      expect(voice.originalTranscript, transcript);
      expect(portions(voice), expected);
      expect(portions(typed), expected);
      final milk = items(voice).first;
      expect(
        milk.resolveReviewedPortion(
          enteredAmount: 1.5,
          selectedUnit: 'g',
          selectedBasisAmount: 100,
        ),
        isNull,
      );
      expect(
        milk.resolveReviewedPortion(
          enteredAmount: 1.5,
          selectedUnit: 'cup',
          selectedBasisAmount: 1,
        ),
        (quantity: 1.5, quantityInGrams: false),
      );
    }
  });

  test('a typed line break still separates the second food', () {
    final typed = MealVoiceCandidateParser.parseTyped(
      phrase: 'كاسة و نص حليب\nشوفان',
      localeId: 'ar',
    );
    expect(portions(typed), expected);
    final separateLines = MealVoiceCandidateParser.parseTyped(
      phrase: 'كوب\nونص حليب',
      localeId: 'ar',
    );
    expect(items(separateLines).map((row) => row.amount), [null, null]);
  });

  test(
    'ambiguous half piece stays separate and a finjan keeps its own unit',
    () {
      final halfPiece = MealVoiceCandidateParser.parse(
        transcript: 'كوب و نص موزة',
        localeId: 'ar-JO',
      );
      expect(portions(halfPiece), [('', null, 'cup'), ('موزة', .5, 'piece')]);
      expect(items(halfPiece).first.spokenPortion, 'كوب');
      final finjan = MealVoiceCandidateParser.parse(
        transcript: 'فنجان ونصف قهوة',
        localeId: 'ar',
      );
      expect(portions(finjan), [('قهوة', 1.5, 'فنجان')]);
    },
  );
}
