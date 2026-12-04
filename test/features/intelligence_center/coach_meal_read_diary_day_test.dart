import 'package:body_intelligence_log/features/intelligence_center/app_commands/coach_meal_read_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = CoachMealReadParser();

  test(
    'a common relative suffix binds both dates to the selected diary day',
    () {
      final plan = parser.recognize('قارن الغداء مع العشاء أمس');
      final day = DateTime(2026, 11, 1);
      expect(plan.needsDiaryDay, isTrue);
      expect(plan.resolve(day).request!.columns.map((column) => column.day), [
        DateTime(2026, 10, 31),
        DateTime(2026, 10, 31),
      ]);
      final qualified = parser.recognize(
        'compare lunch today nutrition with dinner yesterday',
      );
      expect(
        qualified.resolve(day).request!.columns.map((column) => column.day),
        [DateTime(2026, 11, 1), DateTime(2026, 10, 31)],
      );
    },
  );

  test(
    'same-meal mixed comparison is checked only after binding relative day',
    () {
      final plan = parser.recognize(
        'compare lunch today with lunch on 2026-10-09',
      );
      final earlier = plan.resolve(DateTime(2026, 10, 8));
      expect(earlier.request!.columns.map((column) => column.day), [
        DateTime(2026, 10, 8),
        DateTime(2026, 10, 9),
      ]);
      expect(
        plan.resolve(DateTime(2026, 10, 9)).state,
        CoachMealReadIntentState.clarification,
      );
    },
  );

  test(
    'absolute dates bypass diary policy and invalid dates ask for clarification',
    () {
      final plan = parser.recognize('اعرض الغداء بتاريخ ٢٠٢٦-١٠-٠٩');
      expect(plan.needsDiaryDay, isFalse);
      expect(
        plan.resolve(DateTime(2025)).request!.columns.single.day,
        DateTime(2026, 10, 9),
      );
      expect(
        parser.recognize('show lunch on 2026-02-30').state,
        CoachMealReadIntentState.clarification,
      );
    },
  );
}
