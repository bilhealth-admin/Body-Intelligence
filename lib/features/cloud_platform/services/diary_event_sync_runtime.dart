import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/database/app_database.dart';
import '../../community/services/community_owner_operation.dart';
import 'aes_gcm_cloud_payload_cipher.dart';
import 'cloud_sync_consent_repository.dart';
import 'diary_event_capture.dart';
import 'diary_event_sync_codec.dart';
import 'diary_event_sync_engine.dart';
import 'diary_event_sync_journal.dart';
import 'diary_event_sync_ports.dart';
import 'diary_event_sync_remote.dart';
import 'diary_exercise_history_inbox.dart';
import 'diary_water_evidence_inbox.dart';
import 'local_data_account_boundary.dart';

export 'diary_event_sync_ports.dart'
    show DiaryEventSyncRuntime, DiaryEventSyncStatus;

String? authenticatedDiaryEventOwner(Session? session) =>
    session == null || session.isExpired || session.user.isAnonymous
    ? null
    : session.user.id;

final class SupabaseDiaryEventSyncRuntime implements DiaryEventSyncRuntime {
  SupabaseDiaryEventSyncRuntime({
    required this._client,
    required AppDatabase database,
    required this.ownerId,
    required this._crypto,
    required this._resolveDeviceId,
    required this._ownerIsCurrent,
  }) : _database = database,
       _boundary = LocalDataAccountBoundary(database),
       _capture = DiaryEventCapture(database);

  final SupabaseClient _client;
  final AppDatabase _database;
  final LocalDataAccountBoundary _boundary;
  final DiaryEventCapture _capture;
  final SystemAesGcmPrimitive _crypto;
  final Future<String> Function() _resolveDeviceId;
  final bool Function() _ownerIsCurrent;
  final String ownerId;
  final _operations = <DiaryEventSyncScope, Future<void>>{};
  final _revokeVersions = <DiaryEventSyncScope, int>{};
  DateTime? _recheckCapabilityAfter;

  bool get _current =>
      _ownerIsCurrent() &&
      _database.localOwnerId == ownerId &&
      authenticatedDiaryEventOwner(_client.auth.currentSession) == ownerId;

  @override
  Future<DiaryEventSyncStatus?> readStatus(DiaryEventSyncScope scope) =>
      _serialize(scope, () async {
        if (!_current || !_crypto.isSupported || !_canCheckServer) return null;
        return _owned(scope, (remote, journal) async {
          final consent = await _readOptions(remote);
          if (consent == null) return null;
          await journal.observeConsent(consent);
          return _status(scope, consent);
        });
      });

  @override
  Future<DiaryEventSyncStatus> setConsent(
    DiaryEventSyncScope scope, {
    required bool granted,
    required int expectedRevision,
  }) {
    if (!granted) {
      // Stop the next exchange of a running sync as soon as the user
      // withdraws consent, then serialize the hosted CAS and local retirement.
      _revokeVersions[scope] = (_revokeVersions[scope] ?? 0) + 1;
    }
    return _serialize(
      scope,
      () => _owned(scope, (remote, journal) async {
        if (granted && !_crypto.isSupported) {
          throw StateError('Diary event encryption unavailable');
        }
        if (granted && !await _mayGrant(scope)) {
          throw StateError('Progress backup required for water evidence');
        }
        final consent = await remote.setConsent(
          granted: granted,
          currentRevision: expectedRevision,
        );
        await journal.observeConsent(consent);
        return _status(scope, consent);
      }),
    );
  }

  @override
  Future<DiaryEventSyncResult?> syncScope(DiaryEventSyncScope scope) {
    final version = _revokeVersions[scope] ?? 0;
    return _serialize(scope, () async {
      if (!_current || !_crypto.isSupported || !_canCheckServer) return null;
      bool permitted() => (_revokeVersions[scope] ?? 0) == version;
      if (!permitted()) return null;
      return _owned(scope, (remote, journal) async {
        final consent = await _readOptions(remote);
        if (consent == null) return null;
        if (consent.epoch == null) {
          await journal.observeConsent(consent);
          return (
            consented: false,
            caughtUp: true,
            pages: 0,
            uploaded: 0,
            downloaded: 0,
          );
        }

        final deviceId = await _resolveDeviceId();
        final ApplyDiaryEvent apply = switch (scope) {
          DiaryEventSyncScope.waterEvidence => DiaryWaterEvidenceInbox(
            _database,
          ).applyInCurrentTransaction,
          DiaryEventSyncScope.exerciseHistory => DiaryExerciseHistoryInbox(
            _database,
          ).applyInCurrentTransaction,
        };
        var remainingDeferred = false;
        var retriedDeferred = false;
        return DiaryEventSyncEngine(
          remote: remote,
          journal: journal,
          deviceId: deviceId,
          apply: apply,
          prepareAfterPull: (codec) async {
            if (!retriedDeferred) {
              retriedDeferred = true;
              remainingDeferred = await _retryDeferred(journal, codec, apply);
            }
            final remainingCapture = await _promoteCaptured(journal, codec);
            return !remainingCapture &&
                !remainingDeferred &&
                !await journal.hasUnresolvedReview(codec);
          },
        ).run(observedConsent: consent);
      }, permitted: permitted);
    });
  }

  Future<T> _serialize<T>(
    DiaryEventSyncScope scope,
    Future<T> Function() action,
  ) {
    final result = (_operations[scope] ?? Future<void>.value()).then(
      (_) => action(),
    );
    final settled = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _operations[scope] = settled;
    unawaited(
      settled.then((_) {
        if (identical(_operations[scope], settled)) _operations.remove(scope);
      }),
    );
    return result;
  }

  Future<T> _owned<T>(
    DiaryEventSyncScope scope,
    Future<T> Function(
      DiaryEventSyncRemote remote,
      DiaryEventSyncJournal journal,
    )
    action, {
    bool Function()? permitted,
  }) => CommunityOwnerOperation.run(
    client: _client,
    ownerId: ownerId,
    readOwner: () => authenticatedDiaryEventOwner(_client.auth.currentSession),
    isCurrentOwner: () => _current && (permitted?.call() ?? true),
    action: (operation) async {
      if (await _boundary.readBoundOwnerId() != ownerId) {
        throw const CommunityOwnerOperationCancelled();
      }
      operation.check();
      return action(
        DiaryEventSyncRemote(
          client: _client,
          ownerId: ownerId,
          scope: scope,
          isCurrent: () => operation.isCurrent,
          primitive: _crypto,
        ),
        DiaryEventSyncJournal(
          database: _database,
          ownerId: ownerId,
          scope: scope,
          isCurrent: () => operation.isCurrent,
        ),
      );
    },
  );

  bool get _canCheckServer =>
      !(_recheckCapabilityAfter?.isAfter(DateTime.now()) ?? false);

  Future<DiaryEventConsent?> _readOptions(DiaryEventSyncRemote remote) async {
    try {
      return await remote.readConsent();
    } on PostgrestException catch (error) {
      // Ordinary versions can still connect to a backend that has not
      // installed this optional protocol. Other errors remain real failures.
      if (error.code != 'PGRST202' && error.code != '42883') rethrow;
      _recheckCapabilityAfter = DateTime.now().add(const Duration(minutes: 5));
      return null;
    }
  }

  Future<DiaryEventSyncStatus> _status(
    DiaryEventSyncScope scope,
    DiaryEventConsent consent,
  ) async => (
    revision: consent.revision,
    granted: consent.epoch != null,
    canGrant: consent.epoch != null || await _mayGrant(scope),
  );

  Future<bool> _mayGrant(DiaryEventSyncScope scope) async {
    if (scope == DiaryEventSyncScope.exerciseHistory) return true;
    final progress = await CloudSyncConsentRepository(client: _client).read();
    CommunityOwnerOperation.checkCurrent();
    return progress.ownerId == ownerId && progress.granted;
  }

  Future<bool> _retryDeferred(
    DiaryEventSyncJournal journal,
    DiaryEventSyncCodec codec,
    ApplyDiaryEvent apply,
  ) async {
    var remains = false;
    String? after;
    for (var page = 0; page < 4; page++) {
      final keys = await journal.deferredRecordKeys(codec, afterKey: after);
      for (final key in keys) {
        final outcome = await journal.retryDeferred(
          codec: codec,
          recordKey: key,
          apply: apply,
        );
        remains |= outcome == DiaryEventApplyOutcome.deferred;
      }
      if (keys.length < 50) return remains;
      after = keys.last;
    }
    return remains ||
        (await journal.deferredRecordKeys(
          codec,
          afterKey: after,
          limit: 1,
        )).isNotEmpty;
  }

  Future<bool> _promoteCaptured(
    DiaryEventSyncJournal journal,
    DiaryEventSyncCodec codec,
  ) async {
    String? after;
    var waiting = false;
    for (var page = 0; page < 4; page++) {
      final captured = await _capture.pending(
        ownerId: ownerId,
        scope: codec.scope,
        epoch: codec.epoch,
        afterEventUuid: after,
      );
      for (final intent in captured) {
        final head = await journal.lookup(codec, intent.eventUuid);
        if (head?.tombstone ?? false) {
          await _database.transaction(() async {
            CommunityOwnerOperation.checkCurrent();
            await _capture.consumeInCurrentTransaction(intent);
            CommunityOwnerOperation.checkCurrent();
          });
          continue;
        }
        if (await journal.lookupConflict(codec, intent.eventUuid) != null ||
            !await journal.mayImport(codec, intent.eventUuid)) {
          waiting = true;
          continue;
        }
        final revision = head?.revision ?? 0;
        final operation = intent.isDelete
            ? codec.delete(
                eventUuid: intent.eventUuid,
                operationId: intent.operationId,
                expectedRevision: revision,
              )
            : await codec.put(
                eventUuid: intent.eventUuid,
                operationId: intent.operationId,
                expectedRevision: revision,
                evidence: intent.evidence!,
                exerciseLine: intent.exerciseLine,
              );
        try {
          await journal.queue(
            codec: codec,
            eventUuid: intent.eventUuid,
            operation: operation,
            commitLocal: () async {
              if (!await _capture.consumeInCurrentTransaction(intent)) {
                throw const _SupersededDiaryEventCapture();
              }
            },
          );
        } on _SupersededDiaryEventCapture {
          waiting = true;
        }
      }
      if (captured.length < 50) return waiting;
      after = captured.last.eventUuid;
    }
    return true;
  }
}

final class _SupersededDiaryEventCapture implements Exception {
  const _SupersededDiaryEventCapture();
}
