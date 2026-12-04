import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_lifecycle.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_nutrition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 3, 23, 59, 45);
  final day = const DiaryDayPolicy.calendar().resolve(occurredAt: now);

  AuthoritativeDailyLedger ledger({
    double? calories = 2300.6,
    double? protein = 40,
    bool hasMealEntries = true,
    DayLifecycleState state = DayLifecycleState.open,
  }) => AuthoritativeDailyLedger(
    date: day.localDisplayDate,
    state: state,
    weightKg: null,
    calories: calories,
    protein: protein,
    carbohydrates: null,
    fat: null,
    fiber: null,
    netCarbohydrates: null,
    evidenceCompleteness: .5,
    hasMealEntries: hasMealEntries,
  );

  Map<String, Object>? read({
    AuthoritativeDailyLedger? dailyLedger,
    SubscriptionState? access,
    double? goal = 2100,
  }) => wearableNutritionSnapshot(
    now: now,
    day: day,
    ledger: dailyLedger ?? ledger(),
    calorieGoal: goal,
    subscription: access,
  );

  SubscriptionState paid({
    DateTime? start,
    DateTime? end,
    SubscriptionLifecycle lifecycle = SubscriptionLifecycle.active,
  }) => SubscriptionState(
    plan: CommercePlan.premium,
    authority: EntitlementAuthority.verifiedServer,
    entitlements: const {},
    isPurchasable: false,
    canRestorePurchases: false,
    startedAt: start,
    currentPeriodEndsAt: end,
    lifecycle: lifecycle,
  );

  test('calories can go below zero without unlocking paid data', () {
    expect(read(), {
      'expiresAtMs': day.nextBoundaryInstant.millisecondsSinceEpoch,
      'remainingKcal': -201,
    });
    expect(read(goal: null), isNull);
  });

  test('paid data requires a current verified term and expires at its end', () {
    for (final denied in [
      paid(),
      paid(end: now),
      paid(
        start: now.add(const Duration(seconds: 1)),
        end: day.nextBoundaryInstant,
      ),
      paid(
        end: day.nextBoundaryInstant,
        lifecycle: SubscriptionLifecycle.refunded,
      ),
    ]) {
      expect(read(access: denied)?.containsKey('proteinGrams'), isFalse);
    }
    final end = now.add(const Duration(seconds: 7));
    expect(read(access: paid(end: end)), {
      'expiresAtMs': end.millisecondsSinceEpoch,
      'remainingKcal': -201,
      'proteinGrams': 40.0,
    });
  });

  test(
    'missing recorded evidence never becomes zero for a closed or used day',
    () {
      final access = paid(end: day.nextBoundaryInstant);
      for (final (state, hasMeals) in [
        (DayLifecycleState.closed, false),
        (DayLifecycleState.open, true),
      ]) {
        expect(
          read(
            access: access,
            dailyLedger: ledger(
              state: state,
              calories: null,
              protein: null,
              hasMealEntries: hasMeals,
            ),
          ),
          isNull,
        );
      }
      expect(
        read(
          access: access,
          dailyLedger: ledger(
            calories: null,
            protein: null,
            hasMealEntries: false,
          ),
        ),
        containsPair('remainingKcal', 2100),
      );
    },
  );
}
