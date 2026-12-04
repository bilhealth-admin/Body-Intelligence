import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/preferences_repository.dart';
import '../../connected_health/providers/connected_health_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../domain/diary_day_policy.dart';
import '../domain/diary_sleep_wake_history.dart';
import 'diary_day_policy_configuration.dart';

export 'diary_day_policy_configuration.dart'
    show diaryDayPolicyPreferenceKey, diaryDayTimeZonesProvider;

// Key the stream by the repository so an owner switch presents a new loading
// state rather than a previous owner's cached preference.
final _storedDiaryDayPolicyProvider = StreamProvider.autoDispose
    .family<String?, PreferencesRepository>(
      (ref, repository) => repository.watch(diaryDayPolicyPreferenceKey),
    );

final class _LoadingDiaryTimeZones implements Exception {
  const _LoadingDiaryTimeZones();
}

final diaryDayWakeClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

final diaryDayPolicyProvider = Provider<AsyncValue<DiaryDayPolicy>>((ref) {
  final repository = ref.watch(preferencesRepositoryProvider);
  final stored = ref.watch(_storedDiaryDayPolicyProvider(repository));
  return stored.when(
    data: (value) {
      try {
        final policy = DiaryDayPolicy.decode(
          value,
          locationForId: (zoneId) => ref
              .watch(diaryDayTimeZonesProvider)
              .when(
                data: (database) => database.get(zoneId),
                loading: () => throw const _LoadingDiaryTimeZones(),
                error: (error, stack) =>
                    Error.throwWithStackTrace(error, stack),
              ),
        );
        if (!policy.followsRecordedWake) return AsyncData(policy);
        final snapshot = ref.watch(
          connectedHealthSnapshotForOwnerProvider(repository.localOwnerId),
        );
        return AsyncData(
          policy.withObservedWakeTimes(
            diaryRecordedWakeTimes(
              snapshot: snapshot,
              now: ref.watch(diaryDayWakeClockProvider)(),
            ),
          ),
        );
      } on _LoadingDiaryTimeZones {
        return const AsyncLoading();
      } on Object catch (error, stack) {
        return AsyncError(error, stack);
      }
    },
    loading: () => const AsyncLoading(),
    error: (error, stack) => AsyncError(error, stack),
  );
});

Future<DiaryDayPolicy> createCustomDiaryDayPolicy(
  WidgetRef ref, {
  required String zoneId,
  required int cutoffMinutes,
}) async {
  final timeZones = await ref.read(diaryDayTimeZonesProvider.future);
  return DiaryDayPolicy.custom(
    zoneId: zoneId,
    cutoffMinutes: cutoffMinutes,
    locationForId: timeZones.get,
  );
}

Future<void> saveDiaryDayPolicy(WidgetRef ref, DiaryDayPolicy policy) async {
  final repository = ref.read(preferencesRepositoryProvider);
  await repository.update(
    diaryDayPolicyPreferenceKey,
    (_) => policy.encode(),
    isCurrent: () =>
        ref.context.mounted &&
        identical(ref.read(preferencesRepositoryProvider), repository),
  );
}
