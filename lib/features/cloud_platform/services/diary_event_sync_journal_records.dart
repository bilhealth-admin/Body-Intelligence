part of 'diary_event_sync_journal.dart';

final class _DiaryEventHead {
  String? eventUuid;
  int revision = 0;
  int sequence = 0;
  bool tombstone = false;
  String? fingerprint;
  String? parked;
  DiaryEventApplyOutcome? outcome;

  _DiaryEventHead();

  factory _DiaryEventHead.decode(String raw) {
    final value = _object(jsonDecode(raw));
    return _DiaryEventHead()
      ..eventUuid = value['eventUuid'] == null
          ? null
          : _identifier(value['eventUuid'])
      ..revision = _sequence(value['revision'])
      ..sequence = _sequence(value['sequence'])
      ..tombstone = value['tombstone']! as bool
      ..fingerprint = value['fingerprint'] as String?
      ..parked = value['parked'] as String?
      ..outcome = value['outcome'] == null
          ? null
          : DiaryEventApplyOutcome.values.byName(value['outcome']! as String);
  }

  String encode() => jsonEncode({
    'eventUuid': eventUuid,
    'revision': revision,
    'sequence': sequence,
    'tombstone': tombstone,
    'fingerprint': fingerprint,
    'parked': parked,
    'outcome': outcome?.name,
  });

  void advance(int revision, int sequence, bool tombstone) {
    this.revision = revision;
    this.sequence = sequence;
    this.tombstone = tombstone;
    fingerprint = null;
    parked = null;
    outcome = null;
  }

  DiaryEventJournalHead get view => (
    eventUuid: eventUuid,
    revision: revision,
    sequence: sequence,
    tombstone: tombstone,
    outcome: outcome,
  );
}

final class _RemoteChange {
  const _RemoteChange(
    this.key,
    this.revision,
    this.sequence,
    this.tombstone,
    this.wire,
    this.fingerprint,
    this.opened,
  );

  final String key;
  final int revision;
  final int sequence;
  final bool tombstone;
  final String wire;
  final String fingerprint;
  final OpenedDiaryEvent? opened;

  static Future<_RemoteChange> open(
    DiaryEventSyncCodec codec,
    Map<String, Object?> row,
  ) async {
    final key = row['record_key'];
    final revision = _sequence(row['record_revision']);
    final sequence = _sequence(row['change_sequence']);
    final tombstone = row['tombstone'];
    final sealed = row['sealed'];
    if (key is! String ||
        !_recordKey.hasMatch(key) ||
        revision == 0 ||
        sequence == 0 ||
        tombstone is! bool ||
        row.length != 5 ||
        !row.containsKey('sealed') ||
        (tombstone ? sealed != null : sealed is! Map<String, Object?>)) {
      throw const FormatException('Invalid diary event journal record');
    }
    final wire = jsonEncode(_canonical(row));
    final opened = tombstone
        ? null
        : await codec.open(
            recordKey: key,
            recordRevision: revision,
            sealed: sealed! as Map<String, Object?>,
          );
    return _RemoteChange(
      key,
      revision,
      sequence,
      tombstone,
      wire,
      sha256.convert(utf8.encode(wire)).toString(),
      opened,
    );
  }
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
final _recordKey = RegExp(r'^[0-9a-f]{64}$');

String _identifier(Object? value) {
  if (value is! String || !_uuid.hasMatch(value)) {
    throw const FormatException('Invalid diary event journal identity');
  }
  return value;
}

int _sequence(Object? value) {
  if (value is! int || value < 0 || value > 9007199254740991) {
    throw const FormatException('Invalid diary event journal sequence');
  }
  return value;
}

Map<String, Object?> _object(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Invalid diary event journal object');
  }
  return value;
}

Map<String, Object?> _readOperation(String raw) {
  final operation = _object(jsonDecode(raw));
  _identifier(operation['operation_id']);
  final key = operation['record_key'];
  final mutation = operation['mutation'];
  final sealed = operation['sealed'];
  if (key is! String ||
      !_recordKey.hasMatch(key) ||
      operation.length != 5 ||
      !operation.containsKey('sealed') ||
      jsonEncode(operation) != raw ||
      _sequence(operation['expected_revision']) >= 9007199254740991 ||
      (mutation == 'put'
          ? sealed is! Map<String, Object?>
          : mutation != 'delete' || sealed != null)) {
    throw const FormatException('Invalid diary event journal operation');
  }
  return Map.unmodifiable({
    ...operation,
    if (sealed is Map<String, Object?>)
      'sealed': Map<String, Object?>.unmodifiable(sealed),
  });
}

Object? _canonical(Object? raw) {
  if (raw is! Map<String, Object?>) return raw;
  return {
    for (final key in raw.keys.toList()..sort()) key: _canonical(raw[key]),
  };
}
