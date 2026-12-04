import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/diary_day_sync_intents.dart';
import '../../../data/database/printed_label_clear_intents.dart';
import '../../../data/repositories/diary_meal_slots_repository.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../daily_log/domain/diary_meal_slot.dart';
import 'cloud_closed_diary_day.dart';
import 'cloud_custom_diary_slots_transport.dart';
import 'cloud_custom_meal_slot_layout.dart';
import 'cloud_nutrition_snapshot_codec.dart';
import 'cloud_platform_ports.dart';
import 'cloud_restore_v2_journal.dart';
import 'cloud_restore_v2_transport.dart';

part 'cloud_restore_v2_apply.dart';
part 'cloud_restore_v2_closed_day_review.dart';
part 'cloud_restore_v2_closed_day_sidecars.dart';
part 'cloud_restore_v2_custom_diary.dart';
part 'cloud_restore_v2_custom_diary_review.dart';
part 'cloud_restore_v2_printed_label_review.dart';
part 'cloud_restore_v2_printed_label_sidecars.dart';

const _printedLabelEnvelopeKey = 'printed_label_attachment';

final class CloudRestoreV2Report {
  static const closedDayServerUnsupported = 'closed_day_server_unsupported';

  const CloudRestoreV2Report({
    this.pushed = 0,
    this.pulled = 0,
    this.applied = 0,
    this.pending = 0,
    this.conflicts = 0,
    this.reason,
    this.scopes = const {},
    this.completedAt,
  });
  final int pushed, pulled, applied, pending, conflicts;

  /// Stable diagnostic code only. Never include payloads, keys or health data.
  final String? reason;
  final Set<String> scopes;
  final DateTime? completedAt;
  bool get completed => reason == null && pending == 0 && conflicts == 0;
}

/// One bounded synchronization pass. The server owns revision ordering; a
/// conflict is durable and requires an explicit choice, never a device clock.
final class CloudRestoreV2Engine {
  CloudRestoreV2Engine({
    required this.database,
    required this.ownerId,
    required this.deviceId,
    required this.keyId,
    required this.cipher,
    required this.transport,
    required this.ownerIsCurrent,
    Uint8List? nutritionSidecarKey,
    this.pageSize = 100,
    this.maximumPages = 20,
    this.allowedScopes = const {'nutrition', 'goals'},
  }) : _nutritionSidecarKey = nutritionSidecarKey == null
           ? null
           : Uint8List.fromList(nutritionSidecarKey),
       journal = CloudRestoreV2Journal(database, ownerId),
       codec = CloudNutritionSnapshotCodec(
         database,
         ownerId: ownerId,
         ownerIsCurrent: ownerIsCurrent,
       );

  final AppDatabase database;
  final String ownerId, deviceId, keyId;
  final CloudPayloadCipher cipher;
  final CloudRestoreV2Transport transport;

  /// Captures the session/consent epoch, not merely the current owner's ID.
  final bool Function() ownerIsCurrent;
  final int pageSize, maximumPages;
  final Set<String> allowedScopes;
  final CloudRestoreV2Journal journal;
  final CloudNutritionSnapshotCodec codec;
  final Uint8List? _nutritionSidecarKey;
  bool _running = false;

  void _guard() {
    if (!ownerIsCurrent()) throw const _RestoreFailure('context_changed');
  }

  Future<void> _authorized(String scope) async {
    _guard();
    if (!allowedScopes.contains(scope)) {
      throw const _RestoreFailure('consent_missing');
    }
    final consent = await transport.consent();
    _guard();
    final receipt = consent[scope];
    if (receipt is! Map ||
        receipt['granted'] != true ||
        receipt['policy_version'] != '1') {
      throw const _RestoreFailure('consent_missing');
    }
  }

  Future<CloudRestoreV2Report> run(Set<String> requestedScopes) =>
      _RestoreDatabaseQueue.run(database, () => _run(requestedScopes));

  Future<CloudRestoreV2Report> _run(Set<String> requestedScopes) async {
    if (_running) return const CloudRestoreV2Report(reason: 'already_running');
    if (requestedScopes.isEmpty) return const CloudRestoreV2Report();
    _running = true;
    var pushed = 0, pulled = 0, applied = 0;
    String? reason;
    try {
      _guard();
      if (!cipher.isAvailable) throw const _RestoreFailure('key_unavailable');
      final capabilities = await transport.capabilities();
      _guard();
      final supported = capabilities['scopes'];
      if (capabilities['protocol_version'] != 2 ||
          supported is! List ||
          !requestedScopes.every(supported.contains)) {
        throw const _RestoreFailure('server_unsupported');
      }
      await journal.initialize();
      for (final scope in requestedScopes) {
        if (scope != 'nutrition' && scope != 'goals') {
          throw const _RestoreFailure('scope_unsupported');
        }
        await _authorized(scope);
        for (var page = 0; page < maximumPages; page++) {
          final localOnlyMeals = await _stage(scope);
          _guard();
          final rows = await journal.entries(scope);
          final outgoing = rows
              .where(
                (r) =>
                    r.pending != null &&
                    r.conflict == null &&
                    _isSharedJournalRow(r, localOnlyMeals),
              )
              .take(100)
              .toList();
          final cursor = await journal.cursor(scope);
          await _authorized(scope);
          final response = await transport.exchange(
            deviceId: deviceId,
            scope: scope,
            cursor: cursor,
            operations: outgoing.map((r) => r.pending!).toList(),
            limit: pageSize,
          );
          _guard();
          if (response['protocol_version'] != 2 ||
              response['scope'] != scope ||
              response['cursor'] is! int ||
              (response['cursor']! as int) < cursor ||
              response['has_more'] is! bool ||
              response['receipts'] is! List ||
              response['records'] is! List) {
            throw const _RestoreFailure('invalid_server_response');
          }
          // A revoked consent between download and application cannot silently
          // install data. Local revocation also invalidates the lease instantly.
          await _authorized(scope);
          final counts = await database.transaction(() async {
            _guard();
            var accepted = 0, installed = 0;
            final awaiting = {
              for (final row in outgoing) row.pending!['operation_id']: row.key,
            };
            for (final raw in response['receipts']! as List) {
              final receipt = Map<String, Object?>.from(raw as Map);
              final receiptOperation = receipt['operation_id'];
              final key = awaiting.remove(receiptOperation);
              if (key == null) {
                throw const _RestoreFailure('invalid_receipt');
              }
              final row = await journal.entry(key);
              if (row == null ||
                  row.pending?['operation_id'] != receiptOperation) {
                throw const _RestoreFailure('invalid_receipt');
              }
              if (receipt['outcome'] == 'accepted') {
                final revision = receipt['server_revision'];
                if (revision is! int || revision <= row.revision) {
                  throw const _RestoreFailure('invalid_receipt_revision');
                }
                row.revision = revision;
                final acknowledged = CloudNutritionSnapshot.fromJson(
                  row.pendingSnapshot!,
                );
                row.baseline = snapshotFingerprint(acknowledged);
                row.printedLabelBaseline = _pendingPrintedLabel(
                  row,
                  acknowledged,
                )?.fingerprint;
                row.clearPending();
                accepted++;
              } else if (receipt['outcome'] == 'conflict') {
                final current = receipt['current_record'];
                if (current is! Map) {
                  throw const _RestoreFailure('missing_conflict');
                }
                final record = Map<String, Object?>.from(current);
                final snapshot = await _decodeRecord(record, scope);
                if (snapshot.snapshot.key != key) {
                  throw const _RestoreFailure('invalid_conflict_identity');
                }
                row.conflict = record;
              } else {
                throw const _RestoreFailure('unknown_receipt');
              }
              await journal.save(row);
            }
            if (awaiting.isNotEmpty) {
              throw const _RestoreFailure('missing_receipt');
            }
            for (final raw in response['records']! as List) {
              if (await _installRecord(
                Map<String, Object?>.from(raw as Map),
                scope,
              )) {
                installed++;
              }
            }
            _guard();
            await journal.advance(scope, response['cursor']! as int);
            return (accepted, installed);
          });
          pushed += counts.$1;
          applied += counts.$2;
          pulled += (response['records']! as List).length;
          final remaining = await journal.entries(scope);
          final hasQueued = remaining.any(
            (r) =>
                r.pending != null &&
                r.conflict == null &&
                _isSharedJournalRow(r, localOnlyMeals),
          );
          if (response['has_more'] == false && !hasQueued) break;
          if (page == maximumPages - 1) reason = 'page_limit';
        }
        // A local write can finish while the last network request is pending.
        // Capture it durably; completion must not describe that write as synced.
        final localOnlyMeals = await _stage(scope);
        if (scope == 'nutrition' && reason == null) {
          final base = await journal.entries(scope);
          if (base.every(
            (row) =>
                !_isSharedJournalRow(row, localOnlyMeals) ||
                (row.pending == null && row.conflict == null),
          )) {
            final sidecars = await _syncNutritionSidecars();
            pushed += sidecars.pushed;
            pulled += sidecars.pulled;
            applied += sidecars.applied;
            reason = sidecars.reason;
          }
          final custom = await _syncCustomDiary();
          pushed += custom.pushed;
          pulled += custom.pulled;
          applied += custom.applied;
          if (reason == CloudRestoreV2Report.closedDayServerUnsupported) {
            reason = custom.reason ?? reason;
          } else {
            reason ??= custom.reason;
          }
        }
      }
    } on CloudCustomDiaryKeyMismatch {
      reason = 'custom_diary_key_version_mismatch';
    } on _RestoreFailure catch (error) {
      reason = error.code;
    } on FormatException {
      reason = 'payload_invalid_or_key_missing';
    } on Object {
      reason = 'transport_or_storage_unavailable';
    } finally {
      _running = false;
    }
    var pending = 0, conflicts = 0, pendingClosedDays = 0;
    try {
      for (final scope in requestedScopes) {
        final localOnlyMeals = scope == 'nutrition'
            ? await codec.localOnlyMealUuids()
            : const <String>{};
        for (final row in await journal.entries(scope)) {
          if (!_isSharedJournalRow(row, localOnlyMeals)) continue;
          if (row.pending != null) pending++;
          if (row.conflict != null) conflicts++;
        }
      }
      if (requestedScopes.contains('nutrition') &&
          _nutritionSidecarKey != null) {
        for (final scope in [
          _printedLabelSidecarScope,
          _closedDaySidecarScope,
          if (transport is CloudCustomDiarySlotsTransport) _customDiaryScope,
        ]) {
          for (final row in await journal.entries(scope)) {
            if (row.pending != null ||
                (scope == _customDiaryScope && row.recovery != null)) {
              pending++;
              if (scope == _closedDaySidecarScope) pendingClosedDays++;
            }
            if (row.conflict != null) conflicts++;
          }
        }
      }
    } on Object {
      if (reason == null ||
          reason == CloudRestoreV2Report.closedDayServerUnsupported) {
        reason = 'journal_unavailable';
      }
    }
    if (reason == CloudRestoreV2Report.closedDayServerUnsupported &&
        pending > pendingClosedDays) {
      reason = 'pending_local_changes';
    }
    return CloudRestoreV2Report(
      pushed: pushed,
      pulled: pulled,
      applied: applied,
      pending: pending,
      conflicts: conflicts,
      reason: reason,
      scopes: requestedScopes,
      completedAt: reason == null && pending == 0 && conflicts == 0
          ? DateTime.now().toUtc()
          : null,
    );
  }

  static bool _isSharedJournalRow(
    RestoreJournalEntry row,
    Set<String> localOnlyMeals,
  ) {
    if (row.type != 'meal') return true;
    if (localOnlyMeals.contains(row.id)) return false;
    final data = row.pendingSnapshot?['data'];
    final meal = data is Map ? data['meal'] : null;
    final type = meal is Map ? meal['type'] : null;
    return type is! String || !isCustomDiaryMealSlotId(type);
  }

  Future<Set<String>> _stage(String scope) async {
    _guard();
    final captured = await codec.capture(scopes: {scope});
    final hasPrintedLabels =
        scope == 'nutrition' && await codec.hasLocalPrintedLabels();
    final heldLabels = hasPrintedLabels
        ? await _heldPrintedLabelSidecars()
        : const <String>{};
    final snapshots = {for (final value in captured) value.key: value};
    final stored = await journal.entries(scope);
    final localOnlyMeals = scope == 'nutrition'
        ? await codec.localOnlyMealUuids()
        : const <String>{};
    for (final row in stored) {
      // Physical deletion of a recipe or resetting all goal overrides still
      // needs a tombstone. Only identities previously seen locally qualify.
      if (!snapshots.containsKey(row.key) &&
          row.baseline != null &&
          _isSharedJournalRow(row, localOnlyMeals)) {
        snapshots[row.key] = row.type == 'goals'
            ? codec.emptyGoalsSnapshot()
            : CloudNutritionSnapshot(
                scope: row.scope,
                type: row.type,
                id: row.id,
                deleted: true,
                data: {
                  'schema': CloudNutritionSnapshotCodec.schema,
                  'ownerId': ownerId,
                },
              );
      }
    }
    for (final snapshot in snapshots.values) {
      _guard();
      final row =
          await journal.entry(snapshot.key) ??
          RestoreJournalEntry(
            scope: snapshot.scope,
            type: snapshot.type,
            id: snapshot.id,
          );
      if (row.pending != null || row.conflict != null) {
        continue;
      }
      final capturedLabels = hasPrintedLabels
          ? await codec.capturePrintedLabels(snapshot)
          : null;
      final labels = _holdReviewedPrintedLabels(
        snapshot,
        capturedLabels,
        heldLabels,
      );
      _guard();
      if (row.baseline == snapshotFingerprint(snapshot) &&
          (labels == null || row.printedLabelBaseline == labels.fingerprint)) {
        continue;
      }
      final operationId = const Uuid().v4();
      final encrypted = await cipher.encrypt({
        'owner_id': ownerId,
        'scope': scope,
        'record_type': snapshot.type,
        'record_id': snapshot.id,
        'deleted': snapshot.deleted,
        'payload_version': 2,
        'key_id': keyId,
        'snapshot': snapshot.toJson(),
        if (labels != null) _printedLabelEnvelopeKey: labels.toJson(),
      });
      _guard();
      // Ciphertext is frozen with the operation ID. A retry never changes its
      // nonce or request fingerprint, including after process termination.
      row.pending = {
        'operation_id': operationId,
        'record_type': snapshot.type,
        'record_id': snapshot.id,
        'expected_revision': row.revision,
        'mutation': snapshot.deleted ? 'delete' : 'upsert',
        'payload_version': 2,
        'payload': {...encrypted, 'key_id': keyId},
      };
      row.pendingSnapshot = snapshot.toJson();
      row.pendingPrintedLabel = labels?.toJson();
      await journal.save(row);
    }
    return localOnlyMeals;
  }

  CloudPrintedLabelAttachment? _pendingPrintedLabel(
    RestoreJournalEntry row,
    CloudNutritionSnapshot pending,
  ) => CloudPrintedLabelAttachment.decode(
    row.pendingPrintedLabel,
    snapshot: pending,
    ownerId: ownerId,
  );
}

String snapshotFingerprint(CloudNutritionSnapshot value) {
  final identity = value.deleted
      ? {
          'scope': value.scope,
          'type': value.type,
          'id': value.id,
          'deleted': true,
          // Legacy tombstones keep their stable identity-only fingerprint.
          // A typed Vision tombstone also carries a changing day instruction.
          if (value.type == 'meal' &&
              value.data['visionDayLifecycle'] is Map) ...{
            'visionDayLifecycle': value.data['visionDayLifecycle'],
            'dayKey': value.data['meal'] is Map
                ? (value.data['meal']! as Map)['dayKey']
                : null,
          },
        }
      : value.toJson();
  return sha256
      .convert(utf8.encode(jsonEncode(_canonical(identity))))
      .toString();
}

Object? _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: _canonical(value[key])};
  }
  if (value is List) return value.map(_canonical).toList();
  return value;
}

final class _RestoreFailure implements Exception {
  const _RestoreFailure(this.code);
  final String code;
}

/// Manual sync, automatic sync and a conflict editor can share one database.
/// Their journals must never race even when they created different engines.
final class _RestoreDatabaseQueue {
  static final _tails = Expando<Future<void>>();
  static Future<T> run<T>(AppDatabase database, Future<T> Function() action) {
    final previous = _tails[database] ?? Future<void>.value();
    final result = previous.then((_) => action());
    _tails[database] = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }
}
