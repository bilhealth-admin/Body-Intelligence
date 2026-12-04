import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../community/services/community_owner_operation.dart';
import 'aes_gcm_cloud_payload_cipher.dart';
import 'cloud_account_key_repository.dart';
import 'diary_day_policy_backup.dart';

/// Compose with the existing account key repository and the platform's AES
/// primitive. A browser may supply its transient key store and WebCrypto.
DiaryDayPolicyBackupClient supabaseDiaryDayPolicyBackupClient({
  required SupabaseClient client,
  required String ownerId,
  required bool Function() isCurrent,
  required CloudAccountKeyRepository keys,
  required SystemAesGcmPrimitive crypto,
  required tz.Location Function(String) locationForId,
}) {
  String? signedOwner() {
    final session = client.auth.currentSession;
    if (session == null || session.isExpired || session.user.isAnonymous) {
      return null;
    }
    return session.user.id;
  }

  Future<T> withOwner<T>(Future<T> Function() action) =>
      CommunityOwnerOperation.run<T>(
        client: client,
        ownerId: ownerId,
        readOwner: signedOwner,
        isCurrentOwner: isCurrent,
        action: (_) => action(),
      );

  return DiaryDayPolicyBackupClient(
    ownerId: ownerId,
    withOwner: withOwner,
    rpc: (name, params) async {
      CommunityOwnerOperation.checkCurrent();
      try {
        final value = await client
            .rpc<Object?>(name, params: params)
            .timeout(const Duration(seconds: 20));
        CommunityOwnerOperation.checkCurrent();
        return value;
      } on PostgrestException catch (error) {
        CommunityOwnerOperation.checkCurrent();
        if (error.code == '40001' ||
            (error.code == '42501' &&
                error.message == 'diary_policy_consent_required')) {
          throw const DiaryDayPolicyBackupConflict();
        }
        rethrow;
      }
    },
    resolveCipher: () async {
      CommunityOwnerOperation.checkCurrent();
      if (!crypto.isSupported) return null;
      final accountKey = await keys.resolveExisting(ownerId);
      if (accountKey == null) return null;
      try {
        CommunityOwnerOperation.checkCurrent();
        // Scope the existing owner key separately from legacy cloud envelopes.
        final scopedKey = Uint8List.fromList(
          Hmac(sha256, accountKey)
              .convert(utf8.encode('bil.diary-day-policy.backup.v1:$ownerId'))
              .bytes,
        );
        try {
          return AesGcmCloudPayloadCipher(scopedKey, primitive: crypto);
        } finally {
          scopedKey.fillRange(0, scopedKey.length, 0);
        }
      } finally {
        accountKey.fillRange(0, accountKey.length, 0);
      }
    },
    locationForId: locationForId,
  );
}
