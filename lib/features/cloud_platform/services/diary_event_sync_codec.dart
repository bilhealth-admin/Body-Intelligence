import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../daily_log/domain/diary_day_evidence.dart';
import 'aes_gcm_cloud_payload_cipher.dart';

enum DiaryEventSyncScope {
  waterEvidence('water_evidence'),
  exerciseHistory('exercise_history');

  const DiaryEventSyncScope(this.wireName);

  final String wireName;
}

typedef OpenedDiaryEvent = ({
  String eventUuid,
  String operationId,
  DiaryDayEvidence evidence,
  Map<String, Object?>? exerciseLine,
});

/// V1 sidecar addressing and encryption. This stream does not use the
/// historical hydration envelope or its account key.
final class DiaryEventSyncCodec {
  factory DiaryEventSyncCodec({
    required String ownerId,
    required DiaryEventSyncScope scope,
    required String epoch,
    required Uint8List scopeKey,
    required SystemAesGcmPrimitive primitive,
  }) {
    if (!_uuid.hasMatch(ownerId) ||
        !_uuid.hasMatch(epoch) ||
        scopeKey.length != 32) {
      throw const FormatException('Invalid diary event scope key binding');
    }
    Uint8List derive(String purpose) => Uint8List.fromList(
      Hmac(sha256, scopeKey)
          .convert(
            utf8.encode(
              jsonEncode([_schema, purpose, ownerId, scope.wireName, epoch]),
            ),
          )
          .bytes,
    );
    final encryptionKey = derive('encrypt');
    try {
      return DiaryEventSyncCodec._(
        ownerId,
        scope,
        epoch,
        derive('record-identity'),
        AesGcmCloudPayloadCipher(encryptionKey, primitive: primitive),
      );
    } finally {
      encryptionKey.fillRange(0, encryptionKey.length, 0);
    }
  }

  DiaryEventSyncCodec._(
    this.ownerId,
    this.scope,
    this.epoch,
    this._identityKey,
    this._cipher,
  );

  static const _schema = 'bil.diary-events.v1';
  static const _maxSafeSequence = 9007199254740991;
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static final _recordKey = RegExp(r'^[0-9a-f]{64}$');

  final String ownerId;
  final DiaryEventSyncScope scope;
  final String epoch;
  final Uint8List _identityKey;
  final AesGcmCloudPayloadCipher _cipher;

  String recordKeyFor(String eventUuid) {
    if (!_uuid.hasMatch(eventUuid)) {
      throw const FormatException('Malformed diary event UUID');
    }
    return Hmac(sha256, _identityKey)
        .convert(
          utf8.encode(jsonEncode([ownerId, scope.wireName, epoch, eventUuid])),
        )
        .toString();
  }

  Future<Map<String, Object?>> put({
    required String eventUuid,
    required String operationId,
    required int expectedRevision,
    required DiaryDayEvidence evidence,
    Map<String, Object?>? exerciseLine,
  }) async {
    final key = recordKeyFor(eventUuid);
    _validateOperation(operationId, expectedRevision);
    final body = <String, Object?>{
      'schema': _schema,
      'owner': ownerId,
      'scope': scope.wireName,
      'epoch': epoch,
      'recordKey': key,
      'eventUuid': eventUuid,
      'operationId': operationId,
      'mutation': 'put',
      'revision': expectedRevision + 1,
      'dayEvidence': jsonDecode(evidence.encode()),
      'exercise': ?_exerciseProjection(exerciseLine, eventUuid, evidence),
    };
    final sealed = await _cipher.encrypt(body);
    if (utf8.encode(jsonEncode(sealed)).length > 16 * 1024) {
      throw const FormatException(
        'Diary event envelope exceeds the wire limit',
      );
    }
    return Map.unmodifiable({
      'operation_id': operationId,
      'record_key': key,
      'expected_revision': expectedRevision,
      'mutation': 'put',
      'sealed': Map<String, Object?>.unmodifiable(sealed),
    });
  }

  Map<String, Object?> delete({
    required String eventUuid,
    required String operationId,
    required int expectedRevision,
  }) {
    _validateOperation(operationId, expectedRevision);
    return Map.unmodifiable({
      'operation_id': operationId,
      'record_key': recordKeyFor(eventUuid),
      'expected_revision': expectedRevision,
      'mutation': 'delete',
      'sealed': null,
    });
  }

  Future<OpenedDiaryEvent> open({
    required String recordKey,
    required int recordRevision,
    required Map<String, Object?> sealed,
  }) async {
    if (!_recordKey.hasMatch(recordKey) ||
        recordRevision < 1 ||
        recordRevision > _maxSafeSequence ||
        sealed.length != 4 ||
        utf8.encode(jsonEncode(sealed)).length > 16 * 1024) {
      throw const FormatException('Invalid sealed diary event record');
    }
    final body = await _cipher.decrypt(sealed);
    final eventUuid = body['eventUuid'];
    final operationId = body['operationId'];
    final diaryEvidence = body['dayEvidence'];
    if (body['schema'] != _schema ||
        body['owner'] != ownerId ||
        body['scope'] != scope.wireName ||
        body['epoch'] != epoch ||
        body['recordKey'] != recordKey ||
        body['mutation'] != 'put' ||
        body['revision'] is! int ||
        body['revision'] != recordRevision ||
        eventUuid is! String ||
        recordKeyFor(eventUuid) != recordKey ||
        operationId is! String ||
        !_uuid.hasMatch(operationId) ||
        diaryEvidence is! Map<String, Object?> ||
        body.length !=
            (scope == DiaryEventSyncScope.exerciseHistory ? 11 : 10)) {
      throw const FormatException('Diary event envelope binding mismatch');
    }
    final evidence = DiaryDayEvidence.decode(jsonEncode(diaryEvidence));
    final canonicalEvidence =
        jsonDecode(evidence.encode()) as Map<String, Object?>;
    if (canonicalEvidence.length != diaryEvidence.length ||
        !canonicalEvidence.entries.every(
          (entry) => diaryEvidence[entry.key] == entry.value,
        )) {
      throw const FormatException('Noncanonical diary day evidence');
    }
    final exercise = body['exercise'];
    if (exercise != null && exercise is! Map<String, Object?>) {
      throw const FormatException('Invalid diary exercise occurrence');
    }
    return (
      eventUuid: eventUuid,
      operationId: operationId,
      evidence: evidence,
      exerciseLine: _exerciseProjection(
        exercise as Map<String, Object?>?,
        eventUuid,
        evidence,
      ),
    );
  }

  static void _validateOperation(String operationId, int expectedRevision) {
    if (!_uuid.hasMatch(operationId) ||
        expectedRevision < 0 ||
        expectedRevision >= _maxSafeSequence) {
      throw const FormatException('Invalid diary event operation binding');
    }
  }

  Map<String, Object?>? _exerciseProjection(
    Map<String, Object?>? line,
    String eventUuid,
    DiaryDayEvidence evidence,
  ) {
    if (scope == DiaryEventSyncScope.waterEvidence && line == null) return null;
    if (scope != DiaryEventSyncScope.exerciseHistory || line == null) {
      throw const FormatException('Invalid diary exercise occurrence');
    }
    return validatedExerciseLine(line, eventUuid, evidence);
  }

  static Map<String, Object?> validatedExerciseLine(
    Map<String, Object?> line,
    String eventUuid,
    DiaryDayEvidence evidence,
  ) {
    if (line['eventUuid'] != eventUuid ||
        !_boundedText(line['id'], 200) ||
        line['recordedAt'] != evidence.eventInstant.toIso8601String()) {
      throw const FormatException('Invalid diary exercise occurrence');
    }
    final source = line['source'];
    final kind = line['kind'];
    final isKnownExercise = switch (kind) {
      'trusted_workout_routine' =>
        line.length == 7 &&
            _boundedText(line['title'], 200) &&
            _trustedSource(source) &&
            line.containsKey('durationMinutes') &&
            (line['durationMinutes'] == null ||
                _boundedInt(line['durationMinutes'], 1, 1440)),
      'custom_workout_routine' =>
        line.length == 7 &&
            _boundedText(line['title'], 200) &&
            _validMovements(line['movementIds'], line['movementCount']),
      null =>
        _boundedText(line['name'], 200) &&
            _boundedInt(line['minutes'], 5, 120) &&
            (line.length == 5 || (line.length == 9 && _validMet(line))),
      _ => false,
    };
    if (!isKnownExercise) {
      throw const FormatException('Unsupported diary exercise occurrence');
    }
    return Map.unmodifiable({
      ...line,
      if (line['movementIds'] case final List<Object?> ids)
        'movementIds': List<Object?>.unmodifiable(ids),
    });
  }

  static bool _boundedText(Object? value, int max) =>
      value is String && value.trim().isNotEmpty && value.length <= max;

  static bool _boundedInt(Object? value, int min, int max) =>
      value is int && value >= min && value <= max;

  static bool _trustedSource(Object? value) {
    final uri = value is String && value.length <= 1500
        ? Uri.tryParse(value)
        : null;
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  static bool _validMovements(Object? ids, Object? count) =>
      ids is List<Object?> &&
      count is int &&
      count > 0 &&
      ids.length == count &&
      ids.every((id) => _boundedText(id, 200));

  static bool _validMet(Map<String, Object?> line) {
    final met = line['met'];
    return _boundedInt(line['estimatedCaloriesKcal'], 1, 25000) &&
        line['calorieEstimate'] == 'met' &&
        line['affectsCalorieBudget'] == false &&
        met is num &&
        met.isFinite &&
        met >= 1 &&
        met <= 25;
  }
}
