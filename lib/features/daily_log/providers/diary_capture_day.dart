import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/database_provider.dart';
import '../../../data/database/date_keys.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../domain/diary_day_evidence.dart';
import '../domain/diary_day_observation.dart';
import '../domain/diary_day_policy.dart';
import 'daily_log_provider.dart';
import 'diary_day_policy_provider.dart';

export '../domain/diary_day_observation.dart' show captureLocalDiaryDayEvidence;

/// Capture visits keep their entry day while permission, photography and
/// review continue. An explicit date requires no clock or zone reassignment.
Future<DiaryDayAssignment?> resolveDiaryCaptureDay({
  required ProviderContainer container,
  required AppDatabase database,
  required bool Function() isCurrent,
  required DateTime enteredAt,
  DateTime? explicitDate,
  DiaryDayAssignment? admittedDay,
}) async {
  bool current() =>
      isCurrent() && identical(container.read(databaseProvider), database);
  if (!current()) return null;
  const calendar = DiaryDayPolicy.calendar();
  final ready = container.read(diaryDayPolicyProvider).asData?.value;
  if (explicitDate != null) {
    return (ready ?? calendar).resolve(
      occurredAt: enteredAt,
      selectedDate: explicitDate,
    );
  }
  if (admittedDay != null) return admittedDay;
  if (ready != null) return ready.resolve(occurredAt: enteredAt);

  // A returning user can enter before the policy stream first emits. Read the
  // same owner store rather than temporarily assigning their date to midnight.
  final preferences = container.read(preferencesRepositoryProvider);
  if (preferences.localOwnerId != database.localOwnerId) return null;
  final stored = await preferences.get(diaryDayPolicyPreferenceKey);
  if (!current()) return null;
  final confirmed = container.read(diaryDayPolicyProvider).asData?.value;
  if (confirmed != null) return confirmed.resolve(occurredAt: enteredAt);
  if (stored == null || stored == calendar.encode()) {
    return calendar.resolve(occurredAt: enteredAt);
  }
  final zones = await container.read(diaryDayTimeZonesProvider.future);
  if (!current()) return null;
  final loaded = container.read(diaryDayPolicyProvider).asData?.value;
  return (loaded ?? DiaryDayPolicy.decode(stored, locationForId: zones.get))
      .resolve(occurredAt: enteredAt);
}

Future<DiaryDayEvidence?> captureSelectedDiaryDayEvidence(
  WidgetRef ref, {
  required DateTime diaryDate,
  required DateTime occurredAt,
}) async {
  final currentKey = dayKeyFor(diaryDate);
  final admitted = ref.read(selectedDiaryDayAssignmentProvider);
  final assignment = admitted?.dayKey == currentKey
      ? admitted
      : ref
            .read(diaryDayPolicyProvider)
            .asData
            ?.value
            .resolve(occurredAt: occurredAt);
  // Legacy and imported callers may provide only a date. Never fabricate how
  // a nonmatching historical day was originally chosen.
  if (assignment == null || assignment.dayKey != currentKey) return null;
  return captureLocalDiaryDayEvidence(assignment, occurredAt: occurredAt);
}
