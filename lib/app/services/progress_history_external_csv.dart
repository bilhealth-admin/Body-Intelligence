part of 'progress_history_csv.dart';

final class _ExternalProgressHistoryCsv {
  const _ExternalProgressHistoryCsv(this.kind, this.indices, this.columnCount);

  final ProgressHistoryKind kind;
  final Map<String, int> indices;
  final int columnCount;

  static const _mealColumns = <String, String>{
    'meal': 'label',
    'meal name': 'label',
    'calories': 'energyKcal',
    'calories (kcal)': 'energyKcal',
    'energy (kcal)': 'energyKcal',
    'protein (g)': 'proteinG',
    'carbohydrates (g)': 'carbohydrateG',
    'carbs (g)': 'carbohydrateG',
    'fat (g)': 'fatG',
    'fiber': 'fiberG',
    'fiber (g)': 'fiberG',
    'dietary fiber (g)': 'fiberG',
    'sugar': 'totalSugarsG',
    'sugar (g)': 'totalSugarsG',
    'sugars (g)': 'totalSugarsG',
    'total sugars (g)': 'totalSugarsG',
    'sodium (mg)': 'sodiumMg',
    'saturated fat': 'saturatedFatG',
    'saturated fat (g)': 'saturatedFatG',
  };

  static const _workoutColumns = <String, String>{
    'exercise': 'label',
    'exercise name': 'label',
    'workout': 'label',
    'workout name': 'label',
    'exercise minutes': 'durationMinutes',
    'minutes': 'durationMinutes',
    'duration (min)': 'durationMinutes',
    'duration (minutes)': 'durationMinutes',
    'exercise calories': 'energyKcal',
    'exercise calories (kcal)': 'energyKcal',
    'calories burned': 'energyKcal',
    'calories burned (kcal)': 'energyKcal',
    'sets': 'sets',
    'reps per set': 'repsPerSet',
    'pounds': 'weightLb',
    'weight (lb)': 'weightLb',
    'weight (lbs)': 'weightLb',
    'weight (kg)': 'weightKg',
    'note': 'note',
    'notes': 'note',
  };

  static const _foodDetailColumns = {
    'food',
    'food name',
    'food item',
    'food item name',
    'product',
    'ingredients',
    'quantity',
    'serving size',
  };

  static const _mealAmounts = [
    'energyKcal',
    'proteinG',
    'carbohydrateG',
    'fatG',
    'fiberG',
    'totalSugarsG',
    'sodiumMg',
    'saturatedFatG',
  ];
  static const _workoutAmounts = [
    'durationMinutes',
    'energyKcal',
    'sets',
    'repsPerSet',
    'weightKg',
    'weightLb',
  ];

  static final _spaces = RegExp(r'[\s\u00a0]+');
  static final _headingSeparators = RegExp(r'[\s_\-\u00a0]+');
  static final _arabicMarks = RegExp(r'[\u0640\u064b-\u065f\u0670]');
  static final _unsafeLabel = RegExp(r'[\u0000-\u001f\u007f-\u009f]');

  static ProgressHistoryDocument? decode(
    List<String> headers,
    List<List<String>> records,
  ) {
    final names = [
      for (final header in headers)
        header.toLowerCase().replaceAll(_headingSeparators, ' ').trim(),
    ];
    if (!names.contains('date') ||
        names.contains('recordtype') ||
        names.contains('record type')) {
      return null;
    }
    final hasMeal = names.any((name) => _mealColumns[name] == 'label');
    final hasWorkout = names.any((name) => _workoutColumns[name] == 'label');
    if (hasMeal == hasWorkout) return null;
    final kind = hasMeal
        ? ProgressHistoryKind.mealSummary
        : ProgressHistoryKind.workout;
    if (hasMeal && names.any(_foodDetailColumns.contains)) return null;
    final aliases = hasMeal ? _mealColumns : _workoutColumns;
    final indices = <String, int>{};
    final ignored = <String>[];
    for (var index = 0; index < names.length; index++) {
      final name = names[index];
      final field = name == 'date' ? 'date' : aliases[name];
      if (field == null) {
        if (headers[index].isNotEmpty) ignored.add(headers[index]);
        continue;
      }
      if (indices.containsKey(field)) {
        throw const FormatException('progress_csv_header');
      }
      indices[field] = index;
    }
    if (hasMeal
        ? !indices.containsKey('energyKcal')
        : !indices.containsKey('durationMinutes') &&
              !(indices.containsKey('sets') &&
                  indices.containsKey('repsPerSet'))) {
      return null;
    }
    if (indices.containsKey('weightKg') && indices.containsKey('weightLb')) {
      throw const FormatException('progress_csv_header');
    }

    final parser = _ExternalProgressHistoryCsv(kind, indices, headers.length);
    final typeIndex = names.indexOf('type');
    return ProgressHistoryDocument(
      List.unmodifiable(headers),
      List.unmodifiable([
        for (var index = 1; index < records.length; index++)
          parser._parse(index + 1, records[index], typeIndex),
      ]),
      externalKind: kind,
      ignoredColumns: List.unmodifiable(ignored),
    );
  }

  ProgressHistoryInput _parse(int row, List<String> cells, int typeIndex) {
    ProgressHistoryInput skip(ProgressHistoryRowIssue issue) =>
        (row: row, value: null, issue: issue);
    const invalid = ProgressHistoryRowIssue.invalid;
    const unsupported = ProgressHistoryRowIssue.unsupported;
    if (cells.length != columnCount) return skip(invalid);

    String raw(String field) => switch (indices[field]) {
      final int index => cells[index],
      _ => '',
    };

    final day = _calendarDay(raw('date').trim());
    if (day == null) return skip(invalid);
    final label = raw('label').trim().replaceAll(_spaces, ' ');
    if (label.length > 160 || _unsafeLabel.hasMatch(label)) {
      return skip(invalid);
    }
    final isMeal = kind == ProgressHistoryKind.mealSummary;
    final canonicalLabel = isMeal
        ? _mealSlot(label)
        : _exerciseLabel(label, typeIndex < 0 ? '' : cells[typeIndex]);
    if (canonicalLabel == null) return skip(unsupported);

    // A meal must fit the persisted unit-evidence snapshot during preview.
    final maximum = isMeal ? 1e9 : 9007199254740991;
    final fields = isMeal ? _mealAmounts : _workoutAmounts;
    final values = <String, double>{};
    for (final field in fields) {
      final cell = raw(field).trim();
      if (cell.isEmpty) continue;
      final amount = ProgressHistoryCsv._amount(cell);
      if (amount == null || amount > maximum) return skip(invalid);
      final isCount = field == 'sets' || field == 'repsPerSet';
      if (isCount && amount != amount.truncateToDouble()) return skip(invalid);
      if (amount == 0 && (isCount || field == 'durationMinutes')) continue;
      if (field == 'weightLb') {
        values['weightKg'] = amount * 0.45359237;
      } else {
        values[field] = amount;
      }
    }
    if (isMeal && !values.containsKey('energyKcal')) return skip(invalid);
    if (!isMeal) {
      final hasStrength =
          values.containsKey('sets') && values.containsKey('repsPerSet');
      if (!values.containsKey('durationMinutes') && !hasStrength) {
        return skip(unsupported);
      }
    }

    final note = raw('note');
    if (note.length > 4096) return skip(invalid);
    return (
      row: row,
      value: ProgressHistoryRecord(
        kind: kind,
        date: day,
        dayKey: dayKeyFor(day),
        values: Map.unmodifiable(values),
        label: canonicalLabel,
        mealSummarySource: isMeal
            ? ProgressHistoryMealSource.myFitnessPal
            : null,
        note: note.trim().isEmpty ? null : note,
      ),
      issue: null,
    );
  }

  // The export's calendar day is authoritative. A UTC offset must not shift the
  // imported summary to another day on a device with a different time zone.
  static DateTime? _calendarDay(String value) {
    final date = ProgressHistoryCsv._localCalendar(value);
    if (date != null) return date;
    final timestamp = ProgressHistoryCsv._timestamp.firstMatch(value);
    if (timestamp == null || ProgressHistoryCsv._date(value) == null) {
      return null;
    }
    return ProgressHistoryCsv._localCalendar(timestamp[1]!);
  }

  static String? _mealSlot(String label) {
    return switch (label.toLowerCase().replaceAll(_arabicMarks, '')) {
      'breakfast' ||
      'فطور' ||
      'الفطور' ||
      'فطار' ||
      'الفطار' ||
      'افطار' ||
      'الافطار' ||
      'إفطار' ||
      'الإفطار' => 'breakfast',
      'lunch' || 'غداء' || 'الغداء' || 'غدا' || 'الغدا' => 'lunch',
      'dinner' || 'عشاء' || 'العشاء' || 'عشا' || 'العشا' => 'dinner',
      'snack' ||
      'snacks' ||
      'سناك' ||
      'سناكس' ||
      'وجبة خفيفة' ||
      'الوجبة الخفيفة' ||
      'وجبات خفيفة' ||
      'الوجبات الخفيفة' => 'snack',
      _ => null,
    };
  }

  static String? _exerciseLabel(String label, String type) {
    final normalized = label.toLowerCase();
    final normalizedType = type.trim().toLowerCase();
    const trackerRows = {
      'steps',
      'step count',
      'daily steps',
      'daily calorie burn',
      'calories burned',
      'calorie adjustment',
      'tracker',
      'الخطوات',
      'عدد الخطوات',
      'السعرات المحروقة',
    };
    if (label.isEmpty ||
        trackerRows.contains(normalized) ||
        trackerRows.contains(normalizedType) ||
        normalized.endsWith(' calorie adjustment') ||
        normalized.endsWith(' calorie burn')) {
      return null;
    }
    return label;
  }
}
