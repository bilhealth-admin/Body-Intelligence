import 'dart:async';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/app_commands/coach_health_brief_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/coach_context_preferences.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/coach_context_snapshot.dart';
import 'package:body_intelligence_log/features/intelligence_center/presentation/intelligence_center_page.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/coach_daily_brief.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/coach_overview_context_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

class _Preferences extends PreferencesRepository {
  _Preferences(super.database);
  final encoded = const CoachContextPreferences(
    focuses: {CoachContextFocus.training},
  ).encode();

  @override
  Future<String?> get(String key) async =>
      key == CoachContextPreferences.storageKey ? encoded : null;

  @override
  Stream<String?> watch(String key) =>
      Stream.value(key == CoachContextPreferences.storageKey ? encoded : null);
}

class _Daily extends DailyLogRepository {
  _Daily(super.database);
  final readDays = <DateTime>[];

  @override
  Future<DailyLog?> getForDay(DateTime date) async {
    readDays.add(date);
    return null;
  }
}

void main() {
  _assertOverviewRefresh(
    'observed Overview and brief cross midnight without a database write',
    start: DateTime(2026, 10, 25, 23, 59, 59),
  );
  test(
    'remaining and brief use diary day while explicit lookups keep dates',
    () {
      final actual = DateTime.utc(2026, 10, 26, 3);
      final snapshot = CoachContextSnapshot(
        generatedAt: actual,
        diaryDayKey: '2026-10-25',
        profile: const {'profileSaved': true},
        weights: const [],
        nutritionDays: const [
          CoachNutritionDay(
            day: '2026-10-25',
            meals: [],
            calories: 300,
            protein: 40,
            carbs: 25,
            fat: 15,
            sodium: 0,
          ),
          CoachNutritionDay(
            day: '2026-10-26',
            meals: [],
            calories: 100,
            protein: 20,
            carbs: 5,
            fat: 5,
            sodium: 0,
          ),
        ],
        waterHistory: const [],
        computedHealth: const {
          'dailyTargets': {
            'caloriesKcal': 2000,
            'proteinG': 100,
            'carbsG': 200,
            'fatG': 65,
          },
        },
      );

      expect(snapshot.nutritionRemainingForDiaryDay(actual)?['proteinG'], 60);
      expect(snapshot.nutritionRemainingFor(actual)?['proteinG'], 80);
      expect(snapshot.toJson(), isNot(contains('diaryDayKey')));
      final brief = const CoachDailyBriefEngine().build(
        context: snapshot,
        now: actual,
        locale: 'en',
      );
      expect(brief.kind, CoachDailyBriefKind.nutrition);
      expect(brief.message, contains('60 g protein and 1700 kcal'));
    },
  );
  _assertOverviewRefresh(
    'Overview and brief follow a cutoff without changing the event clock',
    start: DateTime.utc(2026, 10, 26, 3, 59, 59),
    policy: DiaryDayPolicy.custom(
      zoneId: 'Etc/UTC',
      cutoffMinutes: 240,
      locationForId: (_) => tz.UTC,
    ),
  );
}

void _assertOverviewRefresh(
  String name, {
  required DateTime start,
  DiaryDayPolicy? policy,
}) {
  testWidgets(name, (tester) async {
    final initialClock = tester.binding.clock.now();
    final database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'owner-a',
    );
    final preferences = _Preferences(database);
    final daily = _Daily(database);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        preferencesRepositoryProvider.overrideWithValue(preferences),
        dailyLogRepositoryProvider.overrideWithValue(daily),
        coachNativeOwnerWitnessProvider.overrideWithValue(null),
        if (policy != null)
          diaryDayPolicyProvider.overrideWithValue(AsyncData(policy)),
        intelligenceConversationClockProvider.overrideWithValue(
          () => start.add(tester.binding.clock.now().difference(initialClock)),
        ),
      ],
    );
    final brief = container.listen(coachHealthBriefProvider, (_, _) {});
    final overview = container.listen(
      coachOverviewPresentationContextProvider,
      (_, _) {},
    );
    try {
      await tester.pump();
      final before = container.read(coachOverviewPresentationContextProvider)!;
      expect(before.snapshot.generatedAt, start);
      expect(before.snapshot.diaryDayKey, '2026-10-25');
      expect(daily.readDays, [DateTime(2026, 10, 25)]);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      final after = container.read(coachOverviewPresentationContextProvider)!;
      expect(after.snapshot.generatedAt, start.add(const Duration(seconds: 1)));
      expect(after.snapshot.diaryDayKey, '2026-10-26');
      expect(identical(after, before), isFalse);
      expect(
        container.read(coachHealthBriefProvider).asData!.value.diaryDayKey,
        '2026-10-26',
      );
      expect(daily.readDays, [DateTime(2026, 10, 25), DateTime(2026, 10, 26)]);
    } finally {
      overview.close();
      brief.close();
      container.dispose();
      database.close().ignore();
      await tester.pump();
    }
  });
}
