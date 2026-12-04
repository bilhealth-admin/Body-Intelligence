import '../../../data/database/app_database.dart';
import '../../../data/repositories/diary_day_evidence_store.dart';
import '../../../data/repositories/preferences_repository.dart';
import 'diary_event_sync_journal.dart';

/// Applies the encrypted water receipt only after the ordinary hydration row
/// has arrived. The sidecar never creates or edits a water amount or entry.
final class DiaryWaterEvidenceInbox {
  DiaryWaterEvidenceInbox(AppDatabase database)
    : _database = database,
      _preferences = PreferencesRepository(database),
      _evidence = DiaryDayEvidenceStore(database);

  static const _legacyTombstonePrefix = 'cloud.diaryWaterParentTombstone.v1.';
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  final AppDatabase _database;
  final PreferencesRepository _preferences;
  final DiaryDayEvidenceStore _evidence;

  /// Called only for a tombstone accepted by the existing hydration inbox.
  /// An empty local parent still needs a fence for a later sidecar.
  Future<void> recordLegacyTombstoneInCurrentTransaction(String uuid) async {
    if (!_uuid.hasMatch(uuid)) return;
    final key = '$_legacyTombstonePrefix$uuid';
    if (await _preferences.get(key) != '1') {
      await _preferences.setManyInCurrentTransaction({key: '1'});
    }
    await _removeEvidence(uuid);
  }

  /// Used as the transactional apply callback for the water-only journal.
  Future<DiaryEventApplyOutcome> applyInCurrentTransaction(
    DiaryEventLocalChange change,
  ) async {
    final uuid = change.eventUuid;
    if (change.tombstone) {
      if (uuid != null) await _removeEvidence(uuid);
      return DiaryEventApplyOutcome.applied;
    }
    final opened = change.opened;
    if (opened == null ||
        opened.eventUuid != uuid ||
        opened.exerciseLine != null) {
      throw const FormatException('Invalid hydration evidence sidecar');
    }

    final evidence = opened.evidence;
    if (await _preferences.get('$_legacyTombstonePrefix$uuid') == '1') {
      return DiaryEventApplyOutcome.applied;
    }
    final parent = await (_database.select(
      _database.waterEntries,
    )..where((row) => row.uuid.equals(opened.eventUuid))).getSingleOrNull();
    if (parent == null) return DiaryEventApplyOutcome.deferred;
    if (parent.deletedAt != null) {
      await _removeEvidence(parent.uuid);
      return DiaryEventApplyOutcome.applied;
    }
    // Historic mobile clients store integer epoch seconds; the encrypted
    // receipt carries the full observed instant and may include subseconds.
    int storedSecond(DateTime date) => date.millisecondsSinceEpoch ~/ 1000;
    if (parent.dayKey != evidence.dayKey ||
        storedSecond(parent.occurredAt) !=
            storedSecond(evidence.eventInstant)) {
      return DiaryEventApplyOutcome.review;
    }
    final existing = await _evidence.read(
      DiaryDayEvidenceKind.water,
      parent.uuid,
    );
    if (existing != null) {
      return existing.encode() == evidence.encode()
          ? DiaryEventApplyOutcome.applied
          : DiaryEventApplyOutcome.review;
    }
    await _evidence.insertInCurrentTransaction(
      kind: DiaryDayEvidenceKind.water,
      eventUuid: parent.uuid,
      storedDayKey: parent.dayKey,
      evidence: evidence,
    );
    return DiaryEventApplyOutcome.applied;
  }

  Future<void> _removeEvidence(String uuid) =>
      _evidence.removeInCurrentTransaction(
        kind: DiaryDayEvidenceKind.water,
        eventUuids: [uuid],
      );
}
