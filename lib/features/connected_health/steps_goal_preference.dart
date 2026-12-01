import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../profile/providers/user_profile_provider.dart';

const stepDailyGoalPreferenceKey = 'steps.dailyGoal';
const stepGoalMinimum = 1000;
const stepGoalMaximum = 100000;

int? parseStoredStepGoal(String? raw) {
  if (raw == null || !RegExp(r'^\d+$').hasMatch(raw.trim())) return null;
  final value = int.tryParse(raw.trim());
  if (value == null || value < stepGoalMinimum || value > stepGoalMaximum) {
    return null;
  }
  return value;
}

final storedDailyStepGoalProvider = FutureProvider.autoDispose<int?>((
  ref,
) async {
  final preferences = ref.watch(preferencesRepositoryProvider);
  return parseStoredStepGoal(await preferences.get(stepDailyGoalPreferenceKey));
});
