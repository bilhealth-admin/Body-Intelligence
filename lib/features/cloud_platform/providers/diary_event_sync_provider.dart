import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/environment/app_environment.dart';
import '../../../data/database/database_provider.dart';
import '../../community/services/community_owner_operation.dart';
import '../services/aes_gcm_cloud_payload_cipher.dart';
import '../services/cloud_device_identity_repository.dart';
import '../services/diary_event_capture.dart';
import '../services/diary_event_sync_runtime.dart';

final diaryEventSyncRuntimeProvider = Provider<DiaryEventSyncRuntime?>((ref) {
  const crypto = MethodChannelSystemAesGcmPrimitive();
  if (!AppEnvironment.supabaseRuntimeReady || !crypto.isSupported) return null;
  final database = ref.watch(databaseProvider);
  final client = Supabase.instance.client;

  String? visitOwner(Session? session) =>
      session == null || session.user.isAnonymous ? null : session.user.id;

  final owner = visitOwner(client.auth.currentSession);
  if (owner == null || database.localOwnerId != owner) return null;
  var retired = false;
  bool currentVisit() =>
      !retired && visitOwner(client.auth.currentSession) == owner;
  final unregister = DiaryEventCapture(database).registerVisit(currentVisit);

  void retire() {
    if (retired) return;
    retired = true;
    unregister();
  }

  final auth = client.auth.onAuthStateChange.listen(
    (event) {
      if (visitOwner(
            communityOwnerEventSession(event, client.auth.currentSession),
          ) !=
          owner) {
        retire();
      }
    },
    onError: (Object _) {
      // A transient stream failure closes the fence before a new visit attaches.
      retire();
      scheduleMicrotask(() {
        if (ref.mounted) ref.invalidateSelf();
      });
    },
  );
  ref.onDispose(() {
    retire();
    unawaited(auth.cancel());
  });

  final device = CloudDeviceIdentityRepository();
  return SupabaseDiaryEventSyncRuntime(
    client: client,
    database: database,
    ownerId: owner,
    crypto: crypto,
    resolveDeviceId: () async => (await device.resolve(owner)).deviceId,
    ownerIsCurrent: currentVisit,
  );
});
