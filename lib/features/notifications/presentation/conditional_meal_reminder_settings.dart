import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/conditional_meal_reminder_copy.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../daily_log/domain/food_log_meal_selector.dart';
import '../../daily_log/providers/diary_meal_slots_provider.dart';
import '../domain/conditional_meal_reminder.dart';
import '../services/bil_notification_navigation.dart';
import '../services/bil_notification_service.dart';
import '../services/meal_reminder_preferences.dart';

class ConditionalMealReminderSettings extends ConsumerStatefulWidget {
  const ConditionalMealReminderSettings({
    required this.notifications,
    super.key,
  });
  final BilNotificationService notifications;

  @override
  ConsumerState<ConditionalMealReminderSettings> createState() =>
      _ConditionalMealReminderSettingsState();
}

class _ConditionalMealReminderSettingsState
    extends ConsumerState<ConditionalMealReminderSettings> {
  var _saving = false;

  String _text(ConditionalMealReminderText text) => text.resolve(
    BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
  );

  Future<void> _save(
    PreferencesRepository owner,
    MealReminderRule rule, {
    bool requestPermission = false,
  }) async {
    if (!mounted || _saving) return;
    bool current() =>
        mounted && identical(ref.read(mealReminderOwnerProvider), owner);
    if (!current()) return;
    setState(() => _saving = true);
    try {
      if (requestPermission &&
          !await widget.notifications.requestPermission()) {
        if (current()) {
          _report(_text(ConditionalMealReminderText.permissionRequired));
        }
        return;
      }
      if (current()) {
        await MealReminderPreferences(owner).save(rule, isCurrent: current);
      }
    } on Object {
      if (current()) {
        _report(_text(ConditionalMealReminderText.saveFailed));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _report(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _chooseTime(
    PreferencesRepository owner,
    MealReminderRule rule,
  ) async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: rule.hour, minute: rule.minute),
    );
    if (selected == null) return;
    await _save(
      owner,
      MealReminderRule(
        slot: rule.slot,
        hour: selected.hour,
        minute: selected.minute,
        enabled: rule.enabled,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        !BilNotificationNavigation.supportsPlatform(defaultTargetPlatform)) {
      return const SizedBox.shrink();
    }
    final owner = ref.watch(mealReminderOwnerProvider);
    if (owner == null) return const SizedBox.shrink();
    final mealSlots = ref.watch(diaryMealSlotsProvider);
    final rules = ref.watch(mealReminderRulesProvider(owner));
    if (rules.isLoading || mealSlots.isLoading) return const SizedBox.shrink();

    final slots = mealSlots.asData?.value;
    final reminders = rules.asData?.value;
    if (mealSlots.hasError ||
        rules.hasError ||
        slots == null ||
        reminders == null) {
      return Text(_text(ConditionalMealReminderText.readFailed));
    }
    final visible = MealReminderPreferences.forActiveSlots(slots, reminders);
    final labels = {for (final slot in slots) slot.id: slot.displayName};
    return Column(
      key: const Key('conditional-meal-reminders'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BilPearlMaterialCard(
          child: Column(
            children: [
              for (final rule in visible)
                SwitchListTile(
                  key: Key('conditional-meal-${rule.slot.name}'),
                  value: rule.enabled,
                  onChanged: _saving
                      ? null
                      : (enabled) => _save(
                          owner,
                          MealReminderRule(
                            slot: rule.slot,
                            hour: rule.hour,
                            minute: rule.minute,
                            enabled: enabled,
                          ),
                          requestPermission: enabled,
                        ),
                  title: Text(
                    labels[rule.mealSlotId] ??
                        AppLocalizations.of(
                          context,
                        ).text(foodLogMealTitle(rule.slot.name)),
                  ),
                  subtitle: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: _saving
                          ? null
                          : () => _chooseTime(owner, rule),
                      child: Text(
                        TimeOfDay(
                          hour: rule.hour,
                          minute: rule.minute,
                        ).format(context),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
