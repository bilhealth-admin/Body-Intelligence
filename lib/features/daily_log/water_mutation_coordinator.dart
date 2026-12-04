import '../../data/database/app_database.dart' show WaterEntry;
import '../../data/repositories/water_repository.dart';
import 'domain/diary_day_evidence.dart';

enum WaterMutationOutcome { success, failure, alreadyBusy, skipped }

/// Serializes water mutations shared by the diary controls.
///
/// The UI listens to [onBusyChanged] so every input/navigation affordance is
/// locked for the same operation window. Repository failures are returned to
/// the caller and never optimistically remove a visible entry.
final class WaterMutationCoordinator {
  WaterMutationCoordinator({required this.onBusyChanged});

  final void Function(bool busy) onBusyChanged;
  bool _busy = false;

  bool get busy => _busy;

  Future<WaterMutationOutcome> add({
    required WaterRepository repository,
    required DateTime occurredAt,
    required int amountMl,
    DateTime? diaryDate,
    Future<bool> Function()? canWrite,
    Future<DiaryDayEvidence?> Function()? captureEvidence,
    bool Function()? isCurrent,
    bool exportCurrentEvent = false,
  }) => _run(canWrite, () async {
    final evidence = await captureEvidence?.call();
    if (isCurrent?.call() == false) {
      throw StateError('Water diary visit changed');
    }
    await repository.recordManualWater(
      occurredAt: occurredAt,
      amountMl: amountMl,
      diaryDate: diaryDate,
      evidence: evidence,
      exportCurrentEvent: exportCurrentEvent,
      isCurrent: isCurrent,
    );
  });

  Future<WaterMutationOutcome> delete({
    required WaterRepository repository,
    required int id,
    Future<bool> Function()? canWrite,
  }) => _run(canWrite, () => repository.delete(id));

  Future<WaterMutationOutcome> edit({
    required WaterRepository repository,
    required WaterEntry entry,
    required int amountMl,
    required Future<bool> Function() canWrite,
    required bool Function() isCurrent,
  }) => _run(
    canWrite,
    () => repository.updateAmount(
      entry: entry,
      amountMl: amountMl,
      isCurrent: isCurrent,
    ),
  );

  Future<WaterMutationOutcome> _run(
    Future<bool> Function()? canWrite,
    Future<void> Function() operation,
  ) async {
    if (_busy) return WaterMutationOutcome.alreadyBusy;
    _busy = true;
    onBusyChanged(true);
    try {
      if (canWrite != null && !await canWrite()) {
        return WaterMutationOutcome.skipped;
      }
      await operation();
      return WaterMutationOutcome.success;
    } on Object {
      return WaterMutationOutcome.failure;
    } finally {
      _busy = false;
      onBusyChanged(false);
    }
  }
}
