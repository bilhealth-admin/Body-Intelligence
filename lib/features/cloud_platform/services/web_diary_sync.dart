import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../community/services/community_owner_operation.dart';
import '../../daily_log/domain/diary_day_policy.dart';
import '../../daily_log/providers/diary_day_policy_configuration.dart'
    show diaryDayPolicyPreferenceKey;
import 'aes_gcm_cloud_payload_cipher.dart';
import 'cloud_account_key_repository.dart';
import 'cloud_restore_consent_repository.dart';
import 'cloud_restore_v2_engine.dart';
import 'cloud_runtime_access_gate.dart';
import 'diary_event_sync_codec.dart';
import 'diary_event_sync_runtime.dart';
import 'local_data_account_boundary.dart';
import 'supabase_cloud_restore_v2_transport.dart';
import 'supabase_diary_day_policy_backup.dart';
import 'web_diary_configuration.dart';
import 'web_diary_crypto.dart';
import 'web_diary_hydration_restore.dart';

part 'web_diary_policy_restore.dart';

typedef WebDiaryActivitySyncReport = ({
  bool waterReady,
  bool exerciseReady,
  bool partial,
  bool attempted,
});

/// Transient key material and the consented nutrition scope use the existing
/// V2 mobile wire protocol. Browser code cannot fall back to the native ledger.
final class WebDiarySync {
  WebDiarySync({
    required this.client,
    required this.database,
    required this.ownerId,
    required this.pageIsCurrent,
  });

  final SupabaseClient client;
  final AppDatabase database;
  final String ownerId;
  final bool Function() pageIsCurrent;
  Future<CloudRestoreV2Report>? _inFlight;
  Future<WebDiaryActivitySyncReport>? _activityInFlight;

  Future<CloudRestoreV2Report> run() =>
      _inFlight ??= _run().whenComplete(() => _inFlight = null);

  Future<WebDiaryActivitySyncReport> runActivity() => _activityInFlight ??=
      _runActivity().whenComplete(() => _activityInFlight = null);

  Future<WebDiaryActivitySyncReport> _runActivity() async {
    const none = (
      waterReady: false,
      exerciseReady: false,
      partial: false,
      attempted: false,
    );
    if (!kIsWeb || !WebDiaryConfiguration.enabled) return none;
    final crypto = webDiaryCrypto();
    if (crypto == null || !crypto.isSupported) return none;

    var changed = false;
    bool current() =>
        !changed &&
        pageIsCurrent() &&
        database.localOwnerId == ownerId &&
        signedWebDiaryOwner(client.auth.currentSession) == ownerId;
    if (!current()) return none;
    final auth = client.auth.onAuthStateChange.listen((event) {
      final session = communityOwnerEventSession(
        event,
        client.auth.currentSession,
      );
      if (signedWebDiaryOwner(session) != ownerId) changed = true;
    }, onError: (Object _) => changed = true);
    final runtime = SupabaseDiaryEventSyncRuntime(
      client: client,
      database: database,
      ownerId: ownerId,
      crypto: crypto,
      resolveDeviceId: () => _deviceId(current),
      ownerIsCurrent: current,
    );
    var water = false, exercise = false, partial = false, attempted = false;
    try {
      const waterScope = DiaryEventSyncScope.waterEvidence;
      const exerciseScope = DiaryEventSyncScope.exerciseHistory;
      for (final scope in const [waterScope, exerciseScope]) {
        if (!current()) return none;
        try {
          final status = await runtime.readStatus(scope);
          if (status?.granted != true) continue;
          attempted = true;
          if (scope == waterScope) {
            final restored = await WebDiaryHydrationRestore(
              client: client,
              database: database,
              ownerId: ownerId,
              pageIsCurrent: current,
              primitive: crypto,
              resolveExistingKey: () => CloudAccountKeyRepository(
                client: client,
                secureStore: const _UncachedWebDiarySecretStore(),
              ).resolveExisting(ownerId),
              progressIsGranted: () async {
                final state = await runtime.readStatus(waterScope);
                return current() &&
                    state?.granted == true &&
                    state?.revision == status?.revision;
              },
            ).run();
            if (!current()) return none;
            if (!restored.complete) {
              partial = true;
              continue;
            }
          }
          final result = await runtime.syncScope(scope);
          if (!current()) return none;
          final ready = result != null && result.consented && result.caughtUp;
          partial |= !ready;
          if (scope == waterScope) {
            water = ready;
          } else {
            exercise = ready;
          }
        } on Object {
          if (!current()) return none;
          attempted = true;
          partial = true;
        }
      }
      return (
        waterReady: water,
        exerciseReady: exercise,
        partial: partial,
        attempted: attempted,
      );
    } finally {
      await auth.cancel();
    }
  }

  Future<String> _deviceId(bool Function() isCurrent) =>
      PreferencesRepository(database).update(
        'cloud.web.diary.device_id.v1',
        (stored) => stored != null && Uuid.isValidUUID(fromString: stored)
            ? stored
            : const Uuid().v4(),
        isCurrent: isCurrent,
      );

  Future<CloudRestoreV2Report> _run() async {
    if (!kIsWeb || !WebDiaryConfiguration.enabled) {
      return const CloudRestoreV2Report(reason: 'web_diary_disabled');
    }
    final crypto = webDiaryCrypto();
    if (crypto == null || !crypto.isSupported) {
      return const CloudRestoreV2Report(
        reason: 'browser_cryptography_unavailable',
      );
    }
    var changed = false;
    bool current() =>
        !changed &&
        pageIsCurrent() &&
        database.localOwnerId == ownerId &&
        signedWebDiaryOwner(client.auth.currentSession) == ownerId;
    if (!current()) {
      return const CloudRestoreV2Report(reason: 'context_changed');
    }
    final auth = client.auth.onAuthStateChange.listen((event) {
      final session = communityOwnerEventSession(
        event,
        client.auth.currentSession,
      );
      if (signedWebDiaryOwner(session) != ownerId) changed = true;
    }, onError: (Object _) => changed = true);
    try {
      final access = await CloudRuntimeAccessGate(
        client: client,
        accountBoundary: LocalDataAccountBoundary(database),
      ).evaluate();
      if (!current() || access.ownerId != ownerId) {
        return const CloudRestoreV2Report(reason: 'context_changed');
      }
      if (!access.isReady) {
        return CloudRestoreV2Report(reason: access.disposition.name);
      }
      final consent = CloudRestoreConsentRepository(client: client);
      try {
        const nutrition = CloudRestoreScope.nutrition;
        final state = await consent.read();
        if (!current() ||
            state.ownerId != ownerId ||
            !state.allows(nutrition)) {
          return const CloudRestoreV2Report(
            reason: 'nutrition_consent_required',
          );
        }
        final lease = consent.captureLease(state);
        bool permitted() => current() && consent.isCurrent(lease, nutrition);
        if (!permitted()) {
          return const CloudRestoreV2Report(reason: 'context_changed');
        }

        final key = await CloudAccountKeyRepository(
          client: client,
          secureStore: const _UncachedWebDiarySecretStore(),
        ).resolveExisting(ownerId);
        if (key == null) {
          return const CloudRestoreV2Report(
            reason: 'mobile_backup_key_required',
          );
        }
        try {
          if (!permitted()) {
            return const CloudRestoreV2Report(reason: 'context_changed');
          }
          final deviceId = await _deviceId(permitted);
          if (!permitted()) {
            return const CloudRestoreV2Report(reason: 'context_changed');
          }
          final report = await CloudRestoreV2Engine(
            database: database,
            ownerId: ownerId,
            deviceId: deviceId,
            keyId: sha256.convert(key).toString(),
            allowedScopes: const {'nutrition'},
            cipher: AesGcmCloudPayloadCipher(key, primitive: crypto),
            nutritionSidecarKey: key,
            transport: SupabaseCloudRestoreV2Transport(
              client,
              ownerId: ownerId,
              isCurrent: permitted,
            ),
            ownerIsCurrent: permitted,
          ).run(const {'nutrition'});
          return permitted()
              ? report
              : const CloudRestoreV2Report(reason: 'context_changed');
        } finally {
          key.fillRange(0, key.length, 0);
        }
      } finally {
        consent.dispose();
      }
    } on Object {
      return const CloudRestoreV2Report(reason: 'web_diary_sync_unavailable');
    } finally {
      await auth.cancel();
    }
  }
}

String? signedWebDiaryOwner(Session? session) {
  if (session == null ||
      session.isExpired ||
      session.user.isAnonymous ||
      session.user.id.isEmpty) {
    return null;
  }
  return session.user.id;
}

/// Do not persist the account encryption key in browser storage.
final class _UncachedWebDiarySecretStore implements CloudSecretStore {
  const _UncachedWebDiarySecretStore();

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}
