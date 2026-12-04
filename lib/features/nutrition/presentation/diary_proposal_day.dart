import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../commerce/providers/commerce_providers.dart';
import '../../daily_log/domain/diary_day_policy.dart';
import '../../daily_log/providers/daily_log_provider.dart';
import '../../daily_log/providers/diary_day_policy_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import 'nutrition_entry_fields.dart';

/// Captures the proposal day once. Explicit diary visits do not wait for the
/// account's default policy, and an unavailable default never becomes a write
/// against a different calendar day.
Future<DateTime?> captureDiaryProposalDay(BuildContext context) async {
  final scope = ProviderScope.containerOf(context, listen: false);
  final repository = scope.read(preferencesRepositoryProvider);
  final visit = scope.read(verifiedEntitlementOwnerVisitProvider);
  final instant = scope.read(dailyLogCalendarClockProvider)();
  final result = Completer<DiaryDayPolicy?>();
  bool isCurrent() =>
      context.mounted &&
      identical(repository, scope.read(preferencesRepositoryProvider)) &&
      visit == scope.read(verifiedEntitlementOwnerVisitProvider);
  void retire() {
    if (!isCurrent() && !result.isCompleted) result.complete(null);
  }

  final ownerChanges = scope.listen(
    verifiedEntitlementOwnerVisitProvider,
    (_, _) => retire(),
  );
  final repositoryChanges = scope.listen(
    preferencesRepositoryProvider,
    (_, _) => retire(),
  );
  final policyChanges = scope.listen(diaryDayPolicyProvider, (_, state) {
    retire();
    if (result.isCompleted || state.isLoading) return;
    state.whenData(result.complete);
    if (state.asError case final failure?) {
      result.completeError(failure.error, failure.stackTrace);
    }
  }, fireImmediately: true);
  try {
    final policy = await result.future;
    if (policy == null || !isCurrent()) return null;
    return DateUtils.dateOnly(
      policy.resolve(occurredAt: instant).localDisplayDate,
    );
  } on Object {
    if (context.mounted && isCurrent()) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            nutritionEntryText(
              context,
              'The diary day is unavailable. Try again.',
              'يوم السجل غير متاح الآن. حاول مجددًا.',
            ),
          ),
        ),
      );
    }
    return null;
  } finally {
    policyChanges.close();
    repositoryChanges.close();
    ownerChanges.close();
  }
}
