import 'dart:convert';

import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:flutter_test/flutter_test.dart';

ProgressHistoryDocument decodeRows(List<List<Object>> rows) {
  final csv = rows
      .map(
        (row) => row
            .map((value) => '"${value.toString().replaceAll('"', '""')}"')
            .join(','),
      )
      .join('\r\n');
  return ProgressHistoryCsv.decode(utf8.encode('\uFEFF$csv'));
}

void main() {
  test('imports the reported 20-column meal summary as explicit totals', () {
    final document = decodeRows([
      [
        'Date',
        'Meal',
        'Calories',
        'Fat (g)',
        'Saturated Fat',
        'Polyunsaturated Fat',
        'Monounsaturated Fat',
        'Trans Fat',
        'Cholesterol',
        'Sodium (mg)',
        'Potassium',
        'Carbohydrates (g)',
        'Fiber',
        'Sugar',
        'Protein (g)',
        'Vitamin A',
        'Vitamin C',
        'Calcium',
        'Iron',
        'Note',
      ],
      [
        '2026-01-06',
        'Breakfast',
        '٢٠٠٫٥',
        '',
        '1.1',
        '0.1',
        '1.0',
        '0',
        '5',
        '75',
        '22',
        '30',
        '',
        '4',
        '0',
        '1',
        '2',
        '3',
        '4',
        'Export note',
      ],
    ]);

    final record = document.rows.single.value!;
    expect(document.externalKind, ProgressHistoryKind.mealSummary);
    expect(document.usesDeviceCalendar, isFalse);
    expect(
      document.ignoredColumns,
      containsAll(['Vitamin A', 'Potassium', 'Note']),
    );
    expect(record.dayKey, '2026-01-06');
    expect(record.label, 'breakfast');
    expect(record.note, isNull);
    expect(record.values, {
      'energyKcal': 200.5,
      'saturatedFatG': 1.1,
      'sodiumMg': 75.0,
      'carbohydrateG': 30.0,
      'totalSugarsG': 4.0,
      'proteinG': 0.0,
    });
  });

  test('uses the exported day and deduplicates normalized meal slots', () {
    final first = decodeRows([
      [' DATE ', 'MEAL', 'Calories', 'Protein (g)'],
      ['2026-01-06T23:30:00-11:00', '  سناك ', '190', '5'],
    ]).rows.single.value!;
    final second = decodeRows([
      ['Protein (g)', 'Date', 'Meal name', 'Energy (kcal)'],
      ['٥٫٠', '2026-01-06', 'SNACKS', '190.0'],
    ]).rows.single.value!;

    expect(first.key, 'mealSummary:2026-01-06:snack');
    expect(first.key, second.key);
    expect(first.content, second.content);
    expect(first.date.hour, 12);
  });

  test('recognizes workouts without importing tracker rows', () {
    final document = decodeRows([
      [
        'Date',
        'Exercise',
        'Type',
        'Exercise Calories',
        'Exercise Minutes',
        'Sets',
        'Reps Per Set',
        'Pounds',
        'Steps',
        'Note',
      ],
      [
        '2026-01-06',
        'Treadmill walk',
        'Cardio',
        '120',
        '25',
        '',
        '',
        '',
        '',
        'Easy, then brisk',
      ],
      [
        '2026-01-06',
        'Deadlift',
        'Strength',
        '',
        '0',
        '3',
        '5',
        '220',
        '',
        '=workout note',
      ],
      ['2026-01-06', 'Steps', 'Tracker', '90', '30', '', '', '', '1700', ''],
      [
        '2026-01-06',
        'Fitbit Calorie Adjustment',
        'Cardio',
        '180',
        '35',
        '',
        '',
        '',
        '',
        '',
      ],
      [
        '2026-01-06',
        'Front squat',
        'Strength',
        '',
        '',
        '3.5',
        '5',
        '200',
        '',
        '',
      ],
    ]);

    expect(document.externalKind, ProgressHistoryKind.workout);
    expect(document.ignoredColumns, containsAll(['Steps', 'Type']));
    final cardio = document.rows[0].value!;
    expect(cardio.key, 'workout:2026-01-06:treadmill walk');
    expect(cardio.values, {'durationMinutes': 25.0, 'energyKcal': 120.0});
    expect(cardio.note, 'Easy, then brisk');

    final strength = document.rows[1].value!;
    expect(strength.note, '=workout note');
    expect(strength.values['durationMinutes'], isNull);
    expect(strength.values['energyKcal'], isNull);
    expect(strength.values['sets'], 3);
    expect(strength.values['repsPerSet'], 5);
    expect(strength.values['weightKg'], closeTo(99.7903214, 0.0000001));
    expect(document.rows.skip(2).map((row) => row.issue), [
      ProgressHistoryRowIssue.unsupported,
      ProgressHistoryRowIssue.unsupported,
      ProgressHistoryRowIssue.invalid,
    ]);
  });

  test(
    'rejects individual foods and conflicting aliases as unsupported formats',
    () {
      expect(
        () => decodeRows([
          ['Date', 'Meal', 'Calories', 'Food Name'],
          ['2026-01-06', 'Lunch', '100', 'Individual food'],
        ]),
        throwsFormatException,
      );
      expect(
        () => decodeRows([
          ['Date', 'Meal', 'Calories', 'Energy (kcal)'],
          ['2026-01-06', 'Lunch', '100', '120'],
        ]),
        throwsFormatException,
      );

      final document = decodeRows([
        ['Date', 'Meal', 'Calories'],
        ['2026-02-30', 'Lunch', '100'],
        ['2026-01-06', 'Custom meal', '100'],
        ['2026-01-06', 'العشاء', ''],
        ['2026-01-06', 'العشاء', '0'],
      ]);
      expect(document.rows.map((row) => row.issue), [
        ProgressHistoryRowIssue.invalid,
        ProgressHistoryRowIssue.unsupported,
        ProgressHistoryRowIssue.invalid,
        null,
      ]);
      expect(document.rows.last.value!.label, 'dinner');
      expect(document.rows.last.value!.values['energyKcal'], 0);
    },
  );
}
