import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../support/dart_library_source.dart';

void main() {
  test('R2 diary keeps food detail focused and persists exercise', () {
    final mealEntry = [
      'lib/features/daily_log/daily_log_meal_entry.dart',
      'lib/features/daily_log/daily_log_meal_search.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final inputSections = readDartLibrarySource(
      'lib/features/daily_log/presentation/daily_log_input_sections.dart',
    );
    final page = File(
      'lib/features/daily_log/daily_log_page_layout.dart',
    ).readAsStringSync();
    final actions = [
      'lib/features/daily_log/daily_log_page_actions.dart',
      'lib/features/daily_log/daily_log_mutation_actions.dart',
      'lib/features/daily_log/daily_log_capture_actions.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');

    expect(mealEntry, contains("Key('daily-log-meal-type-field')"));
    expect(mealEntry, isNot(contains("Key('daily-log-serving-choices')")));
    expect(
      mealEntry,
      isNot(contains('selectedFood!.servingSize * multiplier')),
    );
    expect(
      mealEntry,
      contains('quantity.text = _foodPortionInputText(amount)'),
    );
    expect(
      mealEntry,
      contains("intl.NumberFormat('0.##########', 'en').format(amount)"),
    );
    expect(inputSections, contains("Key('daily-log-note-field')"));
    expect(inputSections, contains("Key('daily-log-exercise-section')"));
    expect(actions, contains('exerciseNotesDraftDate'));
    expect(actions, contains('DailyExerciseNotesCodec.decode('));
    expect(actions, contains('compose(manualText: exerciseNotes.text)'));
    expect(actions, contains('nextExerciseNotes'));
    expect(
      page,
      contains('onNotesChanged: (_) {'),
      reason: 'Manual exercise drafts are tracked for the selected diary day.',
    );
    expect(
      actions.indexOf('final quantityValue = _parsePositiveQuantity'),
      lessThan(actions.indexOf('addReviewedMealItemsAtomically')),
    );
  });
}
