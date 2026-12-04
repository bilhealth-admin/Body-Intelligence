import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/environment/app_environment.dart';
import '../../app/localization/bil_locale_policy.dart';
import '../../data/database/database_provider.dart';
import '../../data/repositories/daily_log_repository.dart';
import '../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../commerce/domain/commerce_plan.dart';
import '../commerce/domain/subscription_state.dart';
import '../commerce/providers/commerce_providers.dart';
import '../daily_log/domain/diary_day_policy.dart';
import '../daily_log/domain/diary_nutrition_display.dart';
import '../daily_log/providers/daily_log_provider.dart';
import '../daily_log/providers/diary_day_policy_provider.dart';
import 'providers/dashboard_provider.dart';
import '../profile/providers/profile_auth_identity_provider.dart';
import '../profile/providers/user_profile_provider.dart';

const todayWidgetConsentKey = 'privacy.todayHomeWidget.v1';
const todayWidgetChannel = MethodChannel('bil/today_widget');

Future<bool> setTodayHomeWidgetLocale(Locale locale) async {
  final tag = BilLocalePolicy.canonicalTag(locale);
  if (!BilLocalePolicy.productionTags.contains(tag)) return false;
  try {
    return await todayWidgetChannel.invokeMethod<bool>('setLocale', tag) ==
        true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

bool get todayHomeWidgetSupported =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

String? currentTodayWidgetOwner() => AppEnvironment.supabaseRuntimeReady
    ? Supabase.instance.client.auth.currentUser?.id
    : null;

final todayWidgetConsentProvider = StreamProvider.autoDispose<bool>((ref) {
  final identity = ref.watch(profileAuthIdentityProvider);
  final owner = identity.isLoading || identity.hasError
      ? null
      : identity.asData?.value.ownerId;
  if (owner == null) return Stream.value(false);
  final preferences = ref.watch(preferencesRepositoryProvider);
  if (preferences.localOwnerId != owner) return Stream.value(false);
  return preferences
      .watch(todayWidgetConsentKey)
      .map((value) => value == 'true');
});

typedef _WidgetPublication = ({String owner, Map<String, Object?> snapshot});

final _todayWidgetPublicationProvider = FutureProvider.autoDispose
    .family<_WidgetPublication?, String>((ref, locale) async {
      final consent = ref.watch(todayWidgetConsentProvider);
      if (consent.isLoading ||
          consent.hasError ||
          consent.asData?.value != true) {
        return null;
      }
      final owner = ref
          .watch(profileAuthIdentityProvider)
          .asData
          ?.value
          .ownerId;
      final database = ref.watch(databaseProvider);
      if (owner == null ||
          database.localOwnerId != owner ||
          currentTodayWidgetOwner() != owner) {
        return null;
      }

      final policy = ref.watch(diaryDayPolicyProvider);
      if (policy.isLoading || policy.hasError || policy.asData == null) {
        return null;
      }
      final day = ref.watch(dashboardDiaryDayProvider);
      final date = day.localDisplayDate;
      final meals = ref.watch(todayMealsProvider);
      final water = ref.watch(todayWaterProvider);
      final journal = ref.watch(_todayLedgerChangeProvider(date));
      if (meals.isLoading ||
          meals.hasError ||
          water.isLoading ||
          water.hasError ||
          journal.isLoading ||
          journal.hasError) {
        return null;
      }

      final schedule = ref.watch(nutritionGoalScheduleProvider).asData?.value;
      final defaultGoal = ref.watch(defaultNutritionGoalTargetProvider);
      final goal = schedule == null
          ? null
          : resolveDailyNutritionGoal(
              schedule: schedule,
              date: date,
              defaultGoal: defaultGoal,
            );
      final subscription =
          ref.watch(verifiedEntitlementOwnerIdProvider) == owner
          ? ref.watch(verifiedSubscriptionAccessProvider).asData?.value
          : null;
      final repository = ref.watch(dailyLogRepositoryProvider);
      final ledger = await database.transaction(
        () => repository.readLedger(date),
      );
      if (!ref.mounted || currentTodayWidgetOwner() != owner) return null;

      final now = ref.read(dashboardClockProvider)().toUtc();
      final snapshot = createTodayWidgetSnapshot(
        now: now,
        day: day,
        locale: locale,
        ledger: ledger,
        isDiaryEmpty: meals.asData!.value.every((row) => row.items.isEmpty),
        calorieGoal: goal?.calories,
        waterMilliliters: water.asData!.value.fold<int>(
          0,
          (total, entry) => total + entry.amountMl,
        ),
        subscription: subscription,
      );
      return snapshot == null ? null : (owner: owner, snapshot: snapshot);
    });

@visibleForTesting
Map<String, Object?>? createTodayWidgetSnapshot({
  required DateTime now,
  required DiaryDayAssignment day,
  required String locale,
  required AuthoritativeDailyLedger ledger,
  required bool isDiaryEmpty,
  required double? calorieGoal,
  required int waterMilliliters,
  required SubscriptionState? subscription,
}) {
  final normalExpiry = now.add(const Duration(minutes: 15));
  final dayEnds = day.nextBoundaryInstant;
  final paidCutoff = subscription == null
      ? null
      : verifiedSubscriptionBoundary(subscription);
  final showMacros =
      subscription?.authority == EntitlementAuthority.verifiedServer &&
      subscription?.plan != CommercePlan.free &&
      (paidCutoff == null || paidCutoff.isAfter(now));

  var expires = dayEnds.isBefore(normalExpiry) ? dayEnds : normalExpiry;
  if (showMacros && paidCutoff != null && paidCutoff.isBefore(expires)) {
    expires = paidCutoff;
  }
  if (!expires.isAfter(now)) return null;

  final nutrition = projectDiaryNutrition(
    ledger: ledger,
    isDiaryEmpty: isDiaryEmpty,
    calorieGoal: calorieGoal,
    showMacros: showMacros,
  );
  return {
    'version': 1,
    'homeScreenExposureAcknowledged': true,
    'localeTag': locale,
    'dayKey': day.dayKey,
    'generatedAtUtcMs': now.millisecondsSinceEpoch,
    'expiresAtUtcMs': expires.millisecondsSinceEpoch,
    'remainingKcal': nutrition.remainingKcal,
    'carbsGrams': nutrition.carbsGrams,
    'proteinGrams': nutrition.proteinGrams,
    'fatGrams': nutrition.fatGrams,
    'waterAmount': waterMilliliters,
    'waterUnit': 'ml',
  };
}

final _todayLedgerChangeProvider = StreamProvider.autoDispose.family(
  (Ref ref, DateTime date) =>
      ref.watch(dailyLogRepositoryProvider).watchForDay(date),
);

/// A native widget always receives an explicit clear on owner or consent loss.
/// Published payloads contain display values only, with no account identifier.
class TodayHomeWidgetCoordinator extends ConsumerStatefulWidget {
  const TodayHomeWidgetCoordinator({
    required this.locale,
    required this.child,
    super.key,
  });

  final Locale locale;
  final Widget child;

  @override
  ConsumerState<TodayHomeWidgetCoordinator> createState() =>
      _TodayHomeWidgetCoordinatorState();
}

class _TodayHomeWidgetCoordinatorState
    extends ConsumerState<TodayHomeWidgetCoordinator> {
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    if (!todayHomeWidgetSupported) return;
    unawaited(_send());
    _syncLocale();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _syncLocale();
        ref.invalidate(dashboardDiaryDayProvider);
        ref.invalidate(_todayWidgetPublicationProvider);
      },
    );
  }

  @override
  void didUpdateWidget(TodayHomeWidgetCoordinator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (todayHomeWidgetSupported && widget.locale != oldWidget.locale) {
      _syncLocale();
    }
  }

  void _syncLocale() => unawaited(setTodayHomeWidgetLocale(widget.locale));

  @override
  Widget build(BuildContext context) {
    if (todayHomeWidgetSupported) {
      final tag = BilLocalePolicy.canonicalTag(widget.locale);
      ref.listen(_todayWidgetPublicationProvider(tag), (_, next) {
        unawaited(
          _send(next.isLoading || next.hasError ? null : next.asData?.value),
        );
      });
      ref.listen(
        profileAuthIdentityProvider.select(
          (value) => value.asData?.value.ownerId,
        ),
        (previous, next) {
          if (previous != next) unawaited(_send());
        },
      );
    }
    return widget.child;
  }

  Future<void> _send([_WidgetPublication? value]) async {
    final current = value?.owner == currentTodayWidgetOwner() ? value : null;
    try {
      if (current == null) {
        await todayWidgetChannel.invokeMethod<bool>('clearToday');
      } else {
        await todayWidgetChannel.invokeMethod<bool>(
          'publishToday',
          current.snapshot,
        );
      }
    } on MissingPluginException {
      // Existing binaries and non-mobile engines have no Today widget channel.
    } on PlatformException {
      // Native storage is optional and expires independently of the app.
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }
}
