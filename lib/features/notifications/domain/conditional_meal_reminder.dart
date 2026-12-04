import 'package:timezone/timezone.dart' as tz;

import '../../daily_log/domain/diary_day_policy.dart';
import '../../daily_log/domain/diary_meal_slot.dart';
import 'notification_delivery_preferences.dart';

final class MealReminderSlot {
  const MealReminderSlot._(this.name, this.defaultHour);

  static const breakfast = MealReminderSlot._('breakfast', 8);
  static const lunch = MealReminderSlot._('lunch', 13);
  static const dinner = MealReminderSlot._('dinner', 19);
  static const snack = MealReminderSlot._('snack', 16);
  static const values = [breakfast, lunch, dinner, snack];

  final String name;
  final int defaultHour;

  static MealReminderSlot? forId(String id) =>
      values.where((slot) => slot.name == id).firstOrNull ??
      (isCustomDiaryMealSlotId(id) ? MealReminderSlot._(id, 12) : null);

  @override
  bool operator ==(Object other) =>
      other is MealReminderSlot && name == other.name;

  @override
  int get hashCode => name.hashCode;
}

final class MealReminderRule {
  const MealReminderRule({
    required this.slot,
    required this.hour,
    required this.minute,
    required this.enabled,
  });

  final MealReminderSlot slot;
  final int hour;
  final int minute;
  final bool enabled;

  String get mealSlotId => slot.name;
}

typedef MealReminderEligibility = ({String dayKey, String mealSlotId});

typedef MealReminderOccurrence = ({
  MealReminderEligibility eligibility,
  tz.TZDateTime deliveryAt,
});

/// Plans one-shot reminders by phone wall time and the owner's diary day.
/// Limiting the horizon keeps space for other iOS notifications and limits
/// the age of a schedule while the device is offline or the app stays closed.
List<MealReminderOccurrence> planMealReminders({
  required DateTime now,
  required tz.Location phoneZone,
  required DiaryDayPolicy diaryPolicy,
  required NotificationDeliveryPreferences delivery,
  required Iterable<MealReminderRule> rules,
  required Set<MealReminderEligibility> loggedOrRetired,
}) {
  const horizonDays = 7;
  if (delivery.quietHoursEnabled &&
      delivery.quietStartMinutes == delivery.quietEndMinutes) {
    return const [];
  }

  final localNow = tz.TZDateTime.from(now, phoneZone);
  final planned = <MealReminderEligibility, MealReminderOccurrence>{};
  for (var offset = 0; offset < horizonDays; offset++) {
    final date = DateTime.utc(
      localNow.year,
      localNow.month,
      localNow.day + offset,
    );
    for (final rule in rules.where((rule) => rule.enabled)) {
      final intended = _validWallTime(
        phoneZone,
        date,
        rule.hour * 60 + rule.minute,
      );
      if (intended == null) continue;
      final assignment = _diaryDay(diaryPolicy, intended);
      final eligibility = (dayKey: assignment, mealSlotId: rule.mealSlotId);
      if (loggedOrRetired.contains(eligibility)) continue;
      var at = intended;
      if (delivery.isQuietAt(at.hour, at.minute)) {
        final overnight =
            (at.hour * 60 + at.minute) >= delivery.quietEndMinutes;
        final endDate = overnight
            ? DateTime.utc(at.year, at.month, at.day + 1)
            : DateTime.utc(at.year, at.month, at.day);
        final quietEnd = _validWallTime(
          phoneZone,
          endDate,
          delivery.quietEndMinutes,
        );
        if (quietEnd == null ||
            !quietEnd.isAfter(at) ||
            delivery.isQuietAt(quietEnd.hour, quietEnd.minute) ||
            _diaryDay(diaryPolicy, quietEnd) != assignment) {
          continue;
        }
        at = quietEnd;
      }
      if (!at.isAfter(now)) continue;
      planned.putIfAbsent(
        eligibility,
        () => (eligibility: eligibility, deliveryAt: at),
      );
    }
  }

  return planned.values.toList()
    ..sort((left, right) => left.deliveryAt.compareTo(right.deliveryAt));
}

String _diaryDay(DiaryDayPolicy policy, tz.TZDateTime time) => policy
    .resolve(
      occurredAt: time,
      selectedDate: policy.usesDeviceCalendar ? time : null,
    )
    .dayKey;

// Spring-forward gaps and skipped travel days use the next valid minute of
// the same date. The first construction of an overlap is enough; eligibility
// is a civil day plus slot rather than an instant or UTC offset.
tz.TZDateTime? _validWallTime(tz.Location zone, DateTime date, int minutes) {
  for (var minute = minutes; minute < Duration.minutesPerDay; minute++) {
    final at = tz.TZDateTime(
      zone,
      date.year,
      date.month,
      date.day,
      minute ~/ 60,
      minute % 60,
    );
    if (at.year == date.year &&
        at.month == date.month &&
        at.day == date.day &&
        at.hour == minute ~/ 60 &&
        at.minute == minute % 60) {
      return at;
    }
  }
  return null;
}
