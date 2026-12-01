import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/preferences_repository.dart';
import 'aes_gcm_cloud_payload_cipher.dart';
import 'cloud_account_key_repository.dart';
import 'cloud_restore_consent_repository.dart';
import 'cloud_restore_v2_engine.dart';
import 'cloud_runtime_access_gate.dart';
import 'local_data_account_boundary.dart';
import 'supabase_cloud_restore_v2_transport.dart';
import 'web_diary_configuration.dart';
import 'web_diary_crypto.dart';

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

  Future<CloudRestoreV2Report> run() =>
      _inFlight ??= _run().whenComplete(() => _inFlight = null);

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
      if (signedWebDiaryOwner(event.session) != ownerId) changed = true;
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
          final deviceId = await PreferencesRepository(database).update(
            'cloud.web.diary.device_id.v1',
            (stored) => stored != null && Uuid.isValidUUID(fromString: stored)
                ? stored
                : const Uuid().v4(),
            isCurrent: permitted,
          );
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
