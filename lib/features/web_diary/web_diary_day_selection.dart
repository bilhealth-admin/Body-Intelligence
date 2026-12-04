import 'package:timezone/timezone.dart' as tz;

import '../../data/database/app_database.dart';
import '../../data/repositories/preferences_repository.dart';
import '../daily_log/domain/diary_day_policy.dart';
import '../daily_log/providers/diary_day_policy_configuration.dart'
    show diaryDayPolicyPreferenceKey;

/// The caller must finish binding the authenticated owner before subscribing.
/// This observes only the signed-in owner's browser database.
Stream<DiaryDayPolicy> watchWebDiaryDayPolicy({
  required AppDatabase database,
  required String ownerId,
  required bool Function() isCurrent,
  required Future<tz.LocationDatabase> Function() loadLocations,
}) {
  void checkOwner() {
    if (!isCurrent() || database.localOwnerId != ownerId) {
      throw StateError('The diary owner changed.');
    }
  }

  checkOwner();
  return PreferencesRepository(
    database,
  ).watch(diaryDayPolicyPreferenceKey).asyncMap((stored) async {
    checkOwner();
    try {
      return DiaryDayPolicy.decode(
        stored,
        locationForId: (_) => throw const _NeedsTimeZones(),
      );
    } on _NeedsTimeZones {
      final locations = await loadLocations();
      checkOwner();
      return DiaryDayPolicy.decode(stored, locationForId: locations.get);
    }
  });
}

final class _NeedsTimeZones implements Exception {
  const _NeedsTimeZones();
}

/// A selected civil date wins over policy updates and day boundaries.
final class WebDiaryDaySelection {
  DiaryDayPolicy? policy;
  DateTime? _selected;

  DiaryDayAssignment? currentAssignment(DateTime now) =>
      _selected == null ? policy?.resolve(occurredAt: now) : null;

  DiaryDayAssignment? assignmentForWrite(DateTime now) {
    final selected = _selected;
    if (selected == null) return currentAssignment(now);
    return (policy ?? const DiaryDayPolicy.calendar()).resolve(
      occurredAt: now,
      selectedDate: selected,
    );
  }

  DateTime? dateAt(DateTime now) =>
      _selected ?? currentAssignment(now)?.civilDate;

  void choose(DateTime date) {
    _selected = DateTime.utc(date.year, date.month, date.day);
  }

  void followCurrentDay() => _selected = null;

  static DateTime step(DateTime date, int days) =>
      DateTime.utc(date.year, date.month, date.day + days);
}
