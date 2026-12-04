part of 'daily_log_repository.dart';

final _localExerciseEventUuid = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
);

Set<String> _recordedExerciseUuids(String? notes) {
  if (notes == null) return {};
  final ids = <String>{};
  for (final line in const LineSplitter().convert(notes)) {
    if (!line.contains('"eventUuid"') || !_validExerciseEntry(line)) continue;
    final entry = jsonDecode(line) as Map<String, dynamic>;
    if (entry['eventUuid'] case final String id) ids.add(id);
  }
  return ids;
}

bool _validExerciseEntry(String entry) {
  if (entry.trim() != entry || entry.contains('\n') || entry.contains('\r')) {
    return false;
  }
  try {
    final value = jsonDecode(entry);
    if (value is! Map<String, dynamic>) return false;
    final hasEvent = value.containsKey('eventUuid');
    final eventUuid = value['eventUuid'];
    if (hasEvent &&
        (eventUuid is! String ||
            !_localExerciseEventUuid.hasMatch(eventUuid))) {
      return false;
    }
    final id = value['id'];
    final name = value['name'];
    final minutes = value['minutes'];
    final recordedAt = value['recordedAt'];
    if (hasEvent && value.containsKey('kind')) {
      final title = value['title'];
      final common =
          value.length == 7 &&
          id is String &&
          id.trim().isNotEmpty &&
          title is String &&
          title.trim().isNotEmpty &&
          recordedAt is String &&
          DateTime.tryParse(recordedAt) != null;
      if (!common) return false;
      return switch (value['kind']) {
        'trusted_workout_routine' =>
          value.containsKey('durationMinutes') && value['source'] is String,
        'custom_workout_routine' =>
          value['movementIds'] is List && value['movementCount'] is int,
        _ => false,
      };
    }
    final validWorkout =
        id is String &&
        id.trim().isNotEmpty &&
        id.length <= 128 &&
        name is String &&
        name.trim().isNotEmpty &&
        name.length <= 200 &&
        minutes is int &&
        minutes >= 5 &&
        minutes <= 120 &&
        recordedAt is String &&
        DateTime.tryParse(recordedAt) != null;
    if (!validWorkout) return false;
    final fields = value.length - (hasEvent ? 1 : 0);
    if (fields == 4) return true;
    if (fields != 8) return false;

    final estimatedCalories = value['estimatedCaloriesKcal'];
    final met = value['met'];
    return estimatedCalories is int &&
        estimatedCalories > 0 &&
        estimatedCalories <= 25_000 &&
        value['calorieEstimate'] == 'met' &&
        met is num &&
        met.isFinite &&
        met >= 1 &&
        met <= 25 &&
        value['affectsCalorieBudget'] == false;
  } catch (_) {
    return false;
  }
}

extension _DailyLogExerciseHistory on DailyLogRepository {
  Future<void> _retireExerciseReceiptsInCurrentTransaction(
    Set<String> events, {
    bool captureForSync = true,
    bool requireAdmission = false,
  }) async {
    if (events.isEmpty) return;
    final store = DiaryDayEvidenceStore(_database);
    if (captureForSync) {
      final capture = DiaryEventCapture(_database);
      for (final uuid in events) {
        var hasEvidence = false;
        if (!requireAdmission) {
          try {
            hasEvidence =
                await store.read(DiaryDayEvidenceKind.exercise, uuid) != null;
          } on FormatException {
            // Malformed historical evidence must not stop a local deletion.
          }
        }
        await capture.recordDeleteInCurrentTransaction(
          scope: DiaryEventSyncScope.exerciseHistory,
          eventUuid: uuid,
          hasEvidence: hasEvidence,
          requireAdmission: requireAdmission,
        );
      }
    }
    await store.removeInCurrentTransaction(
      kind: DiaryDayEvidenceKind.exercise,
      eventUuids: events,
    );
  }
}
