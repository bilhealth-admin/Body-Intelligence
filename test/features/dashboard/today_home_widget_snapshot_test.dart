import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/dashboard/today_home_widget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 3, 23, 55);
  final day = const DiaryDayPolicy.calendar().resolve(occurredAt: now);

  AuthoritativeDailyLedger ledger({
    double? calories = 955.4,
    double? protein = 44,
    DayLifecycleState state = DayLifecycleState.open,
  }) => AuthoritativeDailyLedger(
    date: day.localDisplayDate,
    state: state,
    weightKg: 75,
    calories: calories,
    protein: protein,
    carbohydrates: 108.5,
    fat: 35,
    fiber: 12,
    netCarbohydrates: 96.5,
    evidenceCompleteness: 0.85,
  );

  SubscriptionState plan(CommercePlan plan, {DateTime? periodEnd}) =>
      SubscriptionState(
        plan: plan,
        entitlements: const {},
        authority: EntitlementAuthority.verifiedServer,
        isPurchasable: false,
        canRestorePurchases: false,
        currentPeriodEndsAt: periodEnd,
      );

  Map<String, Object?>? read({
    DateTime? instant,
    AuthoritativeDailyLedger? result,
    bool empty = false,
    SubscriptionState? access,
  }) => createTodayWidgetSnapshot(
    now: instant ?? now,
    day: day,
    locale: 'ar',
    ledger: result ?? ledger(),
    isDiaryEmpty: empty,
    calorieGoal: 2_000,
    waterMilliliters: 500,
    subscription: access,
  );

  test('wire carries Today-only totals and ends at the diary boundary', () {
    final snapshot = read(access: plan(CommercePlan.premium))!;
    expect(snapshot, {
      'version': 1,
      'homeScreenExposureAcknowledged': true,
      'localeTag': 'ar',
      'dayKey': day.dayKey,
      'generatedAtUtcMs': now.millisecondsSinceEpoch,
      'expiresAtUtcMs': day.nextBoundaryInstant.millisecondsSinceEpoch,
      'remainingKcal': 1045,
      'carbsGrams': 108.5,
      'proteinGrams': 44.0,
      'fatGrams': 35.0,
      'waterAmount': 500,
      'waterUnit': 'ml',
    });
    expect(read(instant: day.nextBoundaryInstant), isNull);
  });

  test('free access and missing or expired proof exclude all paid macros', () {
    for (final access in [
      null,
      plan(CommercePlan.free),
      plan(CommercePlan.premium, periodEnd: now),
    ]) {
      final snapshot = read(access: access)!;
      expect(snapshot['proteinGrams'], isNull);
      expect(snapshot['carbsGrams'], isNull);
      expect(snapshot['fatGrams'], isNull);
      expect(snapshot['remainingKcal'], 1045);
      expect(snapshot['waterAmount'], 500);
    }
  });

  test('a paid snapshot expires no later than the active payment period', () {
    final paidEnd = now.add(const Duration(seconds: 45));
    final snapshot = read(
      access: plan(CommercePlan.premiumAiCoach, periodEnd: paidEnd),
    )!;
    expect(snapshot['expiresAtUtcMs'], paidEnd.millisecondsSinceEpoch);
    expect(snapshot['proteinGrams'], 44);
  });

  test(
    'unavailable evidence is not rendered as zero after close or logging',
    () {
      final access = plan(CommercePlan.premium);
      for (final (state, empty) in [
        (DayLifecycleState.closed, true),
        (DayLifecycleState.open, false),
      ]) {
        final snapshot = read(
          access: access,
          result: ledger(calories: null, protein: null, state: state),
          empty: empty,
        )!;
        expect(snapshot['remainingKcal'], isNull);
        expect(snapshot['proteinGrams'], isNull);
      }

      final neverLogged = read(
        access: access,
        result: ledger(
          calories: null,
          protein: null,
          state: DayLifecycleState.notStarted,
        ),
        empty: true,
      )!;
      expect(neverLogged['remainingKcal'], 2_000);
      expect(neverLogged['proteinGrams'], 0);
    },
  );
}
