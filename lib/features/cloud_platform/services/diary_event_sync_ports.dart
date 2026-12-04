import 'diary_event_sync_codec.dart';

typedef DiaryEventConsent = ({int revision, String? epoch});
typedef DiaryEventPage = ({
  List<Map<String, Object?>> receipts,
  List<Map<String, Object?>> records,
  int nextCursor,
  bool hasMore,
});

typedef DiaryEventSyncResult = ({
  bool consented,
  bool caughtUp,
  int pages,
  int uploaded,
  int downloaded,
});

/// Scoped transport used by the diary journal and offline sync engine.
abstract interface class DiaryEventSyncTransport {
  String get ownerId;
  DiaryEventSyncScope get scope;

  Future<DiaryEventConsent> readConsent();

  Future<DiaryEventConsent> setConsent({
    required bool granted,
    required int currentRevision,
  });

  Future<DiaryEventSyncCodec> resolveCodec(String epoch);

  Future<DiaryEventPage> exchange({
    required String epoch,
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> sealedOperations,
    int limit = 50,
  });
}

typedef DiaryEventSyncStatus = ({bool granted, int revision, bool canGrant});

abstract interface class DiaryEventSyncRuntime {
  Future<DiaryEventSyncStatus?> readStatus(DiaryEventSyncScope scope);

  Future<DiaryEventSyncStatus> setConsent(
    DiaryEventSyncScope scope, {
    required bool granted,
    required int expectedRevision,
  });

  Future<DiaryEventSyncResult?> syncScope(DiaryEventSyncScope scope);
}
