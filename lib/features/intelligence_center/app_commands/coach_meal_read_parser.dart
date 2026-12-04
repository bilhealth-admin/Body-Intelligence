// No model numbers, mutation, plan change, or cloud contract is involved.
import '../app_commands/coach_health_adapter.dart';

final class CoachMealReadColumnRequest {
  const CoachMealReadColumnRequest(this.day, this.mealType);
  final DateTime day;
  final String mealType;
}

final class CoachMealReadRequest {
  const CoachMealReadRequest(this.columns);
  final List<CoachMealReadColumnRequest> columns;
  bool get compare => columns.length > 1;
}

enum CoachMealReadIntentState { ignored, clarification, ready }

final class CoachMealReadIntent {
  const CoachMealReadIntent(this.state, [this.request]);
  final CoachMealReadIntentState state;
  final CoachMealReadRequest? request;
}

final class _MealReadTarget {
  const _MealReadTarget(
    this.mealType, {
    this.explicitDay,
    this.offset = 0,
    this.dateSpecified = true,
  });

  final String mealType;
  final DateTime? explicitDay;
  final int offset;
  final bool dateSpecified;

  CoachMealReadColumnRequest resolve(DateTime diaryDay) =>
      CoachMealReadColumnRequest(
        explicitDay ??
            DateTime(diaryDay.year, diaryDay.month, diaryDay.day + offset),
        mealType,
      );
}

/// A recognized meal request can be bound to an owner diary day after access
/// checks. A literal date never depends on the current policy.
final class CoachMealReadPlan {
  const CoachMealReadPlan._(this.state, [this._targets = const []]);

  final CoachMealReadIntentState state;
  final List<_MealReadTarget> _targets;

  bool get needsDiaryDay =>
      _targets.any((target) => target.explicitDay == null);

  CoachMealReadIntent resolve(DateTime diaryDay) {
    if (state != CoachMealReadIntentState.ready) {
      return CoachMealReadIntent(state);
    }
    final columns = [for (final target in _targets) target.resolve(diaryDay)];
    if (columns.length == 2 &&
        columns[0].day == columns[1].day &&
        columns[0].mealType == columns[1].mealType) {
      return const CoachMealReadIntent(CoachMealReadIntentState.clarification);
    }
    return CoachMealReadIntent(
      state,
      CoachMealReadRequest(List.unmodifiable(columns)),
    );
  }
}

final class CoachMealReadParser {
  const CoachMealReadParser();
  static const _types = <String, String>{
    'breakfast': 'breakfast',
    'lunch': 'lunch',
    'dinner': 'dinner',
    'snack': 'snack',
    'الإفطار': 'breakfast',
    'الافطار': 'breakfast',
    'الفطور': 'breakfast',
    'الغداء': 'lunch',
    'العشاء': 'dinner',
    'الوجبة الخفيفة': 'snack',
    'السناك': 'snack',
  };
  static final _meal = _types.keys.map(RegExp.escape).join('|');

  CoachMealReadIntent parse(String input, {required DateTime referenceLocal}) =>
      recognize(input).resolve(referenceLocal);

  CoachMealReadPlan recognize(String input) {
    final normalized = _digits(input.trim()).replaceAll(RegExp(r'\s+'), ' ');
    final value = normalized.toLowerCase();
    final mealAppears = RegExp('(?:$_meal)', unicode: true).hasMatch(value);
    final readAppears = RegExp(
      r'^(?:compare|show|nutrition for|قارن|اعرض|أظهر)(?:\s|$)',
      unicode: true,
    ).hasMatch(value);
    if (!mealAppears || !readAppears) {
      return const CoachMealReadPlan._(CoachMealReadIntentState.ignored);
    }
    if (value.length > 500) {
      return const CoachMealReadPlan._(CoachMealReadIntentState.clarification);
    }
    // Date-qualified sides are parsed independently. A common trailing date
    // is explicit, and assigned to both sides rather than guessed from prose.
    final compare = RegExp(
      r'^(?:compare|قارن(?: بين)?) (.+?)(?: with | vs | and | مع | و)(.+)$',
      unicode: true,
    ).firstMatch(value);
    if (compare != null) {
      final first = _side(compare[1]!.trim());
      final second = _side(compare[2]!.trim());
      if (first == null || second == null) {
        return const CoachMealReadPlan._(
          CoachMealReadIntentState.clarification,
        );
      }
      // If only the second side states a date, that date is the common suffix.
      final a = !first.dateSpecified && second.dateSpecified
          ? _MealReadTarget(
              first.mealType,
              explicitDay: second.explicitDay,
              offset: second.offset,
            )
          : first;
      if (a.mealType == second.mealType &&
          a.explicitDay == second.explicitDay &&
          a.offset == second.offset) {
        return const CoachMealReadPlan._(
          CoachMealReadIntentState.clarification,
        );
      }
      return CoachMealReadPlan._(CoachMealReadIntentState.ready, [a, second]);
    }
    final show = RegExp(
      r'^(?:show|nutrition for|اعرض|أظهر) (.+?)(?: nutrition| nutrients| تغذية)?$',
      unicode: true,
    ).firstMatch(value);
    final column = show == null ? null : _side(show[1]!.trim());
    if (column == null) {
      return const CoachMealReadPlan._(CoachMealReadIntentState.clarification);
    }
    return CoachMealReadPlan._(CoachMealReadIntentState.ready, [column]);
  }

  _MealReadTarget? _side(String input) {
    input = input.replaceAll(
      RegExp(r' (?:nutrition|nutrients|تغذية|المغذيات)(?= |$)'),
      '',
    );
    final match = RegExp(
      '^($_meal)(?: (today|yesterday|اليوم|أمس|امس|(?:on |بتاريخ )?[0-9]{4}-[0-9]{2}-[0-9]{2}))?\$',
      unicode: true,
    ).firstMatch(input);
    if (match == null) return null;
    final type = _types[match[1]];
    if (type == null) return null;
    final rawDay = match[2];
    if (rawDay == null || rawDay == 'today' || rawDay == 'اليوم') {
      return _MealReadTarget(type, dateSpecified: rawDay != null);
    } else if (const {'yesterday', 'أمس', 'امس'}.contains(rawDay)) {
      return _MealReadTarget(type, offset: -1);
    }
    try {
      return _MealReadTarget(
        type,
        explicitDay: parseHealthDay(
          rawDay.replaceFirst(RegExp(r'^(?:on |بتاريخ )'), ''),
        ),
      );
    } on ArgumentError {
      return null;
    }
  }

  String _digits(String text) {
    // Reuse/expose the existing health parser normalizer in final source if
    // feasible; this is only a draft of the same documented input mapping.
    const ar = '٠١٢٣٤٥٦٧٨٩', fa = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < 10; i++) {
      text = text.replaceAll(ar[i], '$i').replaceAll(fa[i], '$i');
    }
    return text;
  }
}
