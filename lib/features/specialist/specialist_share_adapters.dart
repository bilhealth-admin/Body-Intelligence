import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/web_diary_sync.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_operation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'specialist_share_repository.dart';

const specialistSharingEnabled = bool.fromEnvironment(
  'BIL_SPECIALIST_SHARING_V1',
);

final class SupabaseSpecialistShareGateway implements SpecialistShareGateway {
  const SupabaseSpecialistShareGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get ownerId => signedWebDiaryOwner(_client.auth.currentSession);

  @override
  Stream<String?> get ownerChanges => _client.auth.onAuthStateChange.map(
    (state) => signedWebDiaryOwner(state.session),
  );

  @override
  Future<Object?> invoke(
    String owner,
    String operation,
    RpcFields fields,
    bool Function() isCurrent,
  ) => CommunityOwnerOperation.run<Object?>(
    client: _client,
    ownerId: owner,
    readOwner: () => ownerId,
    isCurrentOwner: isCurrent,
    action: (_) async => await _client.rpc(operation, params: fields),
  );
}

typedef SpecialistSnapshotLoader =
    Future<List<SpecialistDay>> Function(
      String owner,
      SpecialistPeriod period,
      Set<SpecialistScope> scopes,
      bool Function() isCurrent,
    );

Future<List<SpecialistDay>> loadSpecialistJournalSnapshot(
  AppDatabase database,
  String owner,
  SpecialistPeriod period,
  Set<SpecialistScope> scopes,
  bool Function() isCurrent,
) async {
  if (period.length * scopes.length > 2048) {
    throw const FormatException('Specialist snapshot is too large');
  }

  void check() {
    if (database.localOwnerId != owner || !isCurrent()) {
      throw const SpecialistSessionChanged();
    }
  }

  final repository = DailyLogRepository(database);
  final weights = WeightRepository(database);
  final rows = <SpecialistDay>[];

  void add(DateTime day, SpecialistScope scope, Map<String, num?> values) {
    final metrics = <String, num>{};
    for (final entry in values.entries) {
      final value = entry.value;
      if (value != null && value.isFinite && value >= 0) {
        metrics[entry.key] = value;
      }
    }
    if (metrics.isNotEmpty) rows.add(SpecialistDay(day, scope, metrics));
  }

  check();
  await database.transaction(() async {
    for (
      var day = period.from;
      !day.isAfter(period.through);
      day = day.add(const Duration(days: 1))
    ) {
      check();
      // Date keys in the journal are local calendar days, not UTC observations.
      final localDay = DateTime(day.year, day.month, day.day);
      final ledger = scopes.contains(SpecialistScope.nutrition)
          ? await repository.readLedger(localDay)
          : null;
      check();
      if (ledger != null) {
        add(day, SpecialistScope.nutrition, {
          'energy_kcal': ledger.calories,
          'protein_g': ledger.protein,
          'carbohydrate_g': ledger.carbohydrates,
          'fat_g': ledger.fat,
          'fiber_g': ledger.fiber,
        });
      }

      if (scopes.contains(SpecialistScope.activity) ||
          scopes.contains(SpecialistScope.sleep)) {
        final log = await repository.getForDay(localDay);
        check();
        if (scopes.contains(SpecialistScope.activity)) {
          add(day, SpecialistScope.activity, {'steps': log?.steps});
        }
        if (scopes.contains(SpecialistScope.sleep)) {
          final hours = log?.sleepHours;
          if (hours != null && hours > 0 && hours <= 24) {
            add(day, SpecialistScope.sleep, {'sleep_minutes': hours * 60});
          }
        }
      }

      if (scopes.contains(SpecialistScope.progress)) {
        final weight = ledger == null
            ? (await weights.getForDay(localDay))?.weight
            : ledger.weightKg;
        check();
        add(day, SpecialistScope.progress, {'weight_kg': weight});
      }
    }
  });
  check();
  return List.unmodifiable(rows);
}
