part of 'wellness_tools_pages.dart';

extension _FastingTimerActions on _FastingTimerPageState {
  Future<void> _start() async {
    if (busy) return;
    _updateState(() => busy = true);
    final now = DateTime.now();
    final languageCode = Localizations.localeOf(context).languageCode;
    final prefs = ref.read(preferencesRepositoryProvider);
    final next = FastingSession(startedAt: now, targetHours: targetHours);
    try {
      await prefs.mutate(
        set: {
          'wellness_fasting_session_v2': jsonEncode(next.toJson()),
          'wellness_fasting_started_at': now.toIso8601String(),
          'wellness_fasting_target_hours': '$targetHours',
        },
      );
      if (mounted) _updateState(() => session = next);
      try {
        final notifications = ref.read(fastingNotificationServiceProvider);
        final allowed = await notifications.requestPermission();
        final target = next.targetNotificationAt(DateTime.now());
        if (!allowed) {
          _message(
            tr(
              'The fast started, but notifications are not permitted on this device.',
              'بدأ الصيام المتقطع، لكن الإشعارات غير مسموح بها على هذا الجهاز.',
            ),
          );
          if (notifyAtTarget) {
            await prefs.set('wellness_fasting_notify_target', 'false');
            if (mounted) _updateState(() => notifyAtTarget = false);
          }
        } else if (target != null) {
          await notifications.showFastingOngoing(
            target: target,
            languageCode: languageCode,
          );
          await notifications.scheduleFastingHydration(
            startedAt: next.startedAt,
            target: target,
            languageCode: languageCode,
          );
          if (notifyAtTarget) {
            await notifications.scheduleFastingTarget(
              target: target,
              languageCode: languageCode,
            );
          }
          await _refreshNotificationTruth();
        }
      } catch (_) {
        _message(
          tr(
            'The fast started, but its notification could not be scheduled.',
            'بدأ الصيام المتقطع، لكن تعذر جدولة الإشعار.',
          ),
        );
      }
      try {
        await ref
            .read(lifeContextRepositoryProvider)
            .add(
              occurredAt: now,
              type: 'fasting',
              details: 'User started a $targetHours-hour fasting timer.',
              useInInsights: true,
            );
      } catch (_) {
        // The durable session is authoritative; optional insight context must
        // never make a committed timer appear to have failed.
      }
    } catch (_) {
      _message(
        tr(
          'The fast could not be started. Your previous state was preserved.',
          'تعذر بدء الصيام المتقطع. تم الاحتفاظ بحالتك السابقة.',
        ),
      );
    } finally {
      if (mounted) _updateState(() => busy = false);
    }
  }

  Future<void> _stop() async {
    if (busy) return;
    final displayed = session;
    if (displayed == null) return;
    final repository = ref.read(fastingHistoryRepositoryProvider);
    final visit = ref.read(fastingHistoryOwnerVisitProvider);
    final languageCode = Localizations.localeOf(context).languageCode;
    bool isCurrent() =>
        mounted &&
        identical(visit, ref.read(fastingHistoryOwnerVisitProvider)) &&
        identical(repository, ref.read(fastingHistoryRepositoryProvider));

    _updateState(() => busy = true);
    final endedAt = DateTime.now();
    final entry = FastingHistoryEntry(
      startedAt: displayed.startedAt,
      endedAt: endedAt,
      targetHours: displayed.targetHours,
      endedDayKey: dayKeyFor(endedAt),
    );
    try {
      final completed = await repository.endActive(
        displayed,
        entry,
        isCurrent: isCurrent,
      );
      if (!isCurrent()) return;
      if (completed == null) {
        _message(_historyText(FastingHistoryRuntimeCopy.changed));
        await _load();
        return;
      }
      _updateState(() => session = null);
      ref.invalidate(weeklyReportProvider);
      try {
        final outcome =
            await CoachFastingNotificationSync(
              preferences: repository.preferences,
              notifications: ref.read(fastingNotificationServiceProvider),
            ).syncLatest(
              languageCode: languageCode,
              checkAccess: () {
                if (!isCurrent()) throw StateError('fasting_owner_changed');
              },
            );
        if (!isCurrent()) return;
        if (outcome.status == CoachFastingNotificationStatus.unavailable) {
          _showStopNotificationFailure();
        }
        await _refreshNotificationTruth(isCurrent: isCurrent);
      } catch (_) {
        if (isCurrent()) _showStopNotificationFailure();
      }
    } catch (_) {
      if (!isCurrent()) return;
      _message(
        tr(
          'The fast could not be ended. The active timer was preserved.',
          'تعذر إنهاء الصيام المتقطع. تم الاحتفاظ بالمؤقت النشط.',
        ),
      );
    } finally {
      if (isCurrent()) _updateState(() => busy = false);
    }
  }

  void _showStopNotificationFailure() {
    _message(
      tr(
        'The fast ended, but its notification could not be cleared.',
        'انتهى الصيام المتقطع، لكن تعذر إلغاء إشعاره.',
      ),
    );
  }

  Future<void> _setTargetNotification(bool value) async {
    if (busy) return;
    _updateState(() => busy = true);
    try {
      if (value) {
        final allowed = await ref
            .read(fastingNotificationServiceProvider)
            .requestPermission();
        if (!allowed) {
          _message(
            tr(
              'Notification permission is off. You can enable it in phone settings.',
              'إذن الإشعارات متوقف. يمكنك تفعيله من إعدادات الهاتف.',
            ),
          );
          await ref
              .read(preferencesRepositoryProvider)
              .set('wellness_fasting_notify_target', 'false');
          if (mounted) _updateState(() => notifyAtTarget = false);
          await _refreshNotificationTruth();
          return;
        }
      }
      await ref
          .read(preferencesRepositoryProvider)
          .set('wellness_fasting_notify_target', '$value');
      if (mounted) _updateState(() => notifyAtTarget = value);
      await _refreshNotificationTruth();
    } catch (_) {
      _message(
        tr(
          'The notification preference could not be saved.',
          'تعذر حفظ تفضيل الإشعار.',
        ),
      );
    } finally {
      if (mounted) _updateState(() => busy = false);
    }
  }

  Future<void> _openNotificationSettings() async {
    try {
      await ref.read(fastingNotificationServiceProvider).openSystemSettings();
      await _refreshNotificationTruth();
    } on Object {
      _message(
        tr(
          'Phone notification settings could not be opened.',
          'تعذّر فتح إعدادات إشعارات الهاتف.',
        ),
      );
    }
  }

  Future<void> _chooseCustomWindow() async {
    final selected = await showDialog<int>(
      context: context,
      builder: (_) => _CustomFastingWindowDialog(initialHours: targetHours),
    );
    if (selected != null && mounted) {
      _updateState(() => targetHours = selected);
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _CustomFastingWindowDialog extends StatefulWidget {
  const _CustomFastingWindowDialog({required this.initialHours});

  final int initialHours;

  @override
  State<_CustomFastingWindowDialog> createState() =>
      _CustomFastingWindowDialogState();
}

class _CustomFastingWindowDialogState extends State<_CustomFastingWindowDialog>
    with _WellnessCopy {
  late final TextEditingController _controller;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialHours}');
  }

  @override
  void dispose() {
    // The controller belongs to the dialog subtree, including its exit
    // transition. Completing showDialog's result does not dispose that tree.
    _controller.dispose();
    super.dispose();
  }

  void _finish(int? hours) {
    if (!mounted || _closing || ModalRoute.of(context)?.isCurrent != true) return;
    _closing = true;
    Navigator.of(context).pop(hours);
  }

  void _submit() {
    if (!mounted || _closing) return;
    final hours = parseLocalizedInteger(
      _controller.text,
      localeTag: Localizations.localeOf(context).toLanguageTag(),
    );
    if (hours == null || hours < 1 || hours > 23) return;
    _finish(hours);
  }

  @override
  Widget build(BuildContext context) => BilPearlMaterialAlertDialog(
    title: Text(tr('Custom fasting window', 'نافذة صيام مخصصة')),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: tr('Fasting hours', 'ساعات الصيام'),
        helperText: '1–23',
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => _finish(null),
        child: Text(tr('Cancel', 'إلغاء')),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(tr('Apply', 'تطبيق')),
      ),
    ],
  );
}
