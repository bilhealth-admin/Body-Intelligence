part of 'wellness_tools_pages.dart';

class SleepTrackerPage extends ConsumerStatefulWidget {
  const SleepTrackerPage({super.key, this.diaryDay});

  final DiaryRouteDay? diaryDay;

  @override
  ConsumerState<SleepTrackerPage> createState() => _SleepTrackerPageState();
}

class _SleepTrackerPageState extends ConsumerState<SleepTrackerPage>
    with SingleTickerProviderStateMixin, _WellnessCopy {
  double? hours;
  double? recordedHours;
  DateTime? manualUpdatedAt;
  int insightWindowDays = 7;
  SleepSchedule sleepSchedule = const SleepSchedule.defaults();
  late final SleepScheduleStore sleepScheduleStore;
  bool scheduleLoading = true;
  bool scheduleSaving = false;
  bool? pendingScheduleEnabled;
  String? scheduleError;
  bool saving = false;
  bool recordLoading = true;
  Object? recordError;
  Object? insightsRepository;
  int insightsRevision = 0;
  Stream<List<DailyLog>>? insightsStream;
  late final AppDatabase recordDatabase;
  late final bool recordScopeAvailable;
  late DateTime recordDate;
  DateTime? foodDiaryDate;
  late final TabController tabController;

  @override
  void initState() {
    super.initState();
    recordDatabase = ref.read(databaseProvider);
    final selectedDay = widget.diaryDay?.selectedDateFor(recordDatabase);
    recordDate = DateUtils.dateOnly(selectedDay ?? _today);
    recordScopeAvailable = widget.diaryDay == null || selectedDay != null;
    tabController = TabController(length: 2, vsync: this);
    sleepScheduleStore = SleepScheduleStore();
    Future<void>.microtask(_loadRecord);
    Future<void>.microtask(_loadSleepSchedule);
  }

  @override
  void dispose() {
    tabController.dispose();
    super.dispose();
  }

  DateTime get _today =>
      DateUtils.dateOnly(ref.read(sleepNowProvider)().toLocal());

  bool get _recordIsCurrent =>
      mounted &&
      recordScopeAvailable &&
      identical(ref.read(databaseProvider), recordDatabase);

  @override
  Widget build(BuildContext context) {
    final recordAvailable =
        recordScopeAvailable &&
        identical(ref.watch(databaseProvider), recordDatabase);
    return BilCalmVisualScope(
      builder: (context) => PopScope(
        canPop: !saving,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              onPressed: saving
                  ? null
                  : () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/wellness-library');
                      }
                    },
              icon: const BilCrystalArrow(child: BackButtonIcon()),
            ),
            title: Text(tr('Sleep', 'النوم')),
            actions: [
              IconButton(
                key: const Key('sleep-record-date'),
                tooltip: tr('Choose sleep date', 'اختر تاريخ النوم'),
                onPressed: recordAvailable && !saving && !recordLoading
                    ? _pickRecordDate
                    : null,
                icon: const Icon(Icons.calendar_today_outlined),
              ),
            ],
            bottom: TabBar(
              controller: tabController,
              onTap: (index) {
                if (saving) tabController.index = 0;
              },
              tabs: [
                for (final label in [
                  tr('Log', 'تسجيل'),
                  tr('Insights', 'الرؤى'),
                ])
                  Tab(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, maxLines: 1),
                    ),
                  ),
              ],
            ),
          ),
          body: recordAvailable
              ? TabBarView(
                  controller: tabController,
                  physics: saving ? const NeverScrollableScrollPhysics() : null,
                  children: [_recordTab(recordDate), _insightsTab()],
                )
              : _sleepState(
                  Icons.error_outline_rounded,
                  tr('Sleep history unavailable', 'سجل النوم غير متاح'),
                  tr(
                    'Reopen Sleep from this account.',
                    'أعد فتح النوم من هذا الحساب.',
                  ),
                ),
        ),
      ),
    );
  }

  Widget _recordTab(DateTime date) {
    final isToday = DateUtils.isSameDay(date, _today);
    final health = ref.watch(connectedHealthProvider);
    final connectedSleep = _connectedSleepEvidence(
      health.isLoading || health.hasError ? null : health.value,
      night: isToday ? null : date,
    );
    return ListView(
      key: const Key('sleep-log-tab'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
      children: [
        _HeroPanel(
          imageAsset:
              'assets/images/brand/generated/sleep_hero_photoreal_v1.png',
          icon: Icons.bedtime_rounded,
          title: isToday
              ? tr('Record last night', 'سجّل نوم الليلة الماضية')
              : MaterialLocalizations.of(context).formatFullDate(date),
          subtitle: tr(
            'Your real sleep record can inform recovery guidance and Body Twin confidence.',
            'يساعد سجل نومك الحقيقي في فهم التعافي ورفع ثقة التوأم الجسدي.',
          ),
        ),
        const SizedBox(height: 18),
        if (connectedSleep != null) ...[
          BilPearlMaterialCard(
            key: const Key('sleep-connected-source'),
            child: ListTile(
              horizontalTitleGap: 12,
              leading: const _SleepSemanticGlyph(
                kind: BilSemanticIconKind.devices,
              ),
              title: Text(
                '${connectedSleep.signal.value.toStringAsFixed(1)} ${tr('hours', 'ساعة')}',
              ),
              subtitle: Text(
                '${wellnessSleepMeasuredByLabel(context)} ${connectedHealthDisplayName(context, connectedSleep.signal)} · '
                '${tr('Last sync', 'آخر مزامنة')} ${MaterialLocalizations.of(context).formatShortDate(connectedSleep.lastSyncAt)}',
              ),
              trailing: const Icon(Icons.verified_rounded, color: Colors.green),
            ),
          ),
          if (connectedSleep.measuredStages.isNotEmpty) ...[
            const SizedBox(height: 10),
            BilPearlMaterialCard(
              key: const Key('sleep-measured-stages'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Sleep', 'النوم'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final stage in connectedSleep.measuredStages)
                          Chip(
                            label: Text(
                              wellnessSleepStageLabel(context, stage),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
        ],
        if (recordLoading)
          const BilPearlMaterialCard(
            child: SizedBox(
              height: 220,
              child: Center(child: BilFeatureWelcomeStatus()),
            ),
          )
        else if (recordError != null)
          BilPearlMaterialCard(
            child: ListTile(
              contentPadding: const EdgeInsets.all(20),
              leading: const Icon(Icons.error_outline_rounded),
              title: Text(
                tr('Sleep history unavailable', 'سجل النوم غير متاح'),
              ),
              subtitle: Text(
                tr(
                  'Your saved data was not changed. Try again.',
                  'لم تتغير بياناتك المحفوظة. حاول مجددًا.',
                ),
              ),
              trailing: TextButton(
                onPressed: _loadRecord,
                child: Text(tr('Retry', 'إعادة المحاولة')),
              ),
            ),
          )
        else if (connectedSleep == null)
          _sleepEditorCard(isToday: isToday),
        if (connectedSleep == null && recordedHours != null) ...[
          const SizedBox(height: 10),
          BilPearlMaterialCard(
            key: const Key('sleep-manual-source'),
            child: ListTile(
              horizontalTitleGap: 12,
              leading: const _SleepSemanticGlyph(
                kind: BilSemanticIconKind.notes,
              ),
              title: Text('${tr('Source', 'المصدر')}: ${tr('Manual', 'يدوي')}'),
              subtitle: Text(
                manualUpdatedAt == null
                    ? tr('Updated locally', 'محدّث محليًا')
                    : '${tr('Updated locally', 'محدّث محليًا')} · '
                          '${MaterialLocalizations.of(context).formatShortDate(manualUpdatedAt!.toLocal())} '
                          '${TimeOfDay.fromDateTime(manualUpdatedAt!.toLocal()).format(context)}',
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (connectedSleep == null)
          FilledButton.icon(
            onPressed:
                saving ||
                    recordLoading ||
                    recordError != null ||
                    hours == null ||
                    date.isAfter(_today)
                ? null
                : () => _save(date),
            icon: const Icon(Icons.check_rounded),
            label: Text(
              saving
                  ? tr('Saving…', 'جارٍ الحفظ…')
                  : tr('Save sleep', 'حفظ النوم'),
            ),
          ),
        _sleepScheduleCard(),
      ],
    );
  }

  _ConnectedSleepEvidence? _connectedSleepEvidence(
    ConnectedHealthSnapshot? snapshot, {
    DateTime? night,
  }) {
    if (snapshot == null || !hasVerifiedSleepConnection(snapshot)) return null;
    final now = ref.read(sleepNowProvider)();
    ConnectedHealthSignalView? latest;
    for (final signal in snapshot.signals) {
      final observedNight = verifiedNativeSleepNight(signal, now);
      if (observedNight == null ||
          (night != null && !DateUtils.isSameDay(night, observedNight))) {
        continue;
      }
      if (latest == null || signal.observedAt.isAfter(latest.observedAt)) {
        latest = signal;
      }
    }
    final sync = snapshot.lastSyncAt;
    if (latest == null || sync == null) return null;
    if (now.difference(latest.observedAt).inHours > 36) return null;
    return _ConnectedSleepEvidence(signal: latest, lastSyncAt: sync);
  }

  Widget _sleepEditorCard({required bool isToday}) => BilPearlMaterialCard(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Text(
            hours == null
                ? tr('N/A', 'غير متاح')
                : '${hours!.toStringAsFixed(1)} ${tr('hours', 'ساعة')}',
            style: Theme.of(
              context,
            ).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          Slider(
            value: hours ?? 7.5,
            min: 0,
            max: 14,
            divisions: 28,
            label: hours?.toStringAsFixed(1),
            onChanged: saving ? null : (value) => setState(() => hours = value),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('0 h', '0 س'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                ),
              ),
              Expanded(
                child: Text(
                  tr('14 h', '14 س'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          if (recordedHours != null) ...[
            const SizedBox(height: 12),
            Text(
              isToday
                  ? tr(
                      'Recorded today: ${recordedHours!.toStringAsFixed(1)} h',
                      'المسجل اليوم: ${recordedHours!.toStringAsFixed(1)} ساعة',
                    )
                  : tr(
                      'Recorded sleep: ${recordedHours!.toStringAsFixed(1)} h',
                      'النوم المسجّل: ${recordedHours!.toStringAsFixed(1)} ساعة',
                    ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _insightsTab() {
    final repository = ref.watch(dailyLogRepositoryProvider);
    final health = ref.watch(connectedHealthProvider);
    final native = health.isLoading || health.hasError ? null : health.value;
    if (!identical(insightsRepository, repository)) {
      insightsRepository = repository;
      insightsStream = repository.watchAll();
    }
    return StreamBuilder<List<DailyLog>>(
      key: ValueKey((repository, insightsRevision)),
      stream: insightsStream,
      builder: (context, manual) {
        final projection = projectSleepInsights(
          native: native,
          manualRows:
              manual.connectionState == ConnectionState.waiting ||
                  manual.hasError
              ? const []
              : manual.data ?? const [],
          now: ref.read(sleepNowProvider)(),
          windowDays: insightWindowDays,
        );
        if (manual.hasError && projection.nights.isEmpty) {
          return _sleepState(
            Icons.error_outline_rounded,
            tr('Sleep history unavailable', 'سجل النوم غير متاح'),
            tr(
              'Your saved data was not changed. Try again.',
              'لم تتغير بياناتك المحفوظة. حاول مجددًا.',
            ),
            onRetry: () => setState(() {
              insightsRevision++;
              insightsStream = repository.watchAll();
            }),
          );
        }
        if (manual.connectionState == ConnectionState.waiting &&
            projection.nights.isEmpty) {
          return const Center(child: BilFeatureWelcomeStatus());
        }
        final recorded = projection.nights;
        final average = projection.average;
        final latest = projection.latest;
        final lastFoodDay = DateUtils.dateOnly(
          ref.read(sleepNowProvider)().toLocal(),
        );
        final foodDay = diaryCalendarClamp(
          foodDiaryDate ?? (latest?.date ?? recordDate).toLocal(),
          lastFoodDay,
        );
        final latestMinutes = ((latest?.sleepHours ?? 0) * 60).round();
        return ListView(
          key: const Key('sleep-insights-tab'),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SegmentedButton<int>(
                key: const Key('sleep-insight-window'),
                segments: [
                  ButtonSegment(value: 7, label: Text(tr('7 days', '7 أيام'))),
                  ButtonSegment(
                    value: 30,
                    label: Text(tr('30 days', '30 يومًا')),
                  ),
                ],
                selected: <int>{insightWindowDays},
                onSelectionChanged: (selection) =>
                    setState(() => insightWindowDays = selection.single),
              ),
            ),
            const SizedBox(height: 14),
            BilPearlMaterialCard(
              key: const Key('sleep-stage-overview'),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Center(
                      child: SizedBox(
                        width: 142,
                        height: 142,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const SizedBox.expand(
                              child: CircularProgressIndicator(
                                value: 1,
                                strokeWidth: 12,
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.bedtime_outlined),
                                Text(
                                  latest == null
                                      ? 'N/A'
                                      : '${latestMinutes ~/ 60}h ${latestMinutes % 60}m',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                Text(tr('Total sleep', 'إجمالي النوم')),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (latest != null)
                      Text(
                        latest.nativeSignal == null
                            ? tr('Manual', 'يدوي')
                            : '${wellnessSleepMeasuredByLabel(context)} ${connectedHealthDisplayName(context, latest.nativeSignal!)}',
                      ),
                    if (projection.historyIncomplete)
                      Text(
                        connectedHealthText(
                          context,
                          connectedHealthHistoryIncompleteEnglish,
                          connectedHealthHistoryIncompleteArabic,
                        ),
                      )
                    else if (projection.cached)
                      Text(connectedHealthStatusText(context, native!.status)),
                    if (!projection.hasVerifiedConnection) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const Key('sleep-connect-health'),
                          onPressed: () => context.push('/connected-health'),
                          icon: const BilSemanticIconBadge(
                            kind: BilSemanticIconKind.devices,
                            size: 32,
                            iconSize: 18,
                          ),
                          label: Text(
                            tr('Connect health data', 'ربط البيانات الصحية'),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    ListTile(
                      key: const Key('sleep-review-meals'),
                      contentPadding: EdgeInsets.zero,
                      leading: const BilSemanticIconBadge(
                        kind: BilSemanticIconKind.meal,
                      ),
                      title: Text(
                        tr(
                          'Review meals alongside sleep',
                          'راجع الوجبات بجانب النوم',
                        ),
                      ),
                      // Sleep is a top-level route while Daily Log belongs to
                      // the shell. Replace the route instead of stacking a
                      // shell on top of the wellness page; this avoids the
                      // blank child/white shell seen after returning via the
                      // bottom navigation.
                      onTap: () => context.go(
                        '/daily-log',
                        extra: DiaryRouteDay(
                          date: foodDay,
                          database: ref.read(databaseProvider),
                        ),
                      ),
                      trailing: const BilNavigationFeedback(
                        child: Icon(Icons.chevron_right_rounded),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            _SleepFoodDiary(
              date: foodDay,
              lastDate: lastFoodDay,
              onDayChanged: (day) => setState(() => foodDiaryDate = day),
            ),
            const SizedBox(height: 18),
            if (recorded.isEmpty)
              _sleepState(
                Icons.insights_outlined,
                tr('No sleep trend yet', 'لا يوجد اتجاه للنوم بعد'),
                tr(
                  'Record sleep to build a recorded trend. Missing days stay missing.',
                  'سجّل نومك لبناء اتجاه مسجل. تبقى الأيام الناقصة ناقصة.',
                ),
              )
            else ...[
              _HeroPanel(
                icon: Icons.insights_rounded,
                title: tr('Your recorded sleep', 'نومك المسجل'),
                subtitle: tr(
                  '${recorded.length} recorded nights · ${average!.toStringAsFixed(1)} h average',
                  '${recorded.length} ليالٍ مسجلة · متوسط ${average.toStringAsFixed(1)} ساعة',
                ),
              ),
              const SizedBox(height: 18),
              BilPearlMaterialCard(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 14),
                  child: SizedBox(
                    height: 190,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final entry in recorded)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(entry.sleepHours.toStringAsFixed(1)),
                                  const SizedBox(height: 6),
                                  Container(
                                    height: (entry.sleepHours / 24 * 120).clamp(
                                      6,
                                      120,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(8),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    '${entry.date.day}/${entry.date.month}',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelSmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _SafetyNote(
                text: tr(
                  'Only saved nights are shown. BIL does not estimate missing nights or diagnose sleep conditions.',
                  'تظهر الليالي المحفوظة فقط. لا يقدّر BIL الليالي الناقصة ولا يشخّص اضطرابات النوم.',
                ),
              ),
            ],
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('sleep-health-sources'),
                onPressed: () =>
                    context.push('/health-information-sources?topic=sleep'),
                icon: const Icon(Icons.menu_book_outlined),
                label: Text(
                  tr('Sleep sources & methodology', 'مصادر ومنهجية النوم'),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _loadSleepSchedule() async {
    final value = await sleepScheduleStore.load();
    if (!mounted) return;
    setState(() {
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
      setState(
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

    setState(() {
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
      setState(() {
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
        setState(() {
          pendingScheduleEnabled = null;
          scheduleSaving = false;
        });
      }
    }
  }

  Future<void> _pickRecordDate() async {
    if (!_recordIsCurrent || saving || recordLoading) return;
    final today = _today;
    final picked = await showBilCrystalDatePicker(
      context: context,
      initialDate: diaryCalendarClamp(recordDate, today),
      firstDate: DateTime(2000),
      lastDate: today,
      currentDate: today,
    );
    if (!_recordIsCurrent ||
        picked == null ||
        DateUtils.isSameDay(picked, recordDate)) {
      return;
    }
    if (hours != recordedHours) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => BilPearlMaterialAlertDialog(
          title: Text(
            tr(
              'Discard unsaved sleep changes?',
              'تجاهل تعديلات النوم غير المحفوظة؟',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Discard', 'تجاهل')),
            ),
          ],
        ),
      );
      if (!_recordIsCurrent || discard != true) return;
    }
    setState(() {
      recordDate = DateUtils.dateOnly(picked);
      hours = null;
      recordedHours = null;
      manualUpdatedAt = null;
      tabController.index = 0;
    });
    await _loadRecord();
  }

  Future<void> _loadRecord() async {
    if (!_recordIsCurrent) return;
    final date = recordDate;
    setState(() {
      recordLoading = true;
      recordError = null;
    });
    try {
      final record = await ref.read(dailyLogRepositoryProvider).getForDay(date);
      if (!_recordIsCurrent || date != recordDate) return;
      setState(() {
        recordedHours = record?.sleepHours;
        hours = record?.sleepHours;
        manualUpdatedAt = record?.sleepHours == null ? null : record?.updatedAt;
        recordLoading = false;
      });
    } catch (error) {
      if (!_recordIsCurrent || date != recordDate) return;
      setState(() {
        recordError = error;
        recordLoading = false;
      });
    }
  }

  Future<void> _save(DateTime date) async {
    final selectedHours = hours;
    if (!_recordIsCurrent ||
        saving ||
        recordLoading ||
        date != recordDate ||
        date.isAfter(_today) ||
        selectedHours == null) {
      return;
    }
    setState(() => saving = true);
    try {
      final repository = ref.read(dailyLogRepositoryProvider);
      await repository.updateSleepHours(date: date, sleepHours: selectedHours);
      if (!_recordIsCurrent) return;
      DailyLog? saved;
      try {
        saved = await repository.getForDay(date);
      } catch (_) {
        // The write already committed. A missing optional timestamp must not
        // report a failed save or invite repeating the completed write.
      }
      if (!_recordIsCurrent) return;
      setState(() {
        recordedHours = selectedHours;
        manualUpdatedAt = saved?.updatedAt;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            DateUtils.isSameDay(date, _today)
                ? tr(
                    'Sleep saved to today’s health record.',
                    'تم حفظ النوم في سجل اليوم الصحي.',
                  )
                : tr(
                    'Sleep saved for ${MaterialLocalizations.of(context).formatMediumDate(date)}.',
                    'تم حفظ النوم لتاريخ ${MaterialLocalizations.of(context).formatMediumDate(date)}.',
                  ),
          ),
        ),
      );
    } catch (_) {
      if (!_recordIsCurrent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Your saved data was not changed. Try again.',
              'لم تتغير بياناتك المحفوظة. حاول مجددًا.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _sleepState(
    IconData icon,
    String title,
    String body, {
    VoidCallback? onRetry,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BilNavigationFeedback(child: Icon(icon, size: 48)),
          const SizedBox(height: 14),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(body, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const BilNavigationFeedback(
                child: Icon(Icons.refresh_rounded),
              ),
              label: Text(tr('Retry', 'إعادة المحاولة')),
            ),
          ],
        ],
      ),
    ),
  );
}

final class _ConnectedSleepEvidence {
  const _ConnectedSleepEvidence({
    required this.signal,
    required this.lastSyncAt,
  });

  final ConnectedHealthSignalView signal;
  final DateTime lastSyncAt;

  List<String> get measuredStages {
    final raw =
        signal.attributes['measuredStages'] ?? signal.attributes['stages'];
    if (raw is! List) return const <String>[];
    final result = <String>{};
    for (final value in raw) {
      final stage = value is Map
          ? value['stage']?.toString()
          : value?.toString();
      if (stage == null || stage.trim().isEmpty) continue;
      final normalized = stage.trim();
      if (const {
        'awake',
        'inBed',
        'unknown',
        'unspecified',
      }.contains(normalized)) {
        continue;
      }
      result.add(normalized);
    }
    return result.toList(growable: false);
  }
}
