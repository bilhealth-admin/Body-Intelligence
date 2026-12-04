part of 'wellness_tools_pages.dart';

extension _SleepTrackerSchedule on _SleepTrackerPageState {
  Widget _sleepScheduleCard() {
    final material = MaterialLocalizations.of(context);
    final scheduleLabels = bilSleepScheduleLabels(
      Localizations.localeOf(context).toLanguageTag(),
    );
    String formatTime(int hour, int minute) =>
        material.formatTimeOfDay(TimeOfDay(hour: hour, minute: minute));
    final goalHours = sleepSchedule.goalMinutes / 60;
    final windowHours = sleepSchedule.scheduledWindowMinutes ~/ 60;
    final windowMinutes = sleepSchedule.scheduledWindowMinutes % 60;
    final windowLabel = windowMinutes == 0
        ? tr('$windowHours h', '$windowHours س')
        : tr(
            '$windowHours h $windowMinutes min',
            '$windowHours س $windowMinutes د',
          );
    return BilPearlMaterialCard(
      key: const Key('sleep-schedule-card'),
      child: Column(
        children: [
          SwitchListTile.adaptive(
            key: const Key('sleep-schedule-toggle'),
            horizontalTitleGap: 12,
            secondary: const _SleepSemanticGlyph(
              kind: BilSemanticIconKind.notifications,
            ),
            title: Text(
              '${tr('Sleep', 'النوم')} · ${tr('Daily reminders', 'التذكيرات اليومية')}',
            ),
            value: pendingScheduleEnabled ?? sleepSchedule.enabled,
            onChanged: scheduleLoading || scheduleSaving
                ? null
                : _setSleepScheduleEnabled,
          ),
          const Divider(height: 1),
          ListTile(
            enabled: !scheduleLoading && !scheduleSaving,
            horizontalTitleGap: 12,
            leading: const _SleepSemanticGlyph(kind: BilSemanticIconKind.sleep),
            title: Text(scheduleLabels.$1),
            trailing: Text(
              formatTime(sleepSchedule.bedHour, sleepSchedule.bedMinute),
            ),
            onTap: () => _chooseSleepTime(wake: false),
          ),
          ListTile(
            enabled: !scheduleLoading && !scheduleSaving,
            horizontalTitleGap: 12,
            leading: const _SleepSemanticGlyph(kind: BilSemanticIconKind.time),
            title: Text(scheduleLabels.$2),
            trailing: Text(
              formatTime(sleepSchedule.wakeHour, sleepSchedule.wakeMinute),
            ),
            onTap: () => _chooseSleepTime(wake: true),
          ),
          ListTile(
            key: const Key('sleep-scheduled-window'),
            horizontalTitleGap: 12,
            leading: const _SleepSemanticGlyph(kind: BilSemanticIconKind.time),
            title: Text(tr('Scheduled window', 'نافذة النوم المجدولة')),
            subtitle: Text(
              tr(
                '$windowLabel · local time; the phone adjusts reminders for timezone and daylight-saving changes.',
                '$windowLabel · بالتوقيت المحلي؛ يضبط الهاتف التذكيرات عند تغيّر المنطقة الزمنية والتوقيت الصيفي.',
              ),
            ),
          ),
          ListTile(
            horizontalTitleGap: 12,
            leading: const _SleepSemanticGlyph(kind: BilSemanticIconKind.goals),
            title: Text('${tr('Sleep', 'النوم')} · ${tr('Goal', 'الهدف')}'),
            subtitle: Text(
              '${goalHours.toStringAsFixed(goalHours % 1 == 0 ? 0 : 1)} ${tr('hours', 'ساعة')}',
            ),
            trailing: bilPearlPopupMenuButton<int>(
              enabled: !scheduleLoading && !scheduleSaving,
              tooltip: tr('Goal', 'الهدف'),
              onSelected: (minutes) => _saveSleepSchedule(
                sleepSchedule.copyWith(goalMinutes: minutes),
              ),
              itemBuilder: (_) => [
                for (final minutes in const [420, 450, 480, 540])
                  PopupMenuItem(
                    value: minutes,
                    child: Text(
                      '${(minutes / 60).toStringAsFixed(minutes % 60 == 0 ? 0 : 1)} ${tr('hours', 'ساعة')}',
                    ),
                  ),
              ],
            ),
          ),
          ListTile(
            horizontalTitleGap: 12,
            leading: const _SleepSemanticGlyph(
              kind: BilSemanticIconKind.notifications,
            ),
            title: Text('${tr('Sleep', 'النوم')} · ${tr('Reminder', 'تذكير')}'),
            subtitle: Text(
              tr(
                '${sleepSchedule.windDownMinutes} min',
                '${sleepSchedule.windDownMinutes} د',
              ),
            ),
            trailing: bilPearlPopupMenuButton<int>(
              enabled: !scheduleLoading && !scheduleSaving,
              tooltip: tr('Time', 'الوقت'),
              onSelected: (minutes) => _saveSleepSchedule(
                sleepSchedule.copyWith(windDownMinutes: minutes),
              ),
              itemBuilder: (_) => [
                for (final minutes in const [15, 30, 45, 60])
                  PopupMenuItem(
                    value: minutes,
                    child: Text(tr('$minutes min', '$minutes د')),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              tr(
                'For adults, planning goals start at 7 hours. The schedule is guidance; your recorded sleep remains the actual value and is never rewritten to match the goal.',
                'للبالغين تبدأ أهداف التخطيط من 7 ساعات. الجدول إرشادي؛ ويبقى نومك المسجل هو القيمة الفعلية ولا يُعدّل ليتوافق مع الهدف.',
              ),
            ),
          ),
          if (scheduleError != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  scheduleError!,
                  key: const Key('sleep-schedule-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SizedBox(
              height: scheduleSaving ? 24 : 4,
              child: scheduleSaving ? const BilFeatureWelcomeStatus() : null,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _loadSleepSchedule() async {
    final value = await sleepScheduleStore.load();
    if (!mounted) return;
    _updateState(() {
      sleepSchedule = value;
      scheduleLoading = false;
    });
  }

  Future<void> _setSleepScheduleEnabled(bool enabled) async {
    if (scheduleLoading || scheduleSaving || enabled == sleepSchedule.enabled) {
      return;
    }
    await _saveSleepSchedule(sleepSchedule.copyWith(enabled: enabled));
  }

  Future<void> _chooseSleepTime({required bool wake}) async {
    final initial = TimeOfDay(
      hour: wake ? sleepSchedule.wakeHour : sleepSchedule.bedHour,
      minute: wake ? sleepSchedule.wakeMinute : sleepSchedule.bedMinute,
    );
    final selected = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (selected == null || !mounted) return;
    await _saveSleepSchedule(
      wake
          ? sleepSchedule.copyWith(
              wakeHour: selected.hour,
              wakeMinute: selected.minute,
            )
          : sleepSchedule.copyWith(
              bedHour: selected.hour,
              bedMinute: selected.minute,
            ),
    );
  }

  Future<void> _saveSleepSchedule(SleepSchedule value) async {
    if (scheduleLoading || scheduleSaving) return;
    // A legacy goal may need correction before enabling, never before opting
    // out. Preserve the user's stored clock/goal values when cancelling.
    final issue = value.enabled ? value.issue : null;
    if (issue != null) {
      _updateState(
        () => scheduleError = switch (issue) {
          SleepScheduleIssue.goalExceedsWindow => tr(
            'The scheduled window must be at least as long as the sleep goal. Adjust bedtime, wake time, or the goal.',
            'يجب ألا تقل نافذة النوم المجدولة عن هدف النوم. عدّل وقت النوم أو الاستيقاظ أو الهدف.',
          ),
          SleepScheduleIssue.emptyWindow => tr(
            'Bedtime and wake time cannot be the same.',
            'لا يمكن أن يتطابق وقت النوم ووقت الاستيقاظ.',
          ),
          SleepScheduleIssue.invalidGoal => tr(
            'Choose an adult sleep goal from 7 to 12 hours.',
            'اختر هدف نوم للبالغين من 7 إلى 12 ساعة.',
          ),
          SleepScheduleIssue.invalidClock ||
          SleepScheduleIssue.invalidWindDown => tr(
            'Check the schedule values and try again.',
            'راجع قيم الجدول وحاول مجددًا.',
          ),
        },
      );
      return;
    }
    final languageCode = Localizations.localeOf(context).languageCode;
    final notifications = ref.read(fastingNotificationServiceProvider);
    final previous = sleepSchedule;
    Future<void> applyNotifications(SleepSchedule schedule) async {
      if (schedule.enabled) {
        await notifications.scheduleSleepSchedule(
          bedHour: schedule.bedHour,
          bedMinute: schedule.bedMinute,
          wakeHour: schedule.wakeHour,
          wakeMinute: schedule.wakeMinute,
          windDownMinutes: schedule.windDownMinutes,
          languageCode: languageCode,
        );
      } else {
        await notifications.cancelSleepSchedule();
      }
    }

    _updateState(() {
      scheduleError = null;
      scheduleSaving = true;
      // Acknowledge the gesture immediately; the disabled switch stays in
      // this pending position until the single permission/save attempt ends.
      pendingScheduleEnabled = value.enabled;
    });
    var notificationChangeAttempted = false;
    try {
      if (value.enabled && !previous.enabled) {
        final allowed = await notifications.requestPermission();
        if (!mounted) return;
        if (!allowed) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Notification permission is off. You can enable it in phone settings.',
                  'إذن الإشعارات متوقف. يمكنك تفعيله من إعدادات الهاتف.',
                ),
              ),
              action: SnackBarAction(
                label: tr('Settings', 'الإعدادات'),
                onPressed: notifications.openSystemSettings,
              ),
            ),
          );
          return;
        }
      }
      notificationChangeAttempted = true;
      await applyNotifications(value);
      // Do not persist success before the native operation succeeds. A failed
      // schedule/cancellation must not disagree with the switch after reopen.
      await sleepScheduleStore.save(value);
      if (!mounted) return;
      _updateState(() {
        sleepSchedule = value;
        scheduleError = null;
      });
    } on Object {
      if (notificationChangeAttempted) {
        try {
          await applyNotifications(previous);
        } on Object {
          // Keep the last persisted preference and report the failed update
          // below, including when native rollback cannot complete.
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'The notification preference could not be saved.',
              'تعذر حفظ تفضيل الإشعار.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        _updateState(() {
          pendingScheduleEnabled = null;
          scheduleSaving = false;
        });
      }
    }
  }
}

/// Quiet monochrome sleep icons match the rest of the page's information rows.
/// The fixed slot preserves alignment while the parent tile keeps semantics.
class _SleepSemanticGlyph extends StatelessWidget {
  const _SleepSemanticGlyph({required this.kind});

  final BilSemanticIconKind kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: Icon(
            BilSemanticIcons.spec(kind).iconFor(theme.platform),
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
