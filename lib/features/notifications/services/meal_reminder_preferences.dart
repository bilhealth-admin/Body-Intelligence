import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/preferences_repository.dart';
import '../../daily_log/domain/diary_meal_slot.dart';
import '../../profile/providers/profile_auth_identity_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../domain/conditional_meal_reminder.dart';

final mealReminderOwnerProvider = Provider<PreferencesRepository?>((ref) {
  final identity = ref.watch(profileAuthIdentityProvider);
  final owner = identity.asData?.value;
  if (identity.isLoading || identity.hasError || owner == null) return null;
  final repository = ref.watch(preferencesRepositoryProvider);
  return owner.ownerId == repository.localOwnerId ? repository : null;
});

final mealReminderRulesProvider = StreamProvider.autoDispose
    .family<List<MealReminderRule>, PreferencesRepository>((ref, repository) {
      return repository
          .watch(MealReminderPreferences.key)
          .map(MealReminderPreferences.decode);
    });

final class MealReminderPreferences {
  const MealReminderPreferences(this._repository);
  final PreferencesRepository _repository;

  static const key = 'notifications.conditionalMeals.v1';

  static List<MealReminderRule> decode(String? stored) {
    final rules = <MealReminderSlot, MealReminderRule>{};
    if (stored != null) {
      final raw = jsonDecode(stored);
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('Invalid meal reminder settings');
      }
      for (final entry in raw.entries) {
        final slot = MealReminderSlot.forId(entry.key);
        final value = entry.value;
        if (slot == null || value == null) continue;
        if (value case {
          'hour': final int hour,
          'minute': final int minute,
          'enabled': final bool enabled,
        } when hour >= 0 && hour < 24 && minute >= 0 && minute < 60) {
          rules[slot] = MealReminderRule(
            slot: slot,
            hour: hour,
            minute: minute,
            enabled: enabled,
          );
        } else {
          throw const FormatException('Invalid meal reminder settings');
        }
      }
    }
    return [
      for (final slot in MealReminderSlot.values)
        rules.remove(slot) ?? defaults(slot),
      ...rules.values,
    ];
  }

  static MealReminderRule defaults(MealReminderSlot slot) => MealReminderRule(
    slot: slot,
    hour: slot.defaultHour,
    minute: 0,
    enabled: false,
  );

  static List<MealReminderRule> forActiveSlots(
    Iterable<DiaryMealSlot> slots,
    Iterable<MealReminderRule> saved,
  ) {
    final byId = {for (final rule in saved) rule.mealSlotId: rule};
    return [
      for (final slot in slots)
        if (slot.showWhenEmpty)
          if (MealReminderSlot.forId(slot.id) case final target?)
            byId[slot.id] ?? defaults(target),
    ];
  }

  Future<void> save(
    MealReminderRule updated, {
    required bool Function() isCurrent,
  }) async {
    await _repository.update(key, (stored) {
      final rules = {
        for (final rule in decode(stored)) rule.mealSlotId: _toJson(rule),
      };
      rules[updated.mealSlotId] = _toJson(updated);
      return jsonEncode(rules);
    }, isCurrent: isCurrent);
  }

  static Map<String, Object> _toJson(MealReminderRule rule) => {
    'hour': rule.hour,
    'minute': rule.minute,
    'enabled': rule.enabled,
  };
}
