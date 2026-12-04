import 'dart:typed_data';
import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../commerce/domain/commerce_entitlement.dart';
import '../../commerce/domain/subscription_state.dart';
import '../../commerce/repositories/server_entitlement_repository.dart';
import '../../community/services/community_owner_operation.dart';
import '../domain/cloud_sync_models.dart';
import 'aes_gcm_cloud_payload_cipher.dart';
import 'app_database_cloud_inbox_applier.dart';
import 'cloud_sync_consent_repository.dart';
import 'diary_event_sync_runtime.dart' show authenticatedDiaryEventOwner;
import 'local_data_account_boundary.dart';

final class WebDiaryHydrationRestoreReport {
  const WebDiaryHydrationRestoreReport({
    required this.reason,
    this.pulled = 0,
    this.applied = 0,
    this.conflicts = 0,
  });

  final String reason;
  final int pulled;
  final int applied;
  final int conflicts;

  bool get complete => reason == 'completed' && conflicts == 0;
}

/// Pulls legacy hydration parents into the verified owner's private database.
final class WebDiaryHydrationRestore {
  WebDiaryHydrationRestore({
    required this.client,
    required this.database,
    required this.ownerId,
    required this.pageIsCurrent,
    required this.primitive,
    required this.resolveExistingKey,
    required this.progressIsGranted,
    Future<SubscriptionState> Function()? readEntitlement,
  }) : _readEntitlement =
           readEntitlement ??
           const ServerEntitlementRepository().currentForExplicitStoreRecovery;

  static const _pageSize = 64;
  static const _maxSequence = 9007199254740991;
  static const _timeout = Duration(seconds: 15);
  static const _waterKind = 'hydration';
  static const _recordColumns =
      'owner_id,entity_kind,record_id,revision_device_id,'
      'revision_sequence,updated_at,deleted_at,schema_version,payload';
  static const _receiptPrefix = 'cloud.web.hydration.receipt.v1.';
  static const _readOnlyDevice = 'web-diary-hydration-read-only';
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static final _day = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
  static final _instant = RegExp(
    r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:'
    r'[0-5][0-9](?:\.[0-9]{1,6})?(?:Z|[+-][0-9]{2}:[0-9]{2})$',
  );
  static final _controls = RegExp(r'[\x00-\x1f\x7f]');

  final SupabaseClient client;
  final AppDatabase database;
  final String ownerId;
  final bool Function() pageIsCurrent;
  final SystemAesGcmPrimitive primitive;

  /// Returns fresh, caller-owned material for an already existing key.
  final Future<Uint8List?> Function() resolveExistingKey;

  /// The caller's explicit progress grant, refreshed at the page boundary.
  final Future<bool> Function() progressIsGranted;
  final Future<SubscriptionState> Function() _readEntitlement;
  Future<WebDiaryHydrationRestoreReport>? _inFlight;

  Future<WebDiaryHydrationRestoreReport> run() =>
      _inFlight ??= _run().whenComplete(() => _inFlight = null);

  Future<WebDiaryHydrationRestoreReport> _run() async {
    if (!primitive.isSupported) {
      return const WebDiaryHydrationRestoreReport(reason: 'crypto_unavailable');
    }
    var pulled = 0;
    var applied = 0;
    var conflicts = 0;
    WebDiaryHydrationRestoreReport finish(String reason) =>
        WebDiaryHydrationRestoreReport(
          reason: reason,
          pulled: pulled,
          applied: applied,
          conflicts: conflicts,
        );
    try {
      return await CommunityOwnerOperation.run(
        client: client,
        ownerId: ownerId,
        readOwner: () =>
            authenticatedDiaryEventOwner(client.auth.currentSession),
        isCurrentOwner: () =>
            pageIsCurrent() && database.localOwnerId == ownerId,
        action: (operation) async {
          final boundary = LocalDataAccountBoundary(database);
          if (await boundary.readBoundOwnerId() != ownerId) {
            return finish('context_changed');
          }
          operation.check();
          final grant = await _grant(operation);
          if (grant == null) return finish('progress_consent_required');
          final entitlement = await _readEntitlement().timeout(_timeout);
          operation.check();
          if (entitlement.authority != EntitlementAuthority.verifiedServer ||
              !entitlement.grants(CommerceEntitlement.cloudSync)) {
            return finish('entitlement_unverified');
          }

          // A fixed upper key bounds this pass. Every refresh rechecks keys
          // behind its previous cursor, including new rows and changed parents.
          if (await _grant(operation) != grant) {
            return finish('progress_consent_required');
          }
          final upper = await _upperBound(operation);
          if (upper == null) return finish('completed');
          final key = await resolveExistingKey().timeout(_timeout);
          if (key == null) return finish('mobile_backup_key_required');
          try {
            operation.check();
            final cipher = AesGcmCloudPayloadCipher(key, primitive: primitive);
            final inbox = AppDatabaseCloudInboxApplier(
              database: database,
              accountBoundary: boundary,
            );
            final preferences = PreferencesRepository(database);
            String? cursor;
            while (cursor != upper) {
              if (await _grant(operation) != grant) {
                return finish('progress_consent_required');
              }
              final rows = await _readPage(operation, cursor, upper);
              if (rows.isEmpty) break;
              final records = <CloudRecordEnvelope>[];
              for (final row in rows) {
                final record = await _decode(row, cipher);
                operation.check();
                if ((cursor != null &&
                        record.recordId.compareTo(cursor) <= 0) ||
                    record.recordId.compareTo(upper) > 0) {
                  throw const FormatException('Invalid hydration cursor.');
                }
                records.add(record);
                cursor = record.recordId;
              }
              if (await _grant(operation) != grant) {
                return finish('progress_consent_required');
              }
              final result = await _applyPage(
                operation,
                inbox,
                preferences,
                records,
              );
              pulled += records.length;
              applied += result.applied;
              conflicts += result.conflicts;
            }
            return finish('completed');
          } finally {
            key.fillRange(0, key.length, 0);
          }
        },
      );
    } on CommunityOwnerOperationCancelled {
      return finish('context_changed');
    } on FormatException {
      return finish('invalid_hydration_record');
    } on Object {
      return finish('hydration_restore_unavailable');
    }
  }

  Future<({int applied, int conflicts})> _applyPage(
    CommunityOwnerOperation operation,
    AppDatabaseCloudInboxApplier inbox,
    PreferencesRepository preferences,
    List<CloudRecordEnvelope> records,
  ) => database.transaction(() async {
    operation.check();
    var applied = 0;
    var conflicts = 0;
    for (final record in records) {
      final receiptKey = '$_receiptPrefix${record.recordId}';
      final priorReceipt = await preferences.get(receiptKey);
      final receipt = _HydrationReceipt.fromRecord(record);
      operation.check();
      if (priorReceipt != null &&
          _HydrationReceipt.decode(priorReceipt).compareTo(receipt) >= 0) {
        continue;
      }
      final existing = await (database.select(
        database.waterEntries,
      )..where((row) => row.uuid.equals(record.recordId))).getSingleOrNull();
      operation.check();
      if (existing != null &&
          _protectLocal(existing, record, hasReceipt: priorReceipt != null)) {
        conflicts++;
        continue;
      }
      final result = await inbox.apply(
        ownerId: ownerId,
        localDeviceId: _readOnlyDevice,
        records: [record],
      );
      operation.check();
      if (result.applied + result.acknowledged == 1) {
        await preferences.setManyInCurrentTransaction({
          receiptKey: receipt.encode(),
        });
        applied += result.applied;
      } else {
        conflicts++;
      }
      operation.check();
    }
    return (applied: applied, conflicts: conflicts);
  });

  Future<DateTime?> _grant(CommunityOwnerOperation operation) async {
    operation.check();
    if (!await progressIsGranted().timeout(_timeout)) {
      operation.check();
      return null;
    }
    operation.check();
    final consent = await CloudSyncConsentRepository(
      client: client,
    ).read().timeout(_timeout);
    operation.check();
    return consent.ownerId == ownerId && consent.granted
        ? consent.recordedAt
        : null;
  }

  Future<String?> _upperBound(CommunityOwnerOperation operation) async {
    final rows = await client
        .from('bil_cloud_records')
        .select('owner_id,entity_kind,record_id')
        .eq('owner_id', ownerId)
        .eq('entity_kind', _waterKind)
        .order('record_id', ascending: false)
        .limit(1)
        .timeout(_timeout);
    operation.check();
    if (rows.length > 1) {
      throw const FormatException('Invalid hydration cursor boundary.');
    }
    return rows.isEmpty ? null : _recordId(rows.single);
  }

  Future<PostgrestList> _readPage(
    CommunityOwnerOperation operation,
    String? after,
    String upper,
  ) async {
    var query = client
        .from('bil_cloud_records')
        .select(_recordColumns)
        .eq('owner_id', ownerId)
        .eq('entity_kind', _waterKind)
        .lte('record_id', upper);
    if (after != null) query = query.gt('record_id', after);
    final rows = await query
        .order('record_id', ascending: true)
        .limit(_pageSize)
        .timeout(_timeout);
    operation.check();
    if (rows.length > _pageSize) {
      throw const FormatException('Invalid hydration page length.');
    }
    return rows;
  }

  String _recordId(Map<String, Object?> row) {
    final id = row['record_id'];
    if (row['owner_id'] != ownerId ||
        row['entity_kind'] != _waterKind ||
        id is! String ||
        !_uuid.hasMatch(id)) {
      throw const FormatException(
        'Invalid hydration owner or record identity.',
      );
    }
    return id;
  }

  Future<CloudRecordEnvelope> _decode(
    Map<String, Object?> row,
    AesGcmCloudPayloadCipher cipher,
  ) async {
    final id = _recordId(row);
    final device = row['revision_device_id'];
    final sequence = row['revision_sequence'];
    final updated = _date(row['updated_at']);
    final deleted = row['deleted_at'] == null ? null : _date(row['deleted_at']);
    final encrypted = row['payload'];
    if (row.length != 9 ||
        !row.containsKey('deleted_at') ||
        device is! String ||
        device.trim() != device ||
        device.length < 3 ||
        device.length > 200 ||
        _controls.hasMatch(device) ||
        sequence is! int ||
        sequence < 0 ||
        sequence > _maxSequence ||
        row['schema_version'] != 1 ||
        (deleted != null && deleted.isAfter(updated)) ||
        encrypted is! Map<String, Object?> ||
        encrypted.length != 4 ||
        encrypted['ciphertext'] is! String ||
        (encrypted['ciphertext']! as String).length > 2048 ||
        encrypted['nonce'] is! String ||
        (encrypted['nonce']! as String).length != 16) {
      throw const FormatException('Invalid hydration envelope.');
    }
    final payload = await cipher.decrypt(encrypted);
    if (deleted != null) {
      if (payload.isNotEmpty) {
        throw const FormatException('Invalid hydration tombstone.');
      }
    } else {
      final day = payload['dayKey'];
      final amount = payload['amountMl'];
      _date(payload['occurredAt']);
      _date(payload['createdAt']);
      if (payload.length != 4 ||
          amount is! int ||
          amount < 1 ||
          amount > 5000 ||
          day is! String ||
          !_validDay(day)) {
        throw const FormatException('Invalid hydration payload.');
      }
    }
    return CloudRecordEnvelope(
      entityKind: CloudEntityKind.hydration,
      recordId: id,
      ownerId: ownerId,
      revision: CloudRevision(deviceId: device, sequence: sequence),
      updatedAt: updated,
      deletedAt: deleted,
      payload: payload,
    );
  }

  static bool _validDay(String value) {
    if (!_day.hasMatch(value)) return false;
    final parsed = DateTime.tryParse('${value}T00:00:00Z');
    return parsed != null && parsed.toIso8601String().startsWith('${value}T');
  }

  static DateTime _date(Object? value) {
    if (value is! String ||
        !_instant.hasMatch(value) ||
        !_validDay(value.substring(0, 10))) {
      throw const FormatException('Invalid hydration timestamp.');
    }
    return DateTime.parse(value).toUtc();
  }

  static int _storedSecond(DateTime instant) =>
      instant.millisecondsSinceEpoch ~/ 1000;

  static bool _protectLocal(
    WaterEntry local,
    CloudRecordEnvelope incoming, {
    required bool hasReceipt,
  }) {
    if (local.syncStatus != 'synced') return true;
    if (hasReceipt) return false;

    // A previous client may only have the local row's whole-second version.
    final localTime = _storedSecond(local.updatedAt);
    final remoteTime = _storedSecond(incoming.updatedAt);
    if (localTime != remoteTime) return localTime > remoteTime;
    if (local.revision != incoming.revision.sequence) {
      return local.revision > incoming.revision.sequence;
    }
    if (incoming.isTombstone) return local.deletedAt == null;
    return local.deletedAt != null ||
        local.dayKey != incoming.payload['dayKey'] ||
        local.amountMl != incoming.payload['amountMl'] ||
        _storedSecond(local.occurredAt) !=
            _storedSecond(_date(incoming.payload['occurredAt'])) ||
        _storedSecond(local.createdAt) !=
            _storedSecond(_date(incoming.payload['createdAt']));
  }
}

/// Exact local metadata also fences a deletion which preceded its parent.
final class _HydrationReceipt implements Comparable<_HydrationReceipt> {
  const _HydrationReceipt(this.instant, this.revision);

  factory _HydrationReceipt.fromRecord(CloudRecordEnvelope record) =>
      _HydrationReceipt(record.updatedAt, record.revision.sequence);

  factory _HydrationReceipt.decode(String value) {
    final parts = value.split('/');
    if (parts.length != 2) {
      throw const FormatException('Invalid water receipt.');
    }
    final revision = int.tryParse(parts[1]);
    if (revision == null || revision < 0) {
      throw const FormatException('Invalid water receipt revision.');
    }
    return _HydrationReceipt(
      WebDiaryHydrationRestore._date(parts[0]),
      revision,
    );
  }

  final DateTime instant;
  final int revision;

  String encode() => '${instant.toIso8601String()}/$revision';

  @override
  int compareTo(_HydrationReceipt other) {
    final timeOrder = instant.compareTo(other.instant);
    return timeOrder == 0 ? revision.compareTo(other.revision) : timeOrder;
  }
}
