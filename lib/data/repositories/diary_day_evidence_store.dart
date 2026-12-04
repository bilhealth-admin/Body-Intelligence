import '../../features/daily_log/domain/diary_day_evidence.dart';
import '../database/app_database.dart';
import 'preferences_repository.dart';

enum DiaryDayEvidenceKind { food, water, exercise }

/// Uses the same owner-scoped database as the event. A UUID is stable across
/// reopen/restore. An older event with no receipt retains unknown provenance.
final class DiaryDayEvidenceStore {
  DiaryDayEvidenceStore(AppDatabase database)
    : _database = database,
      _preferences = PreferencesRepository(database);

  final AppDatabase _database;
  final PreferencesRepository _preferences;
  static const preferencePrefix = 'diary.eventDay.v1.';

  static String _prefix(DiaryDayEvidenceKind kind) =>
      '$preferencePrefix${kind.name}.';

  static String _key(DiaryDayEvidenceKind kind, String eventUuid) =>
      '${_prefix(kind)}$eventUuid';

  Future<DiaryDayEvidence?> read(
    DiaryDayEvidenceKind kind,
    String eventUuid,
  ) async {
    final value = await _preferences.get(_key(kind, eventUuid));
    return value == null ? null : DiaryDayEvidence.decode(value);
  }

  Future<Map<String, DiaryDayEvidence>> readForEvents(
    DiaryDayEvidenceKind kind,
    Iterable<String> eventUuids,
  ) async {
    final keys = eventUuids.map((uuid) => _key(kind, uuid)).toSet().toList();
    final prefix = _prefix(kind);
    final evidence = <String, DiaryDayEvidence>{};
    const batchSize = 400;
    for (var offset = 0; offset < keys.length; offset += batchSize) {
      final selected = keys.skip(offset).take(batchSize);
      final rows = await (_database.select(
        _database.preferences,
      )..where((row) => row.key.isIn(selected))).get();
      for (final row in rows) {
        evidence[row.key.substring(prefix.length)] = DiaryDayEvidence.decode(
          row.value,
        );
      }
    }
    return evidence;
  }

  Future<void> insertInCurrentTransaction({
    required DiaryDayEvidenceKind kind,
    required String eventUuid,
    required String storedDayKey,
    required DiaryDayEvidence evidence,
  }) async {
    if (storedDayKey != evidence.dayKey) {
      throw StateError('Diary day evidence does not match the saved event day');
    }
    await _preferences.setManyInCurrentTransaction({
      _key(kind, eventUuid): evidence.encode(),
    });
  }

  Future<void> removeInCurrentTransaction({
    required DiaryDayEvidenceKind kind,
    required Iterable<String> eventUuids,
  }) => _preferences.removeManyInCurrentTransaction(
    eventUuids.map((eventUuid) => _key(kind, eventUuid)),
  );
}
