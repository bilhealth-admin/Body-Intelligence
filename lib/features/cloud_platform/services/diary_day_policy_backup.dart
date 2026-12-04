import 'dart:convert';

import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../../daily_log/domain/diary_day_policy.dart';
import 'cloud_platform_ports.dart';

typedef DiaryDayPolicyBackupRpc =
    Future<Object?> Function(String name, Map<String, Object?> params);
typedef DiaryDayPolicyBackupOwnerVisit =
    Future<T> Function<T>(Future<T> Function() action);

final class DiaryDayPolicyBackupConflict implements Exception {
  const DiaryDayPolicyBackupConflict();
}

final class DiaryDayPolicyBackupState {
  const DiaryDayPolicyBackupState._(
    this._ownerId,
    this.consentRevision,
    this.consentEpoch,
    this.recordRevision,
    this._payload,
  );

  final String _ownerId;
  final int consentRevision;
  final String? consentEpoch;
  final int recordRevision;
  final Map<String, Object?>? _payload;

  bool get granted => consentEpoch != null;
  bool get hasSavedPolicy => _payload != null;

  bool _matches(DiaryDayPolicyBackupState state) =>
      _ownerId == state._ownerId &&
      consentRevision == state.consentRevision &&
      consentEpoch == state.consentEpoch &&
      recordRevision == state.recordRevision;
}

/// Retain this exact request on retry: encryption must not create a new nonce.
final class DiaryDayPolicyBackupWrite {
  const DiaryDayPolicyBackupWrite._(this._ownerId, this._params);

  final String _ownerId;
  final Map<String, Object?> _params;
}

/// The server decides consent and CAS. This client binds the sealed contents to
/// the signed-in account, exact grant, independent revision and policy schema.
final class DiaryDayPolicyBackupClient {
  DiaryDayPolicyBackupClient({
    required this.ownerId,
    required this._rpc,
    required this._withOwner,
    required this._resolveCipher,
    required this._locationForId,
  }) {
    if (!Uuid.isValidUUID(fromString: ownerId)) {
      throw ArgumentError('Invalid diary policy account identity.');
    }
  }

  static const _scope = 'diary_day_policy';
  static const _sealedSchema = 'bil.diary-day-policy.backup.v1';
  static const _maxRevision = 9007199254740991;
  static final _nonce = RegExp(r'^[A-Za-z0-9_-]{16}$');
  static final _ciphertext = RegExp(r'^[A-Za-z0-9_-]+={0,2}$');

  final String ownerId;
  final DiaryDayPolicyBackupRpc _rpc;
  final DiaryDayPolicyBackupOwnerVisit _withOwner;
  final Future<CloudPayloadCipher?> Function() _resolveCipher;
  final tz.Location Function(String) _locationForId;

  Future<DiaryDayPolicyBackupState> readState() => _withOwner(_readState);

  Future<DiaryDayPolicyBackupState> setConsent({
    required DiaryDayPolicyBackupState expected,
    required bool granted,
  }) => _withOwner(() async {
    _checkOwner(expected._ownerId);
    final state = _decodeState(
      await _rpc('bil_record_diary_day_policy_consent_v1', {
        'p_granted': granted,
        'p_policy_version': '1',
        'p_expected_consent_revision': expected.consentRevision,
      }),
    );
    final unchanged = expected.granted == granted;
    if (state.granted != granted ||
        state.consentRevision !=
            expected.consentRevision + (unchanged ? 0 : 1) ||
        (unchanged
            ? state.consentEpoch != expected.consentEpoch
            : state.recordRevision != 0)) {
      throw const FormatException('Unexpected diary policy consent receipt.');
    }
    return state;
  });

  Future<DiaryDayPolicyBackupWrite> prepareWrite({
    required DiaryDayPolicyBackupState expected,
    required DiaryDayPolicy confirmedPolicy,
    required String operationId,
  }) => _withOwner(() async {
    _checkOwner(expected._ownerId);
    if (!Uuid.isValidUUID(fromString: operationId)) {
      throw ArgumentError('Invalid diary policy operation identity.');
    }
    if (!expected.granted ||
        expected.recordRevision == _maxRevision ||
        !expected._matches(await _readState())) {
      throw const DiaryDayPolicyBackupConflict();
    }
    final policy = _normalizePolicy(jsonDecode(confirmedPolicy.encode()));
    final cipher = await _requireCipher();
    final payload = _sealedEnvelope(
      await cipher.encrypt({
        'schema': _sealedSchema,
        'owner_id': ownerId,
        'consent_epoch': expected.consentEpoch,
        'record_revision': expected.recordRevision + 1,
        'policy': jsonDecode(policy.encode()),
      }),
    );
    return DiaryDayPolicyBackupWrite._(
      ownerId,
      Map.unmodifiable({
        'p_consent_epoch': expected.consentEpoch,
        'p_operation_id': operationId,
        'p_expected_revision': expected.recordRevision,
        'p_payload': payload,
      }),
    );
  });

  Future<int> submit(DiaryDayPolicyBackupWrite request) => _withOwner(() async {
    _checkOwner(request._ownerId);
    final receipt = await _rpc(
      'bil_write_diary_day_policy_v1',
      request._params,
    );
    if (receipt is! Map ||
        receipt.length != 1 ||
        _revision(receipt['record_revision']) !=
            (request._params['p_expected_revision']! as int) + 1) {
      throw const FormatException('Unexpected diary policy write receipt.');
    }
    return receipt['record_revision'] as int;
  });

  Future<({DiaryDayPolicyBackupState state, DiaryDayPolicy? policy})>
  restore() => _withOwner(() async {
    final state = await _readState();
    final payload = state._payload;
    if (payload == null) return (state: state, policy: null);
    final cipher = await _requireCipher();
    final opened = await cipher.decrypt(payload);
    if (opened.length != 5 ||
        opened['schema'] != _sealedSchema ||
        opened['owner_id'] != ownerId ||
        opened['consent_epoch'] != state.consentEpoch ||
        _revision(opened['record_revision']) != state.recordRevision) {
      throw const FormatException('Unbound diary policy payload.');
    }
    final policy = _normalizePolicy(opened['policy']);
    if (!state._matches(await _readState())) {
      throw const DiaryDayPolicyBackupConflict();
    }
    return (state: state, policy: policy);
  });

  Future<DiaryDayPolicyBackupState> _readState() async =>
      _decodeState(await _rpc('bil_diary_day_policy_state_v1', const {}));

  DiaryDayPolicyBackupState _decodeState(Object? raw) {
    if (raw is! Map ||
        raw.length != 8 ||
        raw['protocol_version'] != 1 ||
        raw['scope'] != _scope ||
        raw['consent_policy_version'] != '1' ||
        raw['granted'] is! bool ||
        !raw.containsKey('consent_epoch') ||
        !raw.containsKey('payload')) {
      throw const FormatException('Invalid diary policy capability.');
    }
    final consentRevision = _revision(raw['consent_revision']);
    final epoch = raw['consent_epoch'];
    final recordRevision = _revision(raw['record_revision']);
    final payload = raw['payload'];
    if ((raw['granted'] == true) != (epoch != null) ||
        (epoch != null &&
            (epoch is! String ||
                !Uuid.isValidUUID(fromString: epoch) ||
                consentRevision == 0)) ||
        (epoch == null && recordRevision != 0) ||
        (recordRevision == 0) != (payload == null)) {
      throw const FormatException('Invalid diary policy consent state.');
    }
    return DiaryDayPolicyBackupState._(
      ownerId,
      consentRevision,
      epoch as String?,
      recordRevision,
      payload == null ? null : _sealedEnvelope(payload),
    );
  }

  DiaryDayPolicy _normalizePolicy(Object? policy) {
    if (policy is! Map || policy['version'] != 1) {
      throw const FormatException('Invalid diary policy payload.');
    }
    final mode = policy['mode'];
    final zoneId = policy['zoneId'];
    if ((mode == 'deviceCalendar' && policy.length == 2) ||
        ((mode == 'customCutoff' || mode == 'recordedWake') &&
            policy.length == 4 &&
            zoneId is String &&
            zoneId.length <= 128 &&
            policy['cutoffMinutes'] is int)) {
      return DiaryDayPolicy.decode(
        jsonEncode(policy),
        locationForId: _locationForId,
      );
    }
    throw const FormatException('Invalid diary policy payload.');
  }

  Future<CloudPayloadCipher> _requireCipher() async {
    final cipher = await _resolveCipher();
    if (cipher == null || !cipher.isAvailable) {
      throw StateError('Diary policy backup encryption is unavailable.');
    }
    return cipher;
  }

  void _checkOwner(String captured) {
    if (captured != ownerId) {
      throw StateError('Diary policy backup belongs to a different account.');
    }
  }

  static int _revision(Object? value) {
    if (value is! int || value < 0 || value > _maxRevision) {
      throw const FormatException('Invalid diary policy revision.');
    }
    return value;
  }

  static Map<String, Object?> _sealedEnvelope(Object? value) {
    if (value is! Map ||
        value.length != 4 ||
        value['_bil_cipher_v'] != 1 ||
        value['alg'] != 'A256GCM') {
      throw const FormatException('Invalid sealed diary policy.');
    }
    final nonce = value['nonce'], ciphertext = value['ciphertext'];
    if (nonce is! String ||
        nonce.length != 16 ||
        !_nonce.hasMatch(nonce) ||
        ciphertext is! String ||
        ciphertext.length < 24 ||
        ciphertext.length > 1024 ||
        ciphertext.length % 4 != 0 ||
        !_ciphertext.hasMatch(ciphertext)) {
      throw const FormatException('Invalid sealed diary policy.');
    }
    return Map<String, Object?>.unmodifiable(Map<String, Object?>.from(value));
  }
}
