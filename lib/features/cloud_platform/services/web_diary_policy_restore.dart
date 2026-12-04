part of 'web_diary_sync.dart';

/// A read-only preview. Applying it needs the same consent, remote revision,
/// local value and owner visit that were reviewed.
final class WebDiaryDayPolicyReview {
  const WebDiaryDayPolicyReview._(this.policy, this.apply);

  final DiaryDayPolicy policy;
  final Future<bool> Function() apply;
}

extension WebDiaryPolicyRestore on WebDiarySync {
  Future<WebDiaryDayPolicyReview?> reviewDayPolicy({
    required tz.Location Function(String) locationForId,
  }) async {
    final crypto = kIsWeb && WebDiaryConfiguration.enabled
        ? webDiaryCrypto()
        : null;
    bool current() =>
        pageIsCurrent() &&
        database.localOwnerId == ownerId &&
        signedWebDiaryOwner(client.auth.currentSession) == ownerId;
    if (crypto == null || !crypto.isSupported || !current()) {
      throw StateError('web_diary_day_policy_unavailable');
    }

    final preferences = PreferencesRepository(database);
    final expected = await preferences.get(diaryDayPolicyPreferenceKey);
    if (!current()) throw StateError('web_diary_day_policy_visit_changed');

    final backup = supabaseDiaryDayPolicyBackupClient(
      client: client,
      ownerId: ownerId,
      isCurrent: current,
      keys: CloudAccountKeyRepository(
        client: client,
        secureStore: const _UncachedWebDiarySecretStore(),
      ),
      crypto: crypto,
      locationForId: locationForId,
    );
    final preview = await backup.restore();
    final policy = preview.policy;
    if (policy == null) return null;
    if (!current()) throw StateError('web_diary_day_policy_visit_changed');

    return WebDiaryDayPolicyReview._(policy, () async {
      if (!current()) return false;
      final renewed = await backup.readState();
      if (!current() ||
          !renewed.granted ||
          !renewed.hasSavedPolicy ||
          renewed.consentEpoch != preview.state.consentEpoch ||
          renewed.consentRevision != preview.state.consentRevision ||
          renewed.recordRevision != preview.state.recordRevision) {
        return false;
      }
      return preferences.mutateIfUnchanged(
        expected: {diaryDayPolicyPreferenceKey: expected},
        set: {diaryDayPolicyPreferenceKey: policy.encode()},
        isCurrent: current,
      );
    });
  }
}
