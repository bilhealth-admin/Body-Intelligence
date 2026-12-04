import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../daily_log/domain/diary_day_evidence.dart';
import 'diary_event_sync_codec.dart';
import 'local_data_account_boundary.dart';

final class DiaryEventCaptureIntent {
  const DiaryEventCaptureIntent._({
    required this.ownerId,
    required this.scope,
    required this.epoch,
    required this.eventUuid,
    required this.operationId,
    required this.evidence,
    required this.exerciseLine,
    required this._token,
    required this._raw,
  });

  final String ownerId;
  final DiaryEventSyncScope scope;
  final String epoch;
  final String eventUuid;
  final String operationId;
  final DiaryDayEvidence? evidence;
  final Map<String, Object?>? exerciseLine;
  final String _token;
  final String _raw;

  bool get isDelete => evidence == null;
}

/// Captures explicit local edits without requiring a network connection or a
/// scope key. The existing owner/epoch journal retires these rows with its grant.
final class DiaryEventCapture {
  DiaryEventCapture(this._database)
    : _preferences = PreferencesRepository(_database);

  static final _visits = Expando<bool Function()>();
  static const _uuidPattern =
      r'[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}';
  static final _uuid = RegExp('^$_uuidPattern\$');
  static final _captureKey = RegExp(
    r'^cloud\.diaryEvents\.v1\.'
    '$_uuidPattern'
    r'\.(water_evidence|exercise_history)\.epoch\.'
    '$_uuidPattern'
    r'\.capture\.'
    '$_uuidPattern\$',
  );

  final AppDatabase _database;
  final PreferencesRepository _preferences;

  static String scopeStoragePrefix(String owner, DiaryEventSyncScope scope) =>
      'cloud.diaryEvents.v1.$owner.${scope.wireName}.';

  static bool isCapturePreferenceKey(String key) => _captureKey.hasMatch(key);

  /// Register the current authenticated visit before enabling local capture.
  /// Disposing an older visit cannot unregister its successor.
  void Function() registerVisit(bool Function() isCurrent) {
    bool visit() => isCurrent();
    _visits[_database] = visit;
    return () {
      if (identical(_visits[_database], visit)) _visits[_database] = null;
    };
  }

  Future<void> recordPutInCurrentTransaction({
    required DiaryEventSyncScope scope,
    required String eventUuid,
    required DiaryDayEvidence evidence,
    Map<String, Object?>? exerciseLine,
  }) async {
    final grant = await _active(scope);
    if (grant == null || !_uuid.hasMatch(eventUuid)) return;
    Map<String, Object?>? projection;
    if (scope == DiaryEventSyncScope.exerciseHistory) {
      if (exerciseLine == null) return;
      try {
        projection = DiaryEventSyncCodec.validatedExerciseLine(
          exerciseLine,
          eventUuid,
          evidence,
        );
      } on FormatException {
        // Some historical/local-only exercise shapes have no v1 projection.
        return;
      }
    } else if (exerciseLine != null) {
      throw ArgumentError('Water evidence does not carry an exercise line');
    }

    final prefix = _epochPrefix(grant.owner, scope, grant.epoch);
    final admitted = '${prefix}admitted.$eventUuid';
    if (await _preferences.get(admitted) != null || !_current(grant.visit)) {
      return;
    }
    final raw = jsonEncode({
      'operationId': const Uuid().v4(),
      'evidence': evidence.encode(),
      'exercise': projection,
    });
    // Reserve space for the encrypted owner and epoch binding in v1.
    if (utf8.encode(raw).length > 10000) return;
    await _preferences.setManyInCurrentTransaction({
      '${prefix}capture.$eventUuid': raw,
      admitted: '1',
    });
  }

  Future<void> recordDeleteInCurrentTransaction({
    required DiaryEventSyncScope scope,
    required String eventUuid,
    required bool hasEvidence,
    bool requireAdmission = false,
  }) async {
    final grant = await _active(scope);
    if (grant == null || !_uuid.hasMatch(eventUuid)) return;
    final prefix = _epochPrefix(grant.owner, scope, grant.epoch);
    final admissionKey = '${prefix}admitted.$eventUuid';
    final admitted = await _preferences.get(admissionKey);
    if (admitted == 'deleted' ||
        (admitted == null && (!hasEvidence || requireAdmission)) ||
        !_current(grant.visit)) {
      return;
    }
    // Coalesce an unsealed put into an explicit delete. A previously sealed
    // put remains in the journal and is acknowledged before this promotion.
    await _preferences.setManyInCurrentTransaction({
      '${prefix}capture.$eventUuid': jsonEncode({
        'operationId': const Uuid().v4(),
        'evidence': null,
        'exercise': null,
      }),
      admissionKey: 'deleted',
    });
  }

  Future<List<DiaryEventCaptureIntent>> pending({
    required String ownerId,
    required DiaryEventSyncScope scope,
    required String epoch,
    String? afterEventUuid,
    int limit = 50,
  }) => _database.transaction(() async {
    RangeError.checkValueInInterval(limit, 1, 50, 'limit');
    if (afterEventUuid != null && !_uuid.hasMatch(afterEventUuid)) {
      throw ArgumentError.value(afterEventUuid, 'afterEventUuid');
    }
    final grant = await _active(scope);
    if (grant == null || grant.owner != ownerId || grant.epoch != epoch) {
      return const [];
    }
    final prefix = '${_epochPrefix(ownerId, scope, epoch)}capture.';
    final rows =
        await (_database.select(_database.preferences)
              ..where(
                (row) =>
                    row.key.isBiggerThanValue(
                      '$prefix${afterEventUuid ?? ''}',
                    ) &
                    row.key.isSmallerThanValue(
                      '${prefix.substring(0, prefix.length - 1)}/',
                    ),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.key)])
              ..limit(limit))
            .get();
    if (!_current(grant.visit)) return const [];
    return List.unmodifiable([
      for (final row in rows)
        _decodeIntent(
          grant,
          scope,
          row.key.substring(prefix.length),
          row.value,
        ),
    ]);
  });

  /// Consume the exact snapshot while promoting its sealed operation inside
  /// the journal transaction. A newer delete can supersede an inspected put.
  Future<bool> consumeInCurrentTransaction(
    DiaryEventCaptureIntent intent,
  ) async {
    final grant = await _active(intent.scope);
    if (grant == null ||
        grant.owner != intent.ownerId ||
        grant.epoch != intent.epoch ||
        grant.token != intent._token) {
      return false;
    }
    final key =
        '${_epochPrefix(grant.owner, intent.scope, grant.epoch)}capture.${intent.eventUuid}';
    if (await _preferences.get(key) != intent._raw || !_current(grant.visit)) {
      return false;
    }
    await _preferences.remove(key);
    return true;
  }

  Future<_CaptureGrant?> _active(DiaryEventSyncScope scope) async {
    final visit = _visits[_database];
    final owner = _database.localOwnerId;
    if (visit == null || !visit() || owner == null || !_uuid.hasMatch(owner)) {
      return null;
    }
    final raw = await _preferences.get(
      '${scopeStoragePrefix(owner, scope)}consent',
    );
    if (raw == null) return null;
    final Object? grant;
    try {
      grant = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (grant is! Map<String, Object?> ||
        grant['captureEnabled'] != true ||
        grant['epoch'] is! String ||
        !_uuid.hasMatch(grant['epoch'] as String) ||
        grant['token'] is! String ||
        !_uuid.hasMatch(grant['token'] as String) ||
        await LocalDataAccountBoundary(_database).readBoundOwnerId() != owner ||
        !_current(visit)) {
      return null;
    }
    return (
      owner: owner,
      epoch: grant['epoch']! as String,
      token: grant['token']! as String,
      visit: visit,
    );
  }

  bool _current(bool Function() visit) =>
      identical(_visits[_database], visit) && visit();

  static String _epochPrefix(
    String owner,
    DiaryEventSyncScope scope,
    String epoch,
  ) => '${scopeStoragePrefix(owner, scope)}epoch.$epoch.';

  static DiaryEventCaptureIntent _decodeIntent(
    _CaptureGrant grant,
    DiaryEventSyncScope scope,
    String uuid,
    String raw,
  ) {
    final value = jsonDecode(raw);
    if (!_uuid.hasMatch(uuid) ||
        value is! Map<String, Object?> ||
        value['operationId'] is! String ||
        !_uuid.hasMatch(value['operationId'] as String) ||
        !value.containsKey('evidence') ||
        !value.containsKey('exercise') ||
        value.length != 3) {
      throw const FormatException('Invalid saved diary event capture');
    }
    final evidence = switch (value['evidence']) {
      final String encoded => DiaryDayEvidence.decode(encoded),
      null => null,
      _ => throw const FormatException('Invalid captured diary evidence'),
    };
    final exercise = value['exercise'];
    final needsExercise =
        evidence != null && scope == DiaryEventSyncScope.exerciseHistory;
    if ((needsExercise && exercise is! Map<String, Object?>) ||
        (!needsExercise && exercise != null)) {
      throw const FormatException('Invalid captured exercise occurrence');
    }
    return DiaryEventCaptureIntent._(
      ownerId: grant.owner,
      scope: scope,
      epoch: grant.epoch,
      eventUuid: uuid,
      operationId: value['operationId']! as String,
      evidence: evidence,
      exerciseLine: needsExercise
          ? DiaryEventSyncCodec.validatedExerciseLine(
              exercise! as Map<String, Object?>,
              uuid,
              evidence,
            )
          : null,
      token: grant.token,
      raw: raw,
    );
  }
}

typedef _CaptureGrant = ({
  String owner,
  String epoch,
  String token,
  bool Function() visit,
});
